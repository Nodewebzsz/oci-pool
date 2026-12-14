package com.nodewebzsz.ociserver.cache;

import static org.junit.jupiter.api.Assertions.assertThrows;
import com.nodewebzsz.ociserver.service.permissions.OciPermissionDeniedException;
import com.nodewebzsz.ociserver.utils.oracle.OciImageUtils;
import com.nodewebzsz.ociserver.pojo.response.ImageInfoRes;
import com.nodewebzsz.dao.cache.OciCredentialScope;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.nodewebzsz.dao.entity.InstanceDetails;
import com.nodewebzsz.ociai.utils.OciAiChatUtils;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.CloudTenancyRepository;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.config.exception.GlobalExceptionHandler;
import com.nodewebzsz.ociserver.config.interceptor.RequestContextInterceptor;
import com.nodewebzsz.ociserver.controller.TenantController;
import com.nodewebzsz.ociserver.controller.VnicManagementController;
import com.nodewebzsz.ociserver.service.OciUserCredentialsService;
import com.nodewebzsz.ociserver.service.TenantService;
import com.nodewebzsz.ociserver.service.quota.QuotaService;
import com.nodewebzsz.ociserver.service.impl.TenantServiceImpl;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.service.oracle.OracleInstanceService;
import com.nodewebzsz.ociserver.service.permissions.OciPermissionAspect;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.nodewebzsz.ociserver.third.openApi.aspect.ApiTokenAspect;
import com.nodewebzsz.ociserver.third.openApi.controller.OpenApiController;
import com.nodewebzsz.ociserver.pojo.response.BucketVO;
import com.nodewebzsz.ociserver.utils.oracle.vnic.VnicCreationResult;
import com.oracle.bmc.generativeai.model.ModelSummary;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.aop.aspectj.annotation.AspectJProxyFactory;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.Collections;
import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class OciCacheAuthorizationTest {
    private final TenantRepository tenants = mock(TenantRepository.class);
    private final TenantService tenantService = mock(TenantService.class);
    private final QuotaService quotas = mock(QuotaService.class);
    private OciApiCacheManager oldCache;

    @BeforeEach
    void isolateCache() {
        oldCache = OciApiCacheManager.global();
        OciApiCacheManager.setGlobal(new OciApiCacheManager());
    }

    @AfterEach
    void restoreCache() {
        OciApiCacheManager.setGlobal(oldCache);
    }

    @Test
    void revokingTheHomeCredentialsDeniesCachedPolicyReadsAndRefresh() throws Exception {
        Tenant home = tenant(11L, "[\"BASIC_READ\",\"USER_READ\"]");
        Tenant child = tenant(12L, "[\"BASIC_READ\",\"USER_READ\"]");
        child.setParenId(home.getId());
        register(home);
        register(child);

        TenantController controller = new TenantController();
        OciUserCredentialsService loader = mock(OciUserCredentialsService.class);
        when(loader.listPoliciesAudit("12")).thenReturn(ApiResponse.success(Collections.singletonList("private-policy")));
        ReflectionTestUtils.setField(controller, "tenantService", tenantService);
        ReflectionTestUtils.setField(controller, "ociUserCredentialsService", loader);
        OciPermissionAspect aspect = new OciPermissionAspect();
        ReflectionTestUtils.setField(aspect, "tenantRepository", tenants);
        MockMvc mvc = mvc(controller, aspect);

        mvc.perform(get("/tenants/oracle-policies").param("tenantId", "12"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data[0]").value("private-policy"));
        home.setPermissionsJson("[\"BASIC_READ\"]");
        for (String refresh : new String[]{"false", "true"}) {
            mvc.perform(get("/tenants/oracle-policies").param("tenantId", "12").param("refresh", refresh))
                    .andExpect(status().isForbidden()).andExpect(jsonPath("$.success").value(false));
        }
        verify(loader, times(1)).listPoliciesAudit("12");
    }

    @Test
    void hotQuotaRequestReadsTenantOnceWithoutLookingUpDisplayName() throws Exception {
        Tenant allowed = tenant(11L, "[\"BASIC_READ\"]");
        register(allowed);
        warmQuota(allowed);
        CloudTenancyRepository displayNames = mock(CloudTenancyRepository.class);
        MockMvc mvc = quotaMvc(displayNames);

        mvc.perform(get("/tenants/quota").param("tenantId", "11").param("pageSize", "50"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.cached").value(true))
                .andExpect(jsonPath("$.regionEn").value("ap-tokyo-1"))
                .andExpect(jsonPath("$.items.length()").value(50));
        verify(tenants).findById(11L);
        verifyNoInteractions(displayNames);
    }

    @Test
    void newQuotaRequestsRecheckRevocationEvenWithWarmCacheAndAnotherTenantHeader() throws Exception {
        Tenant previouslyAllowed = tenant(11L, "[\"BASIC_READ\"]");
        Tenant allowedHeader = tenant(12L, "[\"BASIC_READ\"]");
        register(previouslyAllowed);
        register(allowedHeader);
        warmQuota(previouslyAllowed);
        MockMvc mvc = quotaMvc(mock(CloudTenancyRepository.class));

        mvc.perform(get("/tenants/quota").param("tenantId", "11").param("pageSize", "50")
                        .header("X-Tenant-Id", "12"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.cached").value(true));

        // Replace the database result to model a committed revocation and a fresh repository read.
        register(tenant(11L, "[]"));
        for (String refresh : new String[]{"false", "true"}) {
            mvc.perform(get("/tenants/quota").param("tenantId", "11").param("pageSize", "50")
                            .param("refresh", refresh).header("X-Tenant-Id", "12"))
                    .andExpect(status().isForbidden());
        }
        verify(tenants, times(3)).findById(11L);
        verify(tenants, never()).findById(12L);
        verify(quotas, times(1)).page(any(), anyString(), anyInt(), anyInt(), anyBoolean());
    }

    private MockMvc quotaMvc(CloudTenancyRepository displayNames) {
        TenantServiceImpl service = new TenantServiceImpl();
        ReflectionTestUtils.setField(service, "tenantRepository", tenants);
        ReflectionTestUtils.setField(service, "cloudTenancyRepository", displayNames);
        RequestContextInterceptor interceptor = new RequestContextInterceptor();
        ReflectionTestUtils.setField(interceptor, "tenantService", service);
        TenantController controller = new TenantController();
        ReflectionTestUtils.setField(controller, "tenantService", service);
        ReflectionTestUtils.setField(controller, "quotaService", quotas);
        ReflectionTestUtils.setField(controller, "systemConfigService", mock(SystemConfigService.class));
        OciPermissionAspect aspect = new OciPermissionAspect();
        ReflectionTestUtils.setField(aspect, "tenantRepository", tenants);
        AspectJProxyFactory factory = new AspectJProxyFactory(controller);
        factory.setProxyTargetClass(true);
        factory.addAspect(aspect);
        return MockMvcBuilders.standaloneSetup((Object) factory.getProxy())
                .addInterceptors(interceptor)
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    private void warmQuota(Tenant tenant) {
        java.util.Map<String, Object> hit = new java.util.HashMap<>();
        hit.put("items", Collections.nCopies(50, Collections.singletonMap("name", "fixture-limit")));
        hit.put("cached", true);
        when(quotas.page(tenant, "compute", 0, 50, false)).thenReturn(hit);
    }

    @Test
    void modelListsDoNotShareSnapshotsAcrossAuthorizationScopes() {
        Tenant first = tenant(11L, "[\"BASIC_READ\"]");
        Tenant second = tenant(11L, "[\"BASIC_READ\"]");
        first.setAccountScopeJson("scope-one");
        second.setAccountScopeJson("scope-two");
        OciAiChatUtils models = new OciAiChatUtils() {
            @Override
            protected List<ModelSummary> fetchAvailableModelsFromOci(Tenant tenant) {
                return Collections.singletonList(ModelSummary.builder().id(tenant.getAccountScopeJson()).build());
            }
        };
        assertEquals("scope-one", models.getAllAvailableModels(first).get(0).getId());
        assertEquals("scope-two", models.getAllAvailableModels(second).get(0).getId());
    }

    @Test
    void authorizedTenantsSharePlatformImagesButUnauthorizedTenantsCannotReadThem() throws Exception {
        Tenant first = tenant(11L, "[\"BASIC_READ\"]");
        Tenant second = tenant(12L, "[\"BASIC_READ\"]");
        second.setTenancy("ocid1.tenancy.oc1..other");
        OciCacheKey key = OciCacheKey.ofGlobal(OciCacheDomain.SYSTEM_IMAGES, "oc1:ap-tokyo-1:shape:ARM");
        ImageInfoRes stored = new ImageInfoRes();
        stored.setImageId("platform-image");
        OciApiCacheManager.global().getOrLoad(key.getDomain(), key, false, () -> Collections.singletonList(stored), null);
        OciImageUtils.listSupportedLinuxImages(first, "shape", "ARM", false).get(0).setImageId("edited");
        assertEquals("platform-image", OciImageUtils.listSupportedLinuxImages(second, "shape", "ARM", false).get(0).getImageId());
        second.setPermissionsJson("[]");
        assertThrows(OciPermissionDeniedException.class,
                () -> OciImageUtils.listSupportedLinuxImages(second, "shape", "ARM", false));
    }

    @Test
    void invalidTokenAndUnpermittedTenantCannotReadWarmOpenApiBuckets() throws Exception {
        Tenant tenant = tenant(11L, "[\"BASIC_READ\"]");
        register(tenant);
        OpenApiController controller = new OpenApiController();
        ReflectionTestUtils.setField(controller, "tenantService", tenantService);
        ApiTokenAspect tokenAspect = new ApiTokenAspect();
        SystemConfigService systemConfig = mock(SystemConfigService.class);
        when(systemConfig.validateApiToken("testing")).thenReturn(true);
        ReflectionTestUtils.setField(tokenAspect, "systemConfigService", systemConfig);
        ReflectionTestUtils.setField(tokenAspect, "objectMapper", new ObjectMapper().findAndRegisterModules());
        MockMvc mvc = mvc(controller, tokenAspect);
        String url = "/oci-pool/open-api/v1/storage/buckets";
        OciCacheKey key = OciCredentialScope.key(OciCacheKey.ofRegion(OciCacheDomain.OBJECT_STORAGE,
                tenant.getTenancy(), tenant.getRegionEn(), "openapi-buckets"), tenant);
        OciApiCacheManager.global().getOrLoad(key.getDomain(), key, false, () -> Collections.singletonList(
                BucketVO.builder().name("private-bucket").build()), null);
        mvc.perform(get(url).param("tenantId", "11").header("Authorization", "Bearer testing"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data[0].name").value("private-bucket"));
        mvc.perform(get(url).param("tenantId", "11").header("Authorization", "Bearer incorrect"))
                .andExpect(status().isUnauthorized());
        tenant.setPermissionsJson("[]");
        mvc.perform(get(url).param("tenantId", "11").header("Authorization", "Bearer testing"))
                .andExpect(status().isForbidden());
    }

    @Test
    void vnicLookupCannotReuseOldOwnersCacheAfterResourceChangesOwners() throws Exception {
        Tenant permitted = tenant(11L, "[\"BASIC_READ\"]");
        Tenant denied = tenant(12L, "[]");
        register(permitted);
        register(denied);
        InstanceDetails instance = new InstanceDetails();
        instance.setTenantId(permitted.getId());
        instance.setCompartmentId("ocid1.compartment.oc1..fixture");
        String instanceId = "ocid1.instance.oc1.ap-tokyo-1.fixture";
        OracleInstanceService instances = mock(OracleInstanceService.class);
        when(instances.getInstanceByInstanceId(instanceId)).thenReturn(instance);
        VnicManagementController controller = new VnicManagementController();
        ReflectionTestUtils.setField(controller, "tenantService", tenantService);
        ReflectionTestUtils.setField(controller, "oracleInstanceService", instances);
        MockMvc mvc = mvc(controller);
        VnicCreationResult vnic = new VnicCreationResult();
        vnic.setIsPrimary(true);
        vnic.setVnicId("vnic-fixture");
        OciCacheKey key = OciCredentialScope.key(OciCacheKey.ofRegion(OciCacheDomain.VNIC,
                permitted.getTenancy(), permitted.getRegionEn(), instanceId), permitted, instance.getCompartmentId());
        OciApiCacheManager.global().getOrLoad(key.getDomain(), key, false, () -> Collections.singletonList(vnic), null);
        mvc.perform(get("/oci/vnic/loadData").param("instanceId", instanceId))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.primaryVnic.vnicId").value("vnic-fixture"));
        instance.setTenantId(denied.getId());
        mvc.perform(get("/oci/vnic/loadData").param("instanceId", instanceId))
                .andExpect(status().isForbidden());
        mvc.perform(get("/oci/vnic/refresh").param("instanceId", instanceId))
                .andExpect(status().isForbidden());
    }

    private MockMvc mvc(Object controller, Object... aspects) {
        if (controller instanceof com.nodewebzsz.ociserver.controller.BaseController) {
            ReflectionTestUtils.setField(controller, "systemConfigService", mock(SystemConfigService.class));
        }
        if (aspects.length > 0) {
            AspectJProxyFactory factory = new AspectJProxyFactory(controller);
            factory.setProxyTargetClass(true);
            for (Object aspect : aspects) {
                factory.addAspect(aspect);
            }
            controller = factory.getProxy();
        }
        return MockMvcBuilders.standaloneSetup(controller).setControllerAdvice(new GlobalExceptionHandler()).build();
    }

    private void register(Tenant tenant) {
        when(tenants.findById(tenant.getId())).thenReturn(Optional.of(tenant));
        when(tenantService.getById(tenant.getId())).thenReturn(tenant);
    }

    private static Tenant tenant(long id, String permissions) {
        Tenant tenant = new Tenant();
        tenant.setId(id);
        tenant.setTenancy("ocid1.tenancy.oc1..fixture");
        tenant.setTenantId("ocid1.user.oc1..fixture" + id);
        tenant.setRegionEn("ap-tokyo-1");
        tenant.setRegion("ap-tokyo-1");
        tenant.setPermissionMode(OciPermissions.MODE);
        tenant.setPermissionsJson(permissions);
        return tenant;
    }

}

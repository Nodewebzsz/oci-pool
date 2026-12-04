package com.nodewebzsz.ociserver.cache;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.cache.OciCredentialScope;
import com.nodewebzsz.ociai.utils.OciAiChatUtils;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ociserver.controller.BaseController;
import com.nodewebzsz.ociserver.controller.SystemSettingsController;
import com.nodewebzsz.ociserver.controller.TenantController;
import com.nodewebzsz.ociserver.mock.MockDataService;
import com.nodewebzsz.ociserver.pojo.response.PasswordPolicyDetail;
import com.nodewebzsz.ociserver.service.TenantService;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.oracle.bmc.generativeai.model.ModelSummary;
import com.oracle.bmc.identity.model.Region;
import com.oracle.bmc.identity.model.RegionSubscription;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.Collections;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

class OciRefreshContractTest {
    @Test
    void legacyWindowsRegionRequestsKeepTheirStatusAndResponseShapes() throws Exception {
        Tenant tenant = tenant();
        TenantService tenants = mock(TenantService.class);
        when(tenants.getById(5L)).thenReturn(tenant);
        RegionSubscription home = RegionSubscription.builder().regionKey("ORD")
                .regionName("us-chicago-1").isHomeRegion(true).status(RegionSubscription.Status.Ready).build();
        when(tenants.regionSub(5L, false)).thenReturn(Collections.singletonList(home));
        TenantController controller = new TenantController();
        ReflectionTestUtils.setField(controller, "tenantService", tenants);
        ReflectionTestUtils.setField(controller, "systemConfigService", mock(SystemConfigService.class));
        MockMvc mvc = MockMvcBuilders.standaloneSetup(controller).build();
        OciApiCacheManager old = OciApiCacheManager.global();
        OciApiCacheManager fixture = new OciApiCacheManager();
        OciApiCacheManager.setGlobal(fixture);
        try {
            OciCacheDomain regions = OciCacheDomain.GLOBAL_REGIONS;
            fixture.getOrLoad(regions, OciCacheKey.ofGlobal(regions, "oc1"), false, () -> Arrays.asList(
                    Region.builder().key("ORD").name("us-chicago-1").build(),
                    Region.builder().key("NRT").name("ap-tokyo-1").build()), null);
            OciCacheDomain subscriptions = OciCacheDomain.REGION_SUBSCRIPTION;
            OciCacheKey key = OciCredentialScope.key(OciCacheKey.ofTenancy(subscriptions, tenant.getTenancy(), "subscribed"), tenant);
            fixture.getOrLoad(subscriptions, key, false, () -> Collections.singletonList(home), null);
            mvc.perform(get("/tenants/region-summary").param("tenantId", "5"))
                    .andExpect(status().isOk()).andExpect(jsonPath("$.totalRegions").value(2))
                    .andExpect(jsonPath("$.subscribedRegions").value(1)).andExpect(jsonPath("$.unsubscribedRegions").value(1));
            mvc.perform(get("/tenants/subscribed-regions-data").param("tenantId", "5"))
                    .andExpect(status().isOk()).andExpect(jsonPath("$[0].regionKey").value("ORD"))
                    .andExpect(jsonPath("$[0].status.value").value("READY"));
            mvc.perform(get("/tenants/unsubscribed-regions").param("tenantId", "5"))
                    .andExpect(status().isOk()).andExpect(jsonPath("$[0].key").value("NRT"));
        } finally {
            OciApiCacheManager.setGlobal(old);
        }
    }

    @Test
    void modelManagementRetainsTheLegacyArrayAndHonorsExplicitRefresh() throws Exception {
        Tenant tenant = tenant();
        TenantService tenants = mock(TenantService.class);
        when(tenants.querySupportAiRecords(1)).thenReturn(Collections.singletonList(tenant));
        AtomicInteger calls = new AtomicInteger();
        OciAiChatUtils loader = new OciAiChatUtils() {
            @Override
            protected List<ModelSummary> fetchAvailableModelsFromOci(Tenant requested) {
                int revision = calls.incrementAndGet();
                return Collections.singletonList(ModelSummary.builder().id("model-" + revision)
                        .displayName("Model " + revision).build());
            }
        };
        SystemSettingsController controller = new SystemSettingsController();
        ReflectionTestUtils.setField(controller, "tenantService", tenants);
        ReflectionTestUtils.setField(controller, "ociAiChatUtils", loader);
        ReflectionTestUtils.setField(controller, "mockDataService", mock(MockDataService.class));
        ReflectionTestUtils.setField(controller, BaseController.class, "systemConfigService",
                mock(SystemConfigService.class), SystemConfigService.class);
        MockMvc mvc = MockMvcBuilders.standaloneSetup(controller).build();

        OciApiCacheManager old = OciApiCacheManager.global();
        OciApiCacheManager.setGlobal(new OciApiCacheManager(0, System::currentTimeMillis));
        try {
            mvc.perform(get("/system/ai/modelsByTenant").param("tenantId", "5"))
                    .andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value("model-1"))
                    .andExpect(jsonPath("$[0].name").value("Model 1")).andExpect(jsonPath("$[0].provider").value("OCI"));
            mvc.perform(get("/system/ai/modelsByTenant").param("tenantId", "5").param("refresh", "true"))
                    .andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value("model-2"));
            mvc.perform(get("/system/ai/modelsByTenant").param("tenantId", "5"))
                    .andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value("model-2"));
        } finally {
            OciApiCacheManager.setGlobal(old);
        }
    }

    @Test
    void passwordPolicyRefreshUsesTheOptionalBooleanInTheExistingBody() throws Exception {
        TenantService tenants = mock(TenantService.class);
        when(tenants.getById(5L)).thenReturn(tenant());
        PasswordPolicyDetail oldPolicy = new PasswordPolicyDetail();
        oldPolicy.setName("old");
        PasswordPolicyDetail newPolicy = new PasswordPolicyDetail();
        newPolicy.setName("new");
        when(tenants.getPasspolicy("5")).thenReturn(Collections.singletonList(oldPolicy), Collections.singletonList(newPolicy));
        TenantController controller = new TenantController();
        ReflectionTestUtils.setField(controller, "tenantService", tenants);
        ReflectionTestUtils.setField(controller, "systemConfigService", mock(SystemConfigService.class));
        MockMvc mvc = MockMvcBuilders.standaloneSetup(controller).build();
        String endpoint = "/tenants/oracle-users/getPasspolicy";

        OciApiCacheManager old = OciApiCacheManager.global();
        OciApiCacheManager.setGlobal(new OciApiCacheManager(0, System::currentTimeMillis));
        try {
            mvc.perform(post(endpoint).contentType(MediaType.APPLICATION_JSON).content("{\"tenantId\":\"5\"}"))
                    .andExpect(status().isOk()).andExpect(jsonPath("$.data[0].name").value("old"));
            mvc.perform(post(endpoint).contentType(MediaType.APPLICATION_JSON)
                            .content("{\"tenantId\":\"5\",\"refresh\":true}"))
                    .andExpect(status().isOk()).andExpect(jsonPath("$.data[0].name").value("new"));
        } finally {
            OciApiCacheManager.setGlobal(old);
        }
    }

    private static Tenant tenant() {
        Tenant tenant = new Tenant();
        tenant.setId(5L);
        tenant.setTenantId("ocid1.user.oc1..test");
        tenant.setTenancy("ocid1.tenancy.oc1..test");
        tenant.setRegion("us-chicago-1");
        tenant.setCloudType(1);
        return tenant;
    }
}

package com.nodewebzsz.ociserver.cache;

import java.io.IOException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.CountDownLatch;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;
import org.springframework.http.ResponseEntity;
import com.nodewebzsz.ociserver.service.oracle.OracleInstanceService;
import com.nodewebzsz.ociserver.service.TenantService;
import com.nodewebzsz.dao.entity.InstanceDetails;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.BootInstanceRepository;
import com.nodewebzsz.dao.repository.OciMultipartUploadRecordRepository;
import com.nodewebzsz.dao.repository.OracleInstanceDetailRepository;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ociserver.config.event.OracleInstanceSuccessEvent;
import com.nodewebzsz.ociserver.pojo.domain.dto.User;
import com.nodewebzsz.ociserver.service.cache.OciCacheInvalidator;
import com.nodewebzsz.ociserver.service.EmailService;
import com.nodewebzsz.ociserver.service.cloud.CloudInstanceService;
import com.nodewebzsz.ociserver.service.cloud.CloudInstanceServiceFactory;
import com.nodewebzsz.ociserver.service.impl.TenantServiceImpl;
import com.nodewebzsz.ocicommon.enums.CloudTypeEnum;
import com.oracle.bmc.auth.SimpleAuthenticationDetailsProvider;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.util.Collections;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

/**
 * 阶段 4（写穿透主动失效与租户/区域隔离性）单元测试
 */
class OciCacheInvalidationTest {

    private TenantRepository tenantRepository;
    private OracleInstanceDetailRepository instanceDetailRepository;
    private OciCacheInvalidator invalidator;

    @BeforeEach
    void setUp() {
        OciApiCacheManager.setGlobal(new OciApiCacheManager(0L, System::currentTimeMillis));
        tenantRepository = mock(TenantRepository.class);
        instanceDetailRepository = mock(OracleInstanceDetailRepository.class);
        invalidator = new OciCacheInvalidator();
        ReflectionTestUtils.setField(invalidator, "tenantRepository", tenantRepository);
        ReflectionTestUtils.setField(invalidator, "instanceDetailRepository", instanceDetailRepository);
    }

    @AfterEach
    void tearDown() {
        OciApiCacheManager.global().clearAll();
        OciApiCacheManager.setGlobal(new OciApiCacheManager());
    }

    @Test
    void syncInvalidatesAfterCommitAndLeavesCacheIntactOnFailureOrRollback() throws Throwable {
        Tenant tenant = new Tenant();
        tenant.setId(1L);
        tenant.setTenancy("tenancy-sync");
        tenant.setCloudType(1);
        when(tenantRepository.findById(1L)).thenReturn(Optional.of(tenant));
        CloudInstanceService cloud = mock(CloudInstanceService.class);
        when(cloud.getCloudType()).thenReturn(CloudTypeEnum.ORACLE_CLOUD);
        TenantServiceImpl service = new TenantServiceImpl();
        ReflectionTestUtils.setField(service, "tenantRepository", tenantRepository);
        ReflectionTestUtils.setField(service, "cloudInstanceServiceFactory",
                new CloudInstanceServiceFactory(Collections.singletonList(cloud)));

        OciCacheKey key = OciCacheKey.ofTenancy(OciCacheDomain.QUOTA_SUMMARY, tenant.getTenancy(), "summary");
        assertEquals("warm", read(key, "warm"));
        doThrow(new IllegalStateException("remote unavailable")).doNothing().when(cloud).syncToLocal(tenant);
        assertThrows(IllegalStateException.class, () -> service.syncOci(1L));
        assertEquals("warm", read(key, "new"));

        synchronize(false, () -> service.syncOci(1L), () -> assertEquals("warm", read(key, "new")));
        assertEquals("warm", read(key, "new"));
        synchronize(true, () -> service.syncOci(1L), () -> assertEquals("warm", read(key, "new")));
        assertEquals("new", read(key, "new"));
    }

    @Test
    void deleteInvalidatesTheCapturedTenancyAfterTheRowIsGone() throws Throwable {
        Tenant tenant = new Tenant();
        tenant.setId(1L);
        tenant.setTenancy("tenancy-delete");
        TenantServiceImpl service = spy(new TenantServiceImpl());
        ReflectionTestUtils.setField(service, "tenantRepository", tenantRepository);
        ReflectionTestUtils.setField(service, "bootInstanceRepository", mock(BootInstanceRepository.class));
        ReflectionTestUtils.setField(service, "oracleInstanceDetailRepository", instanceDetailRepository);
        ReflectionTestUtils.setField(service, "ociMultipartUploadRecordRepository", mock(OciMultipartUploadRecordRepository.class));
        ReflectionTestUtils.setField(service, "emailService", mock(EmailService.class));
        doReturn(Collections.singletonList(tenant)).when(service).regionList(1L);

        OciCacheKey key = OciCacheKey.ofTenancy(OciCacheDomain.IAM, tenant.getTenancy(), "policies");
        assertEquals("warm", read(key, "warm"));
        synchronize(true, () -> service.deleteApi(1L, false), () -> assertEquals("warm", read(key, "new")));
        verify(tenantRepository).deleteById(1L);
        assertEquals("new", read(key, "new"));
    }

    @Test
    void sseDisconnectDoesNotPreventACommittedSyncFromInvalidating() throws Exception {
        Tenant tenant = new Tenant();
        tenant.setId(1L);
        tenant.setTenancy("tenancy-sse");
        tenant.setCloudType(1);
        when(tenantRepository.findById(1L)).thenReturn(Optional.of(tenant));
        CloudInstanceService cloud = mock(CloudInstanceService.class);
        when(cloud.getCloudType()).thenReturn(CloudTypeEnum.ORACLE_CLOUD);
        TenantServiceImpl service = new TenantServiceImpl();
        ReflectionTestUtils.setField(service, "tenantRepository", tenantRepository);
        ReflectionTestUtils.setField(service, "cloudInstanceServiceFactory",
                new CloudInstanceServiceFactory(Collections.singletonList(cloud)));
        OracleInstanceService instances = mock(OracleInstanceService.class);
        org.mockito.Mockito.doReturn(ResponseEntity.ok(Collections.singletonMap("status", "success")))
                .when(instances).checkAccountStatus(1L);
        ReflectionTestUtils.setField(service, "oracleInstanceService", instances);
        TenantService self = mock(TenantService.class);
        when(self.updateTenancyDetail("1")).thenReturn(Collections.singletonList(tenant));
        doAnswer(invocation -> {
            service.syncOci(1L);
            return null;
        }).when(self).syncOci(1L);
        ReflectionTestUtils.setField(service, "self", self);
        com.nodewebzsz.ociserver.service.DbConfigService db = mock(com.nodewebzsz.ociserver.service.DbConfigService.class);
        ReflectionTestUtils.setField(service, "dbConfigService", db);

        OciCacheKey key = OciCacheKey.ofTenancy(OciCacheDomain.QUOTA_SUMMARY, tenant.getTenancy(), "summary");
        assertEquals("warm", read(key, "warm"));
        CountDownLatch finished = new CountDownLatch(1);
        service.updateTenantWithSSE("1", new SseEmitter() {
            @Override
            public void send(SseEventBuilder event) throws IOException {
                throw new IOException("client disconnected");
            }

            @Override
            public void complete() {
                finished.countDown();
            }

            @Override
            public void completeWithError(Throwable error) {
                finished.countDown();
            }
        });
        assertTrue(finished.await(5, TimeUnit.SECONDS));
        verify(cloud).syncToLocal(tenant);
        assertEquals("new", read(key, "new"));
    }

    private static void synchronize(boolean commit, Runnable call, org.junit.jupiter.api.function.Executable beforeCompletion)
            throws Throwable {
        TransactionSynchronizationManager.initSynchronization();
        try {
            call.run();
            beforeCompletion.execute();
            for (TransactionSynchronization callback : TransactionSynchronizationManager.getSynchronizations()) {
                if (commit) {
                    callback.afterCommit();
                }
                callback.afterCompletion(commit ? TransactionSynchronization.STATUS_COMMITTED : TransactionSynchronization.STATUS_ROLLED_BACK);
            }
        } finally {
            TransactionSynchronizationManager.clearSynchronization();
        }
    }

    private static String read(OciCacheKey key, String loaded) throws Exception {
        return OciApiCacheManager.global().getOrLoad(key.getDomain(), key, false, () -> loaded, null).getValue();
    }

    @Test
    void bootSuccessEventEvictsTargetTenancyQuotaStorageAndNetworkWithoutAffectingOthers() throws Exception {
        OciApiCacheManager cache = OciApiCacheManager.global();
        OciCacheKey t1Quota = OciCacheKey.ofRegion(OciCacheDomain.QUOTA_SUMMARY, "ocid1.tenancy.a", "ap-tokyo-1", "always-free");
        OciCacheKey t1Block = OciCacheKey.ofRegion(OciCacheDomain.BLOCK_STORAGE, "ocid1.tenancy.a", "ap-tokyo-1", "overview");
        OciCacheKey t1Net = OciCacheKey.ofRegion(OciCacheDomain.NETWORK, "ocid1.tenancy.a", "ap-tokyo-1", "overview");
        OciCacheKey t1Regions = OciCacheKey.ofTenancy(OciCacheDomain.REGION_SUBSCRIPTION, "ocid1.tenancy.a", "subscribed");
        OciCacheKey t2Quota = OciCacheKey.ofRegion(OciCacheDomain.QUOTA_SUMMARY, "ocid1.tenancy.b", "ap-tokyo-1", "always-free");

        cache.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t1Quota, false, () -> "q1", v -> true);
        cache.getOrLoad(OciCacheDomain.BLOCK_STORAGE, t1Block, false, () -> "b1", v -> true);
        cache.getOrLoad(OciCacheDomain.NETWORK, t1Net, false, () -> "n1", v -> true);
        cache.getOrLoad(OciCacheDomain.REGION_SUBSCRIPTION, t1Regions, false, () -> "r1", v -> true);
        cache.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t2Quota, false, () -> "q2", v -> true);

        User user = new User();
        user.setTenancy("ocid1.tenancy.a");
        user.setRegion("ap-tokyo-1");
        SimpleAuthenticationDetailsProvider provider = mock(SimpleAuthenticationDetailsProvider.class);
        when(provider.getTenantId()).thenReturn("ocid1.tenancy.a");

        invalidator.onInstanceBootSuccess(new OracleInstanceSuccessEvent(this, user, null, provider));

        // 租户 A 的东京配额/块存储/网络已被驱逐
        assertFalse(cache.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t1Quota, false, () -> "q1-new", v -> true).isCached());
        assertFalse(cache.getOrLoad(OciCacheDomain.BLOCK_STORAGE, t1Block, false, () -> "b1-new", v -> true).isCached());
        assertFalse(cache.getOrLoad(OciCacheDomain.NETWORK, t1Net, false, () -> "n1-new", v -> true).isCached());
        // 租户 A 的区域订阅与租户 B 的配额缓存不受影响
        assertTrue(cache.getOrLoad(OciCacheDomain.REGION_SUBSCRIPTION, t1Regions, false, () -> "miss", v -> true).isCached());
        assertTrue(cache.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t2Quota, false, () -> "miss", v -> true).isCached());
    }

    @Test
    void vnicAndDomainInvalidationsTargetOnlyRequestedKeys() throws Exception {
        OciApiCacheManager cache = OciApiCacheManager.global();
        Tenant tenantA = new Tenant();
        tenantA.setId(1L);
        tenantA.setTenancy("ocid1.tenancy.a");
        tenantA.setRegionEn("ap-singapore-1");
        when(tenantRepository.findById(1L)).thenReturn(Optional.of(tenantA));

        InstanceDetails inst = new InstanceDetails();
        inst.setInstanceId("ocid1.instance.1");
        inst.setTenantId(1L);
        when(instanceDetailRepository.findByInstanceId("ocid1.instance.1")).thenReturn(inst);

        OciCacheKey vnic1 = OciCacheKey.ofGlobal(OciCacheDomain.VNIC, "ocid1.instance.1");
        OciCacheKey vnic2 = OciCacheKey.ofGlobal(OciCacheDomain.VNIC, "ocid1.instance.2");
        OciCacheKey iamA = OciCacheKey.ofTenancy(OciCacheDomain.IAM, "ocid1.tenancy.a", "users:1");
        OciCacheKey netA = OciCacheKey.ofRegion(OciCacheDomain.NETWORK, "ocid1.tenancy.a", "ap-singapore-1", "overview");

        cache.getOrLoad(OciCacheDomain.VNIC, vnic1, false, () -> "v1", v -> true);
        cache.getOrLoad(OciCacheDomain.VNIC, vnic2, false, () -> "v2", v -> true);
        cache.getOrLoad(OciCacheDomain.IAM, iamA, false, () -> "iam1", v -> true);
        cache.getOrLoad(OciCacheDomain.NETWORK, netA, false, () -> "net1", v -> true);

        invalidator.evictForInstanceVnic("ocid1.instance.1", 1L);

        assertFalse(cache.getOrLoad(OciCacheDomain.VNIC, vnic1, false, () -> "v1-new", v -> true).isCached());
        assertFalse(cache.getOrLoad(OciCacheDomain.NETWORK, netA, false, () -> "net1-new", v -> true).isCached());
        assertTrue(cache.getOrLoad(OciCacheDomain.VNIC, vnic2, false, () -> "miss", v -> true).isCached());
        assertTrue(cache.getOrLoad(OciCacheDomain.IAM, iamA, false, () -> "miss", v -> true).isCached());

        // 驱逐 IAM 后仅 IAM 失效
        invalidator.evictTenantDomains(1L, OciCacheDomain.IAM);
        assertFalse(cache.getOrLoad(OciCacheDomain.IAM, iamA, false, () -> "iam1-new", v -> true).isCached());
        assertTrue(cache.getOrLoad(OciCacheDomain.VNIC, vnic2, false, () -> "miss", v -> true).isCached());
    }
}

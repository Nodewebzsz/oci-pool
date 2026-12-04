package com.nodewebzsz.ociserver.cache;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ocicommon.enums.CloudTypeEnum;
import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.mock.MockDataService;
import com.nodewebzsz.ociserver.pojo.request.CostQueryRequest;
import com.nodewebzsz.ociserver.service.CostService;
import com.nodewebzsz.ociserver.service.factory.CloudCostServiceFactory;
import com.nodewebzsz.ociserver.service.impl.CloudBusinessServiceImpl;
import com.nodewebzsz.ociserver.utils.oracle.region.OciRegionSubscriptionUtils;
import com.oracle.bmc.identity.model.Region;
import com.oracle.bmc.identity.model.RegionSubscription;
import com.oracle.bmc.usageapi.model.UsageSummary;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

import java.math.BigDecimal;
import java.util.Arrays;
import java.util.Collections;
import java.util.Date;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.*;

/**
 * 阶段 3（L2 区域订阅差集去重、配额状态门控与每日账单缓存）单元测试
 */
class OciL2MetadataCacheTest {

    @BeforeEach
    void setUp() {
        OciApiCacheManager.setGlobal(new OciApiCacheManager(0L, System::currentTimeMillis));
    }

    @AfterEach
    void tearDown() {
        OciApiCacheManager.global().clearAll();
        OciApiCacheManager.setGlobal(new OciApiCacheManager());
    }

    @Test
    void regionSummaryComputesUnsubscribedInMemoryWithoutExtraCalls() {
        List<Region> all = Arrays.asList(
                Region.builder().key("NRT").name("ap-tokyo-1").build(),
                Region.builder().key("KIX").name("ap-osaka-1").build(),
                Region.builder().key("SIN").name("ap-singapore-1").build()
        );
        List<RegionSubscription> subscribed = Collections.singletonList(
                RegionSubscription.builder().regionKey("NRT").regionName("ap-tokyo-1").isHomeRegion(true).build()
        );

        List<Region> unsubscribed = OciRegionSubscriptionUtils.computeUnsubscribedRegions(all, subscribed);
        assertEquals(2, unsubscribed.size());
        assertEquals("KIX", unsubscribed.get(0).getKey());
        assertEquals("SIN", unsubscribed.get(1).getKey());
    }

    @Test
    void quotaSummaryValidatorRejectsPartialAndErrorStatuses() throws Exception {
        OciCacheKey key = OciCacheKey.ofRegion(OciCacheDomain.QUOTA_SUMMARY, "ocid1.tenancy.q", "ap-tokyo-1", "always-free");
        AtomicInteger calls = new AtomicInteger(0);

        // 首次返回 partial，不应被缓存
        OciApiCacheManager.global().getOrLoad(
                OciCacheDomain.QUOTA_SUMMARY,
                key,
                false,
                () -> {
                    calls.incrementAndGet();
                    Map<String, Object> m = new LinkedHashMap<String, Object>();
                    m.put("status", "partial");
                    return m;
                },
                map -> map != null && "ok".equals(map.get("status"))
        );

        // 第二次返回 ok，应触发重新加载并写入缓存
        OciApiCacheManager.global().getOrLoad(
                OciCacheDomain.QUOTA_SUMMARY,
                key,
                false,
                () -> {
                    calls.incrementAndGet();
                    Map<String, Object> m = new LinkedHashMap<String, Object>();
                    m.put("status", "ok");
                    return m;
                },
                map -> map != null && "ok".equals(map.get("status"))
        );

        // 第三次命中缓存，不再调用 loader
        OciApiCacheManager.global().getOrLoad(
                OciCacheDomain.QUOTA_SUMMARY,
                key,
                false,
                () -> {
                    calls.incrementAndGet();
                    Map<String, Object> m = new LinkedHashMap<String, Object>();
                    m.put("status", "ok");
                    return m;
                },
                map -> map != null && "ok".equals(map.get("status"))
        );
        assertEquals(2, calls.get());
    }

    @Test
    void dailyCostCachesByTenancyAndDateRangeAndSupportsRefresh() {
        Tenant tenant = new Tenant();
        tenant.setId(55L);
        tenant.setTenancy("ocid1.tenancy.cost");
        tenant.setCloudType(CloudTypeEnum.ORACLE_CLOUD.getType());

        TenantRepository tenantRepo = mock(TenantRepository.class);
        when(tenantRepo.findById(55L)).thenReturn(Optional.of(tenant));

        MockDataService mockDataService = mock(MockDataService.class);
        when(mockDataService.isMockEnabled()).thenReturn(false);

        CostService costService = mock(CostService.class);
        UsageSummary usage = UsageSummary.builder()
                .timeUsageStarted(new Date(1700000000000L))
                .computedAmount(new BigDecimal("1.25"))
                .currency("USD")
                .build();
        doReturn(Collections.singletonList(usage))
                .when(costService).queryCustomCost(any(Tenant.class), eq("2026-11-01"), eq("2026-11-30"));

        CloudCostServiceFactory factory = mock(CloudCostServiceFactory.class);
        when(factory.get(CloudTypeEnum.ORACLE_CLOUD)).thenReturn(costService);

        CloudBusinessServiceImpl service = new CloudBusinessServiceImpl();
        ReflectionTestUtils.setField(service, "tenantRepository", tenantRepo);
        ReflectionTestUtils.setField(service, "mockDataService", mockDataService);
        ReflectionTestUtils.setField(service, "cloudCostServiceFactory", factory);

        CostQueryRequest req = new CostQueryRequest();
        req.setTenantId("55");
        req.setStartDate("2026-11-01");
        req.setEndDate("2026-11-30");

        ApiResponse r1 = service.queryDailyCost(req);
        ApiResponse r2 = service.queryDailyCost(req);
        assertTrue(r1.isSuccess());
        assertTrue(r2.isSuccess());
        verify(costService, times(1)).queryCustomCost(any(Tenant.class), eq("2026-11-01"), eq("2026-11-30"));

        // 强制刷新触发第二次查询
        req.setRefresh(true);
        service.queryDailyCost(req);
        verify(costService, times(2)).queryCustomCost(any(Tenant.class), eq("2026-11-01"), eq("2026-11-30"));
    }
}

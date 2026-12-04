package com.nodewebzsz.ociserver.utils.oracle.region;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.oracle.bmc.identity.Identity;
import com.oracle.bmc.identity.model.Region;
import com.oracle.bmc.identity.model.RegionSubscription;
import com.oracle.bmc.identity.requests.ListRegionSubscriptionsRequest;
import com.oracle.bmc.identity.requests.ListRegionsRequest;
import com.oracle.bmc.identity.responses.ListRegionSubscriptionsResponse;
import com.oracle.bmc.identity.responses.ListRegionsResponse;
import com.oracle.bmc.model.BmcException;
import org.junit.jupiter.api.Test;

import java.util.Arrays;
import java.util.Collections;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.when;

class OciRegionCacheProfileTest {
    @Test
    void coldHotAndWriteAfterReadUseTheExpectedSdkRequests() {
        OciApiCacheManager previous = OciApiCacheManager.global();
        OciApiCacheManager manager = new OciApiCacheManager();
        OciApiCacheManager.setGlobal(manager);
        try {
            Tenant tenant = tenant();
            Identity sdk = mock(Identity.class);
            Region chicago = Region.builder().name("us-chicago-1").key("ORD").build();
            Region tokyo = Region.builder().name("ap-tokyo-1").key("NRT").build();
            when(sdk.listRegions(any(ListRegionsRequest.class)))
                    .thenReturn(ListRegionsResponse.builder().items(Arrays.asList(chicago, tokyo)).build());
            RegionSubscription home = RegionSubscription.builder().regionKey("ORD").isHomeRegion(true)
                    .status(RegionSubscription.Status.Ready).build();
            RegionSubscription newRegion = RegionSubscription.builder().regionKey("NRT")
                    .status(RegionSubscription.Status.Ready).build();
            AtomicInteger subscriptions = new AtomicInteger();
            when(sdk.listRegionSubscriptions(any(ListRegionSubscriptionsRequest.class))).thenAnswer(call ->
                    ListRegionSubscriptionsResponse.builder().items(subscriptions.get() == 0
                            ? Collections.singletonList(home) : Arrays.asList(home, newRegion)).build());

            // A cache cleared between requests models the no-reuse workload with the same SDK fixture.
            long[] cold = new long[60];
            long[] hot = new long[300];
            for (int attempt = 0; attempt < cold.length; attempt++) {
                manager.clearAll();
                cold[attempt] = timedRead(tenant, sdk, 1);
            }
            for (int attempt = 0; attempt < hot.length; attempt++) {
                hot[attempt] = timedRead(tenant, sdk, 1);
            }
            verify(sdk, times(cold.length)).listRegions(any(ListRegionsRequest.class));
            verify(sdk, times(cold.length)).listRegionSubscriptions(any(ListRegionSubscriptionsRequest.class));

            subscriptions.incrementAndGet();
            manager.evictByTenancy(tenant.getTenancy(), OciCacheDomain.REGION_SUBSCRIPTION);
            long afterWrite = timedRead(tenant, sdk, 0);
            verify(sdk, times(cold.length)).listRegions(any(ListRegionsRequest.class));
            verify(sdk, times(cold.length + 1)).listRegionSubscriptions(any(ListRegionSubscriptionsRequest.class));
            assertEquals((long) hot.length, manager.statsByDomain().get(OciCacheDomain.REGION_SUBSCRIPTION).get("hits"));
            System.out.printf(java.util.Locale.ROOT, "OCI_CACHE_PROFILE cold=%d rpc=%d hot=%d rpc=0 after_write_rpc=1 cold_p95_ms=%.4f hot_p95_ms=%.4f after_write_ms=%.4f rate_limit=0%n",
                    cold.length, 2 * cold.length, hot.length, p95Millis(cold), p95Millis(hot), afterWrite / 1_000_000d);
        } finally {
            OciApiCacheManager.setGlobal(previous);
        }
    }

    @Test
    void throttledSubscriptionLoadRetriesOnTheNextRead() {
        OciApiCacheManager previous = OciApiCacheManager.global();
        OciApiCacheManager manager = new OciApiCacheManager();
        OciApiCacheManager.setGlobal(manager);
        try {
            Tenant tenant = tenant();
            Identity sdk = mock(Identity.class);
            RegionSubscription home = RegionSubscription.builder().regionKey("ORD").isHomeRegion(true)
                    .status(RegionSubscription.Status.Ready).build();
            when(sdk.listRegionSubscriptions(any(ListRegionSubscriptionsRequest.class)))
                    .thenThrow(new BmcException(429, "TooManyRequests", "fixture throttled", "test"))
                    .thenReturn(ListRegionSubscriptionsResponse.builder().items(Collections.singletonList(home)).build());
            assertTrue(OciRegionSubscriptionUtils.getSubscribedRegions(tenant, false, sdk).isEmpty());
            assertEquals(Collections.singletonList(home), OciRegionSubscriptionUtils.getSubscribedRegions(tenant, false, sdk));
            assertEquals(Collections.singletonList(home), OciRegionSubscriptionUtils.getSubscribedRegions(tenant, false, sdk));
            verify(sdk, times(2)).listRegionSubscriptions(any(ListRegionSubscriptionsRequest.class));
            assertEquals(1L, manager.statsByDomain().get(OciCacheDomain.REGION_SUBSCRIPTION).get("failedLoads"));
        } finally {
            OciApiCacheManager.setGlobal(previous);
        }
    }

    private static long timedRead(Tenant tenant, Identity sdk, int unsubscribedCount) {
        long before = System.nanoTime();
        int actual = OciRegionSubscriptionUtils.computeUnsubscribedRegions(
                OciRegionSubscriptionUtils.getAllAvailableRegions(tenant, false, sdk),
                OciRegionSubscriptionUtils.getSubscribedRegions(tenant, false, sdk)).size();
        long elapsed = System.nanoTime() - before;
        assertEquals(unsubscribedCount, actual);
        return elapsed;
    }

    private static double p95Millis(long[] samples) {
        Arrays.sort(samples);
        return samples[(int) Math.ceil(samples.length * .95) - 1] / 1_000_000d;
    }

    private static Tenant tenant() {
        Tenant tenant = new Tenant();
        tenant.setId(32L);
        tenant.setTenancy("ocid1.tenancy.oc1..cache-profile");
        tenant.setRegion("us-chicago-1");
        return tenant;
    }
}

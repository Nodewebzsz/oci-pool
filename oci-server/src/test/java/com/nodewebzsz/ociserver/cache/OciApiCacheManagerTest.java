package com.nodewebzsz.ociserver.cache;

import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ocicommon.cache.OciCacheResult;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Consumer;

import static org.junit.jupiter.api.Assertions.*;

/**
 * OCI API 分级缓存管理器单元测试
 */
class OciApiCacheManagerTest {

    @ParameterizedTest
    @ValueSource(booleans = {true, false})
    void concurrentReadJoinsForcedRefreshOnColdKey(boolean forceSecond) throws Exception {
        OciApiCacheManager manager = new OciApiCacheManager();
        OciCacheDomain domain = OciCacheDomain.QUOTA_PAGE;
        OciCacheKey key = OciCacheKey.ofRegion(domain, "tenancy", "ap-tokyo-1", "compute:0:20");
        CountDownLatch loading = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        CountDownLatch secondStarted = new CountDownLatch(1);
        ExecutorService workers = Executors.newFixedThreadPool(2);
        try {
            Future<OciCacheResult<String>> first = workers.submit(() -> manager.getOrLoad(domain, key, true, () -> {
                loading.countDown();
                assertTrue(release.await(5, TimeUnit.SECONDS));
                return "first";
            }, null));
            assertTrue(loading.await(5, TimeUnit.SECONDS));
            Future<OciCacheResult<String>> second = workers.submit(() -> {
                secondStarted.countDown();
                return manager.getOrLoad(domain, key, forceSecond, () -> "duplicate", null);
            });
            assertTrue(secondStarted.await(5, TimeUnit.SECONDS));
            assertThrows(TimeoutException.class, () -> second.get(200, TimeUnit.MILLISECONDS));
            release.countDown();
            assertEquals("first", first.get(5, TimeUnit.SECONDS).getValue());
            assertEquals("first", second.get(5, TimeUnit.SECONDS).getValue());
        } finally {
            release.countDown();
            workers.shutdownNow();
        }
    }

    @Test
    void invalidationDetachesInFlightLoadsEvenBeforeTheirFirstCacheWrite() throws Exception {
        OciCacheDomain domain = OciCacheDomain.VNIC;
        OciCacheKey key = OciCacheKey.ofRegion(domain, "tenancy", "ap-tokyo-1", "instance");
        List<Consumer<OciApiCacheManager>> invalidators = Arrays.asList(
                manager -> manager.evictByTenancy("tenancy", domain),
                manager -> manager.evictByTenancyAndRegion("tenancy", "ap-tokyo-1", domain),
                manager -> manager.evictBySubKey(domain, "instance"),
                manager -> manager.evictDomain(domain),
                OciApiCacheManager::clearAll
        );
        for (Consumer<OciApiCacheManager> invalidate : invalidators) {
            OciApiCacheManager manager = new OciApiCacheManager();
            CountDownLatch loading = new CountDownLatch(1);
            CountDownLatch release = new CountDownLatch(1);
            ExecutorService workers = Executors.newFixedThreadPool(2);
            try {
                Future<OciCacheResult<String>> before = workers.submit(() -> manager.getOrLoad(domain, key, false, () -> {
                    loading.countDown();
                    assertTrue(release.await(5, TimeUnit.SECONDS));
                    return "before";
                }, null));
                assertTrue(loading.await(5, TimeUnit.SECONDS));
                invalidate.accept(manager);
                Future<OciCacheResult<String>> after = workers.submit(
                        () -> manager.getOrLoad(domain, key, false, () -> "after", null)
                );
                assertEquals("after", after.get(2, TimeUnit.SECONDS).getValue());
                release.countDown();
                assertEquals("before", before.get(5, TimeUnit.SECONDS).getValue());
                OciCacheResult<String> current = manager.getOrLoad(domain, key, true, () -> "unexpected", null);
                assertTrue(current.isCached());
                assertEquals("after", current.getValue());
            } finally {
                release.countDown();
                workers.shutdownNow();
            }
        }
    }

    @Test
    void scopeStaysUncachedUntilAcceptedOperationFinishes() throws Exception {
        OciApiCacheManager manager = new OciApiCacheManager();
        OciCacheDomain domain = OciCacheDomain.BLOCK_STORAGE;
        OciCacheKey key = OciCacheKey.ofRegion(domain, "tenancy", "ap-tokyo-1", "overview");
        OciCacheKey unrelated = OciCacheKey.ofRegion(domain, "tenancy", "ap-osaka-1", "overview");
        manager.getOrLoad(domain, key, false, () -> "before", null);
        manager.getOrLoad(domain, unrelated, false, () -> "other", null);

        OciApiCacheManager.Suspension first = manager.suspendWrites("tenancy", "ap-tokyo-1", domain);
        OciApiCacheManager.Suspension second = manager.suspendWrites("tenancy", "ap-tokyo-1", domain);
        try {
            assertFalse(manager.getOrLoad(domain, key, false, () -> "old OCI list", null).isCached());
            first.close();
            assertFalse(manager.getOrLoad(domain, key, false, () -> "old OCI list", null).isCached());
            assertFalse(manager.getOrLoad(domain, key, true, () -> "old OCI list", null).isCached());
            assertTrue(manager.getOrLoad(domain, unrelated, false, () -> "unexpected", null).isCached());
        } finally {
            first.close();
            second.close();
        }
        assertEquals("after", manager.getOrLoad(domain, key, false, () -> "after", null).getValue());
        assertTrue(manager.getOrLoad(domain, key, false, () -> "unexpected", null).isCached());
    }

    @Test
    void failedForcedLoadReleasesWaitersAndAllowsRetry() throws Exception {
        OciApiCacheManager manager = new OciApiCacheManager();
        OciCacheDomain domain = OciCacheDomain.QUOTA_SUMMARY;
        OciCacheKey key = OciCacheKey.ofTenancy(domain, "tenancy", "summary");
        CountDownLatch loading = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        IllegalStateException failure = new IllegalStateException("OCI timeout");
        ExecutorService workers = Executors.newFixedThreadPool(2);
        try {
            Future<OciCacheResult<String>> first = workers.submit(() -> manager.getOrLoad(domain, key, true, () -> {
                loading.countDown();
                assertTrue(release.await(5, TimeUnit.SECONDS));
                throw failure;
            }, null));
            assertTrue(loading.await(5, TimeUnit.SECONDS));
            Future<OciCacheResult<String>> second = workers.submit(
                    () -> manager.getOrLoad(domain, key, false, () -> "duplicate", null)
            );
            assertThrows(TimeoutException.class, () -> second.get(200, TimeUnit.MILLISECONDS));
            release.countDown();
            assertSame(failure, assertThrows(ExecutionException.class, () -> first.get(5, TimeUnit.SECONDS)).getCause());
            assertSame(failure, assertThrows(ExecutionException.class, () -> second.get(5, TimeUnit.SECONDS)).getCause());
            assertEquals("retry", manager.getOrLoad(domain, key, false, () -> "retry", null).getValue());
        } finally {
            release.countDown();
            workers.shutdownNow();
        }
    }

    @Test
    void cacheHitAndMissWorkAsExpected() throws Exception {
        AtomicLong clock = new AtomicLong(1_000_000L);
        OciApiCacheManager manager = new OciApiCacheManager(5_000L, clock::get);
        OciCacheKey key = OciCacheKey.ofRegion(OciCacheDomain.QUOTA_SUMMARY, "ocid1.tenancy.a", "ap-tokyo-1", "summary");
        AtomicInteger calls = new AtomicInteger(0);

        OciCacheResult<String> first = manager.getOrLoad(
                OciCacheDomain.QUOTA_SUMMARY,
                key,
                false,
                () -> "v" + calls.incrementAndGet(),
                v -> v != null && !v.isEmpty()
        );
        assertFalse(first.isCached());
        assertEquals("v1", first.getValue());
        assertEquals(1_000_000L, first.getCachedAtMs());

        clock.addAndGet(1000L);
        OciCacheResult<String> second = manager.getOrLoad(
                OciCacheDomain.QUOTA_SUMMARY,
                key,
                false,
                () -> "v" + calls.incrementAndGet(),
                v -> v != null && !v.isEmpty()
        );
        assertTrue(second.isCached());
        assertEquals("v1", second.getValue());
        assertEquals(1, calls.get());
    }

    @Test
    void singleFlightCoalescesConcurrentRequests() throws Exception {
        OciApiCacheManager manager = new OciApiCacheManager();
        OciCacheKey key = OciCacheKey.ofRegion(OciCacheDomain.QUOTA_PAGE, "ocid1.tenancy.sf", "ap-tokyo-1", "compute:0:20");
        AtomicInteger loaderCalls = new AtomicInteger(0);
        CountDownLatch started = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);

        ExecutorService pool = Executors.newFixedThreadPool(8);
        try {
            List<Future<OciCacheResult<String>>> futures = new ArrayList<Future<OciCacheResult<String>>>();
            for (int i = 0; i < 8; i++) {
                futures.add(pool.submit(() -> manager.getOrLoad(
                        OciCacheDomain.QUOTA_PAGE,
                        key,
                        false,
                        () -> {
                            int count = loaderCalls.incrementAndGet();
                            started.countDown();
                            release.await();
                            return "loaded-" + count;
                        },
                        v -> true
                )));
            }
            started.await();
            Thread.sleep(60L);
            release.countDown();

            for (Future<OciCacheResult<String>> f : futures) {
                OciCacheResult<String> res = f.get();
                assertEquals("loaded-1", res.getValue());
            }
            assertEquals(1, loaderCalls.get(), "并发同键请求必须合并为单次上游调用");
        } finally {
            pool.shutdownNow();
        }
    }

    @Test
    void validatorRejectionAndExceptionsNeverPolluteCache() throws Exception {
        OciApiCacheManager manager = new OciApiCacheManager();
        OciCacheKey key = OciCacheKey.ofRegion(OciCacheDomain.QUOTA_SUMMARY, "ocid1.tenancy.err", "ap-osaka-1", "summary");
        AtomicInteger calls = new AtomicInteger(0);

        // 第一次返回残缺值（校验拒绝）
        OciCacheResult<String> partial = manager.getOrLoad(
                OciCacheDomain.QUOTA_SUMMARY,
                key,
                false,
                () -> {
                    calls.incrementAndGet();
                    return "partial";
                },
                "ok"::equals
        );
        assertFalse(partial.isCached());
        assertEquals("partial", partial.getValue());

        // 第二次抛异常
        assertThrows(IllegalStateException.class, () -> manager.getOrLoad(
                OciCacheDomain.QUOTA_SUMMARY,
                key,
                false,
                () -> {
                    calls.incrementAndGet();
                    throw new IllegalStateException("timeout");
                },
                "ok"::equals
        ));

        // 第三次恢复成功，应重新触发 loader 并成功落缓存
        OciCacheResult<String> ok = manager.getOrLoad(
                OciCacheDomain.QUOTA_SUMMARY,
                key,
                false,
                () -> {
                    calls.incrementAndGet();
                    return "ok";
                },
                "ok"::equals
        );
        assertFalse(ok.isCached());
        assertEquals("ok", ok.getValue());
        assertEquals(3, calls.get());

        // 第四次命中缓存
        OciCacheResult<String> hit = manager.getOrLoad(
                OciCacheDomain.QUOTA_SUMMARY,
                key,
                false,
                () -> {
                    calls.incrementAndGet();
                    return "should-not-run";
                },
                "ok"::equals
        );
        assertTrue(hit.isCached());
        assertEquals("ok", hit.getValue());
        assertEquals(3, calls.get());
    }

    @Test
    void forceRefreshRespectsCooldownAndOverwritesAfterCooldown() throws Exception {
        AtomicLong clock = new AtomicLong(2_000_000L);
        OciApiCacheManager manager = new OciApiCacheManager(5_000L, clock::get);
        OciCacheKey key = OciCacheKey.ofTenancy(OciCacheDomain.REGION_SUBSCRIPTION, "ocid1.tenancy.r", "subscribed");
        AtomicInteger calls = new AtomicInteger(0);

        OciCacheResult<List<String>> first = manager.getOrLoad(
                OciCacheDomain.REGION_SUBSCRIPTION,
                key,
                false,
                () -> Collections.singletonList("call-" + calls.incrementAndGet()),
                list -> list != null && !list.isEmpty()
        );
        assertEquals(Collections.singletonList("call-1"), first.getValue());

        // 冷却期内（+2s < 5s）点强制刷新：返回刚刷新的缓存值，不冲击上游
        clock.addAndGet(2_000L);
        OciCacheResult<List<String>> withinCooldown = manager.getOrLoad(
                OciCacheDomain.REGION_SUBSCRIPTION,
                key,
                true,
                () -> Collections.singletonList("call-" + calls.incrementAndGet()),
                list -> list != null && !list.isEmpty()
        );
        assertTrue(withinCooldown.isCached());
        assertEquals(Collections.singletonList("call-1"), withinCooldown.getValue());
        assertEquals(1, calls.get());

        // 超过冷却期（+4s，总 +6s >= 5s）点强制刷新：穿透上游并覆盖缓存
        clock.addAndGet(4_000L);
        OciCacheResult<List<String>> refreshed = manager.getOrLoad(
                OciCacheDomain.REGION_SUBSCRIPTION,
                key,
                true,
                () -> Collections.singletonList("call-" + calls.incrementAndGet()),
                list -> list != null && !list.isEmpty()
        );
        assertFalse(refreshed.isCached());
        assertEquals(Collections.singletonList("call-2"), refreshed.getValue());
        assertEquals(2, calls.get());
    }

    @Test
    void targetedEvictionIsolatesTenantsAndRegions() throws Exception {
        OciApiCacheManager manager = new OciApiCacheManager();
        OciCacheKey t1TokyoQuota = OciCacheKey.ofRegion(OciCacheDomain.QUOTA_SUMMARY, "ocid1.tenancy.1", "ap-tokyo-1", "s");
        OciCacheKey t1OsakaQuota = OciCacheKey.ofRegion(OciCacheDomain.QUOTA_SUMMARY, "ocid1.tenancy.1", "ap-osaka-1", "s");
        OciCacheKey t2TokyoQuota = OciCacheKey.ofRegion(OciCacheDomain.QUOTA_SUMMARY, "ocid1.tenancy.2", "ap-tokyo-1", "s");
        OciCacheKey t1Regions = OciCacheKey.ofTenancy(OciCacheDomain.REGION_SUBSCRIPTION, "ocid1.tenancy.1", "sub");

        manager.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t1TokyoQuota, false, () -> "t1-tokyo", v -> true);
        manager.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t1OsakaQuota, false, () -> "t1-osaka", v -> true);
        manager.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t2TokyoQuota, false, () -> "t2-tokyo", v -> true);
        manager.getOrLoad(OciCacheDomain.REGION_SUBSCRIPTION, t1Regions, false, () -> Arrays.asList("NRT", "KIX"), v -> true);

        // 仅驱逐租户1东京区域的配额
        manager.evictByTenancyAndRegion("ocid1.tenancy.1", "ap-tokyo-1", OciCacheDomain.QUOTA_SUMMARY);

        assertFalse(manager.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t1TokyoQuota, false, () -> "reloaded", v -> true).isCached());
        assertTrue(manager.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t1OsakaQuota, false, () -> "miss", v -> true).isCached());
        assertTrue(manager.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t2TokyoQuota, false, () -> "miss", v -> true).isCached());
        assertTrue(manager.getOrLoad(OciCacheDomain.REGION_SUBSCRIPTION, t1Regions, false, () -> Collections.emptyList(), v -> true).isCached());

        // 驱逐租户1全区域配额
        manager.evictByTenancy("ocid1.tenancy.1", OciCacheDomain.QUOTA_SUMMARY);
        assertFalse(manager.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t1OsakaQuota, false, () -> "reloaded-osaka", v -> true).isCached());
        assertTrue(manager.getOrLoad(OciCacheDomain.QUOTA_SUMMARY, t2TokyoQuota, false, () -> "miss", v -> true).isCached());
        assertTrue(manager.getOrLoad(OciCacheDomain.REGION_SUBSCRIPTION, t1Regions, false, () -> Collections.emptyList(), v -> true).isCached());
    }
}

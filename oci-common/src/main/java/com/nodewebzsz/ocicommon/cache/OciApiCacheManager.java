package com.nodewebzsz.ocicommon.cache;

import com.github.benmanes.caffeine.cache.Cache;
import com.github.benmanes.caffeine.cache.Caffeine;
import com.github.benmanes.caffeine.cache.stats.CacheStats;
import lombok.extern.slf4j.Slf4j;

import java.util.Arrays;
import java.util.Collections;
import java.util.EnumMap;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.LongAdder;
import java.util.function.LongSupplier;
import java.util.function.Predicate;

/**
 * OCI API 统一分级内存缓存管理器（基于 Caffeine，无 Redis 强依赖）
 * <p>
 * 核心特性：
 * 1. 按 {@link OciCacheTier} 隔离不同过期时长与容量上限；
 * 2. 并发单飞合并（Single-Flight）：相同 Key 并发请求只发一次上游 OCI RPC；
 * 3. 严格结果校验：仅当 validator 返回 true 时才写入缓存，异常与残缺态绝不污染缓存；
 * 4. 强制刷新防连击：refresh=true 在冷却期内复用刚刷新的缓存，超冷却期穿透重拉；
 * 5. 按 tenancy / region / subKey 精准主动失效。
 */
@Slf4j
public class OciApiCacheManager {

    /** 强制刷新默认冷却时长（5 秒），防止用户连点刷新触发 OCI 429 限流 */
    public static final long DEFAULT_REFRESH_COOLDOWN_MS = 5_000L;

    private static volatile OciApiCacheManager globalInstance = new OciApiCacheManager();

    private final Map<OciCacheTier, Cache<OciCacheKey, CacheEntry>> tierCaches;
    // Only bookkeeping holds this lock. OCI requests and waits run outside it.
    private final Object cacheState = new Object();
    private final Map<OciCacheKey, CompletableFuture<OciCacheResult<?>>> inFlight = new HashMap<>();
    private final Set<Predicate<OciCacheKey>> suspendedScopes = new HashSet<>();
    private final Map<OciCacheDomain, DomainMetrics> domainMetrics = new EnumMap<>(OciCacheDomain.class);
    private final long refreshCooldownMs;
    private final LongSupplier clockMs;

    public OciApiCacheManager() {
        this(DEFAULT_REFRESH_COOLDOWN_MS, System::currentTimeMillis);
    }

    public OciApiCacheManager(long refreshCooldownMs, LongSupplier clockMs) {
        this.refreshCooldownMs = Math.max(0L, refreshCooldownMs);
        this.clockMs = clockMs != null ? clockMs : System::currentTimeMillis;
        EnumMap<OciCacheTier, Cache<OciCacheKey, CacheEntry>> map =
                new EnumMap<OciCacheTier, Cache<OciCacheKey, CacheEntry>>(OciCacheTier.class);
        for (OciCacheTier tier : OciCacheTier.values()) {
            Cache<OciCacheKey, CacheEntry> cache = Caffeine.newBuilder()
                    .maximumSize(tier.getMaxSize())
                    .expireAfterWrite(tier.getTtlMs(), TimeUnit.MILLISECONDS)
                    .recordStats()
                    .build();
            map.put(tier, cache);
        }
        this.tierCaches = Collections.unmodifiableMap(map);
        for (OciCacheDomain domain : OciCacheDomain.values()) {
            domainMetrics.put(domain, new DomainMetrics());
        }
    }

    /**
     * 获取全局共享缓存管理器（Spring 启动时由 CommonCacheAutoConfiguration 绑定为同一 Bean）
     */
    public static OciApiCacheManager global() {
        return globalInstance;
    }

    /**
     * 绑定全局缓存管理器实例
     */
    public static void setGlobal(OciApiCacheManager instance) {
        if (instance != null) {
            globalInstance = instance;
        }
    }

    /**
     * 读取或加载缓存
     *
     * @param domain    业务缓存域
     * @param key       复合缓存键
     * @param refresh   是否强制刷新
     * @param loader    上游 OCI 数据加载器
     * @param validator 结果可缓存性校验器（返回 false 时仍返回结果给调用方，但不落缓存）
     * @return 缓存结果包装（含是否命中与写入时间）
     * @throws Exception loader 抛出的原始受检或非受检异常
     */
    @SuppressWarnings("unchecked")
    public <T> OciCacheResult<T> getOrLoad(
            OciCacheDomain domain,
            OciCacheKey key,
            boolean refresh,
            Callable<T> loader,
            Predicate<T> validator) throws Exception {
        if (domain == null || key == null || key.getDomain() != domain || loader == null) {
            throw new IllegalArgumentException("A matching domain and key and a loader are required");
        }
        DomainMetrics metrics = domainMetrics.get(domain);
        Cache<OciCacheKey, CacheEntry> cache = tierCaches.get(domain.getTier());
        CompletableFuture<OciCacheResult<?>> flight;
        boolean leader;
        synchronized (cacheState) {
            CacheEntry existing = cache.getIfPresent(key);
            if (existing != null && (!refresh || (refreshCooldownMs > 0L
                    && clockMs.getAsLong() - existing.savedAtMs < refreshCooldownMs))) {
                metrics.hits.increment();
                return new OciCacheResult<>((T) existing.value, true, existing.savedAtMs);
            }

            metrics.misses.increment();
            flight = inFlight.get(key);
            leader = flight == null;
            if (leader) {
                flight = new CompletableFuture<>();
                inFlight.put(key, flight);
            }
        }

        if (!leader) {
            metrics.joined.increment();
            if (refresh) {
                metrics.refreshJoined.increment();
            }
            try {
                return (OciCacheResult<T>) flight.join();
            } catch (CompletionException error) {
                Throwable cause = error.getCause();
                if (cause instanceof Exception) {
                    throw (Exception) cause;
                }
                if (cause instanceof Error) {
                    throw (Error) cause;
                }
                throw error;
            }
        }

        metrics.loads.increment();
        long started = System.nanoTime();
        try {
            T value = loader.call();
            long loadedAt = clockMs.getAsLong();
            boolean cacheable = value != null && (validator == null || validator.test(value));
            if (!cacheable) {
                metrics.rejected.increment();
            }
            OciCacheResult<T> result = new OciCacheResult<>(value, false, loadedAt);
            synchronized (cacheState) {
                // Invalidation detaches this flight. A replacement flight may already own the key.
                if (inFlight.remove(key, flight) && cacheable
                        && suspendedScopes.stream().noneMatch(scope -> scope.test(key))) {
                    cache.put(key, new CacheEntry(value, loadedAt));
                }
            }
            flight.complete(result);
            return result;
        } catch (Exception | Error error) {
            metrics.failed.increment();
            synchronized (cacheState) {
                inFlight.remove(key, flight);
            }
            flight.completeExceptionally(error);
            throw error;
        } finally {
            metrics.loadNanos.add(System.nanoTime() - started);
        }
    }

    /**
     * 驱逐指定业务域的全部缓存
     */
    public void evictDomain(OciCacheDomain domain) {
        if (domain == null) {
            return;
        }
        invalidate(EnumSet.of(domain.getTier()), key -> key.getDomain() == domain);
    }

    /**
     * 按主租户 OCID 精准驱逐指定域缓存（domains 为空时驱逐该租户在所有域的缓存）
     */
    public void evictByTenancy(String tenancy, OciCacheDomain... domains) {
        String targetTenancy = tenancy == null ? "" : tenancy.trim();
        if (targetTenancy.isEmpty()) {
            return;
        }
        Set<OciCacheDomain> domainFilter = toDomainSet(domains);
        invalidate(targetTiers(domainFilter), key -> targetTenancy.equals(key.getTenancy())
                && (domainFilter.isEmpty() || domainFilter.contains(key.getDomain())));
    }

    /**
     * 按主租户 OCID 与标准区域代码精准驱逐指定域缓存
     */
    public void evictByTenancyAndRegion(String tenancy, String regionCode, OciCacheDomain... domains) {
        String targetTenancy = tenancy == null ? "" : tenancy.trim();
        if (targetTenancy.isEmpty()) {
            return;
        }
        String normalizedRegion = OciCacheKey.normalizeRegion(regionCode, regionCode);
        if (normalizedRegion.isEmpty()) {
            evictByTenancy(targetTenancy, domains);
            return;
        }
        Set<OciCacheDomain> domainFilter = toDomainSet(domains);
        invalidate(targetTiers(domainFilter), key -> targetTenancy.equals(key.getTenancy())
                && normalizedRegion.equals(key.getRegionCode())
                && (domainFilter.isEmpty() || domainFilter.contains(key.getDomain())));
    }

    /**
     * 按业务域与子键精准驱逐（例如按 instanceId 驱逐 VNIC 缓存）
     */
    public void evictBySubKey(OciCacheDomain domain, String subKey) {
        if (domain == null || subKey == null || subKey.trim().isEmpty()) {
            return;
        }
        String target = subKey.trim();
        invalidate(EnumSet.of(domain.getTier()), key -> key.getDomain() == domain && target.equals(key.getSubKey()));
    }

    public interface Suspension extends AutoCloseable {
        @Override
        void close();
    }

    /** Prevent an accepted asynchronous mutation from repopulating its scope with stale lists. */
    public Suspension suspendWrites(String tenancy, String region, OciCacheDomain... domains) {
        String targetTenancy = tenancy == null ? "" : tenancy.trim();
        if (targetTenancy.isEmpty()) {
            return () -> {};
        }
        String targetRegion = OciCacheKey.normalizeRegion(region, region);
        Set<OciCacheDomain> selected = toDomainSet(domains);
        Set<OciCacheTier> tiers = targetTiers(selected);
        Predicate<OciCacheKey> scope = key -> targetTenancy.equals(key.getTenancy())
                && (targetRegion.isEmpty() || targetRegion.equals(key.getRegionCode()))
                && (selected.isEmpty() || selected.contains(key.getDomain()));
        synchronized (cacheState) {
            suspendedScopes.add(scope);
            invalidate(tiers, scope);
        }
        return () -> {
            synchronized (cacheState) {
                if (suspendedScopes.remove(scope)) {
                    invalidate(tiers, scope);
                }
            }
        };
    }

    /**
     * 清空全部层级缓存
     */
    public void clearAll() {
        synchronized (cacheState) {
            inFlight.clear();
            for (Cache<OciCacheKey, CacheEntry> cache : tierCaches.values()) {
                cache.invalidateAll();
            }
        }
    }

    private void invalidate(Set<OciCacheTier> tiers, Predicate<OciCacheKey> matches) {
        synchronized (cacheState) {
            inFlight.keySet().removeIf(matches);
            for (OciCacheTier tier : tiers) {
                tierCaches.get(tier).asMap().keySet().removeIf(matches);
            }
        }
    }

    /**
     * 获取各层级缓存运行统计（供运维诊断或单测核验）
     */
    public Map<String, Map<String, Object>> statsSnapshot() {
        Map<String, Map<String, Object>> snapshot = new LinkedHashMap<String, Map<String, Object>>();
        for (Map.Entry<OciCacheTier, Cache<OciCacheKey, CacheEntry>> entry : tierCaches.entrySet()) {
            CacheStats stats = entry.getValue().stats();
            Map<String, Object> item = new LinkedHashMap<String, Object>();
            item.put("size", entry.getValue().estimatedSize());
            item.put("hitCount", stats.hitCount());
            item.put("missCount", stats.missCount());
            item.put("hitRate", stats.hitRate());
            item.put("evictionCount", stats.evictionCount());
            snapshot.put(entry.getKey().name(), item);
        }
        return snapshot;
    }

    /** Cache-level observations. A loader can perform several OCI RPCs. */
    public Map<OciCacheDomain, Map<String, Long>> statsByDomain() {
        Map<OciCacheDomain, Map<String, Long>> snapshot = new EnumMap<>(OciCacheDomain.class);
        domainMetrics.forEach((domain, metrics) -> snapshot.put(domain, metrics.snapshot()));
        return snapshot;
    }

    private static final class DomainMetrics {
        private final LongAdder hits = new LongAdder();
        private final LongAdder misses = new LongAdder();
        private final LongAdder joined = new LongAdder();
        private final LongAdder refreshJoined = new LongAdder();
        private final LongAdder loads = new LongAdder();
        private final LongAdder failed = new LongAdder();
        private final LongAdder rejected = new LongAdder();
        private final LongAdder loadNanos = new LongAdder();

        private Map<String, Long> snapshot() {
            Map<String, Long> values = new LinkedHashMap<>();
            values.put("hits", hits.sum());
            values.put("misses", misses.sum());
            values.put("joined", joined.sum());
            values.put("joinedRefreshes", refreshJoined.sum());
            values.put("loads", loads.sum());
            values.put("failedLoads", failed.sum());
            values.put("rejectedResults", rejected.sum());
            values.put("totalLoadNanos", loadNanos.sum());
            return values;
        }
    }

    private static Set<OciCacheDomain> toDomainSet(OciCacheDomain... domains) {
        if (domains == null || domains.length == 0) {
            return Collections.emptySet();
        }
        EnumSet<OciCacheDomain> set = EnumSet.noneOf(OciCacheDomain.class);
        set.addAll(Arrays.asList(domains));
        return set;
    }

    private static Set<OciCacheTier> targetTiers(Set<OciCacheDomain> domainFilter) {
        if (domainFilter.isEmpty()) {
            return EnumSet.allOf(OciCacheTier.class);
        }
        EnumSet<OciCacheTier> tiers = EnumSet.noneOf(OciCacheTier.class);
        for (OciCacheDomain d : domainFilter) {
            if (d != null) {
                tiers.add(d.getTier());
            }
        }
        return tiers;
    }

    private static final class CacheEntry {
        final Object value;
        final long savedAtMs;

        CacheEntry(Object value, long savedAtMs) {
            this.value = value;
            this.savedAtMs = savedAtMs;
        }
    }
}

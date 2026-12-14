package com.nodewebzsz.ociserver.service.quota;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ociserver.config.TenantProxyBinder;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.oracle.bmc.limits.model.ResourceAvailability;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import javax.annotation.PreDestroy;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.function.BiFunction;
import java.util.function.LongSupplier;

@Slf4j
@Service
public class QuotaService {
    private final QuotaStore store;
    private final TenantRepository tenants;
    private final LongSupplier clock;
    private final BiFunction<Tenant, String, QuotaSource> sources;
    private final Object[] locks = new Object[256];
    private final Set<String> queued = ConcurrentHashMap.newKeySet();
    private final ThreadPoolExecutor workers = new ThreadPoolExecutor(2, 2, 30, TimeUnit.SECONDS,
            new ArrayBlockingQueue<>(64), task -> {
                Thread thread = new Thread(task, "quota-refresh");
                thread.setDaemon(true);
                return thread;
            });

    @Autowired
    public QuotaService(QuotaStore store, TenantRepository tenants) {
        this(store, tenants, System::currentTimeMillis, QuotaSource::new);
    }

    QuotaService(QuotaStore store, TenantRepository tenants, LongSupplier clock,
                 BiFunction<Tenant, String, QuotaSource> sources) {
        this.store = store;
        this.tenants = tenants;
        this.clock = clock;
        this.sources = sources;
        for (int i = 0; i < locks.length; i++) locks[i] = new Object();
    }

    @PreDestroy
    public void close() {
        workers.shutdownNow();
    }

    public Map<String, Object> page(Tenant tenant, String service, int page, int size, boolean force) {
        if (page < 0 || size < 1 || size > 500 || service == null || !service.matches("[a-zA-Z0-9_-]{1,128}")) {
            throw new IllegalArgumentException("配额服务名或分页参数无效");
        }
        return query(tenant, service, page, size, force, false);
    }

    public Map<String, Object> summary(Tenant tenant, boolean force) {
        return query(tenant, null, 0, 0, force, false);
    }

    private Map<String, Object> query(Tenant tenant, String service, int page, int size, boolean force, boolean background) {
        OciPermissions.require(tenant, "BASIC_READ");
        QuotaStore.Settings settings = store.settings();
        Query query = new Query(settings, force, background);
        if (service == null) {
            read(tenant, "compute", query, 0, 0);
            read(tenant, "block-storage", query, 0, 0);
            String status = query.partial || query.found > 0 ? "partial" : "empty";
            query.result.put("status", query.found == 3 && !query.partial ? "ok" : status);
        } else {
            read(tenant, service, query, page, size);
            query.result.put("service", service);
        }
        boolean updating = query.schedule && enqueue(tenant, service, page, size);
        String source = "DATABASE";
        if (query.calls > 0) source = background ? "BACKGROUND" : force ? "MANUAL_REFRESH" : "OCI";
        query.result.put("region", tenant.getRegion() == null ? "" : tenant.getRegion());
        query.result.put("regionEn", tenant.getRegionEn() == null ? "" : tenant.getRegionEn());
        query.result.put("cached", query.calls == 0 && query.oldest > 0);
        query.result.put("cachedAt", query.oldest);
        query.result.put("cacheMode", settings.mode);
        query.result.put("source", source);
        query.result.put("stale", query.stale);
        query.result.put("refreshing", updating);
        query.result.put("partial", query.partial);
        query.result.put("ociCalls", query.calls);
        log.info("[Quota] tenant={} service={} page={} size={} source={} mode={} stale={} partial={} ociCalls={} oldest={} reasons={}",
                tenant.getId(), service == null ? "always-free" : service, page, size, source, settings.mode,
                query.stale, query.partial, query.calls, query.oldest, query.reasons);
        return query.result;
    }

    private boolean enqueue(Tenant tenant, String service, int page, int size) {
        String key = new QuotaStore.Scope(tenant, service).key;
        String task = key + "|" + page + "|" + size;
        if (!queued.add(task)) return true;
        Long id = tenant.getId();
        try {
            workers.execute(() -> {
                try {
                    Tenant current = tenants.findById(id).orElse(null);
                    if (current != null && key.equals(new QuotaStore.Scope(current, service).key)
                            && "smart".equals(store.settings().mode)) {
                        query(current, service, page, size, false, true);
                    }
                } catch (RuntimeException error) {
                    log.warn("[Quota] 后台更新失败 tenant={} reason={}", id, error.getClass().getSimpleName());
                } finally {
                    TenantProxyBinder.clear();
                    queued.remove(task);
                }
            });
            return true;
        } catch (RejectedExecutionException full) {
            queued.remove(task);
            return false;
        }
    }

    private void read(Tenant tenant, String service, Query query, int page, int size) {
        QuotaStore.Scope scope = new QuotaStore.Scope(tenant, service);
        // Concurrent summary and detail requests re-read the same service after the first writer finishes.
        synchronized (locks[Math.floorMod(scope.key.hashCode(), locks.length)]) {
            try (QuotaSource source = sources.apply(tenant, service)) {
                QuotaSnapshot snapshot = store.begin(scope);
                query.suspended = scope.suspended;
                query.syncedAt = 0;
                query.changed = false;
                query.checkedDomains = false;
                try {
                    if (query.background && snapshot.catalog.fetchedAt == 0) return;
                    query.load(snapshot.catalog, query.catalogTtl, () -> source.catalog(snapshot));
                    if (size > 0) {
                        query.page(snapshot, source, page, size);
                    } else if ("compute".equals(service)) {
                        query.metric(snapshot, source, "armCore", 4, "standard-a1-core-count", "a1-core-count");
                        query.metric(snapshot, source, "armMemory", 24, "standard-a1-memory-count", "a1-memory-count");
                    } else {
                        query.metric(snapshot, source, "blockStorage", 200, "total-storage-gb", "total-storage-bytes", "volume-size-gb");
                    }
                } finally {
                    query.calls += source.calls;
                    store.finish(scope, snapshot, source.calls, query.syncedAt, query.changed);
                }
            }
        }
    }

    private final class Query {
        final Map<String, Object> result = new LinkedHashMap<>();
        final Set<String> reasons = new LinkedHashSet<>();
        final long requestedAt = clock.getAsLong();
        final boolean force;
        final boolean background;
        final boolean smart;
        final boolean refreshExpired;
        final long usageTtl;
        final long catalogTtl;
        int calls;
        int found;
        long oldest;
        long syncedAt;
        boolean suspended;
        boolean changed;
        boolean checkedDomains;
        boolean partial;
        boolean stale;
        boolean schedule;

        Query(QuotaStore.Settings settings, boolean force, boolean background) {
            this.force = force;
            this.background = background;
            smart = "smart".equals(settings.mode);
            refreshExpired = background || "realtime".equals(settings.mode);
            usageTtl = settings.usageTtl();
            catalogTtl = TimeUnit.DAYS.toMillis(settings.catalogDays);
        }

        void load(QuotaSnapshot.Freshness entry, long ttl, Runnable fetch) {
            long now = clock.getAsLong();
            if (!suspended && entry.needsLoad(requestedAt, ttl, force, refreshExpired)) {
                changed = true;
                if (force) reasons.add("MANUAL");
                else if (entry.dirty) reasons.add("MUTATION");
                else if (entry.failures > 0) reasons.add("RETRY");
                else reasons.add(entry.fetchedAt == 0 ? "MISS" : "EXPIRED");
                try {
                    fetch.run();
                    syncedAt = clock.getAsLong();
                    entry.success(syncedAt, force);
                } catch (RuntimeException error) {
                    entry.failed(clock.getAsLong(), force, error);
                }
            } else if (!suspended && smart && !background && entry.needsLoad(requestedAt, ttl, false, true)) {
                schedule = true;
            } else if (suspended) {
                reasons.add("MUTATION_PENDING");
            } else if (force) {
                reasons.add("COOLDOWN");
            } else if (entry.retryAt > now) {
                reasons.add("BACKOFF");
            }
            partial |= entry.failures > 0 || entry.fetchedAt == 0;
            stale |= entry.dirty || entry.expired(now, ttl) || (entry.failures > 0 && entry.fetchedAt > 0);
        }

        void page(QuotaSnapshot snapshot, QuotaSource source, int page, int size) {
            List<String> positive = new ArrayList<>();
            snapshot.definitions.forEach((name, definition) -> {
                if (definition.positive) positive.add(name);
            });
            int from = (int) Math.min((long) page * size, positive.size());
            int end = Math.min(from + size, positive.size());
            List<Map<String, Object>> items = new ArrayList<>();
            for (String name : positive.subList(from, end)) {
                items.add(item(snapshot, source, name, snapshot.definitions.get(name).perDomain));
            }
            if (items.isEmpty()) recordTime(snapshot.catalog.fetchedAt);
            if (snapshot.catalog.fetchedAt == 0) result.put("error", suspended ? "资源变更中，请稍后查询" : "配额目录暂不可用");
            result.put("items", items);
            result.put("page", page);
            result.put("pageSize", size);
            result.put("hasNextPage", end < positive.size());
        }

        void metric(QuotaSnapshot snapshot, QuotaSource source, String field, long baseline, String... candidates) {
            Map<String, Object> metric = new LinkedHashMap<>();
            boolean previousPartial = partial;
            boolean listed = false;
            for (String name : candidates) {
                if (snapshot.definitions.containsKey(name)) listed = true;
            }
            for (String name : candidates) {
                QuotaSnapshot.Definition definition = snapshot.definitions.get(name);
                if (listed && definition == null) continue;
                partial = previousPartial;
                // Some credentials can read a named metric even when the catalog omits it.
                Map<String, QuotaSnapshot.Usage> saved = snapshot.usage.get(name);
                boolean perDomain = definition != null ? definition.perDomain
                        : saved != null && saved.keySet().stream().anyMatch(domain -> !domain.isEmpty());
                metric = item(snapshot, source, name, perDomain);
                if (definition == null && !perDomain && !Boolean.TRUE.equals(metric.get("found"))) {
                    partial = previousPartial;
                    metric = item(snapshot, source, name, true);
                }
                if (Boolean.TRUE.equals(metric.get("found"))) {
                    found++;
                    break;
                }
            }
            metric.putIfAbsent("found", false);
            metric.put("freeBaseline", baseline);
            result.put(field, metric);
        }

        Map<String, Object> item(QuotaSnapshot snapshot, QuotaSource source, String name, boolean perDomain) {
            if (perDomain && !checkedDomains) {
                load(snapshot.domainList, catalogTtl, () -> source.domains(snapshot));
                checkedDomains = true;
            }
            Map<String, QuotaSnapshot.Usage> usage = snapshot.usage.computeIfAbsent(name, key -> new LinkedHashMap<>());
            List<String> domains = perDomain ? snapshot.domains : Collections.singletonList("");
            boolean complete = !domains.isEmpty();
            boolean historical = false;
            long used = 0, available = 0, time = Long.MAX_VALUE;
            for (String domain : domains) {
                QuotaSnapshot.Usage entry = usage.computeIfAbsent(domain, key -> new QuotaSnapshot.Usage());
                load(entry, usageTtl, () -> {
                    ResourceAvailability resource = source.availability(name, domain);
                    if (resource == null || resource.getUsed() == null || resource.getAvailable() == null) {
                        throw new IllegalStateException("Incomplete OCI quota");
                    }
                    entry.used = resource.getUsed();
                    entry.available = resource.getAvailable();
                });
                complete &= entry.fetchedAt > 0;
                historical |= entry.failures > 0 || entry.dirty || entry.expired(clock.getAsLong(), usageTtl);
                time = Math.min(time, entry.fetchedAt);
                used += entry.used;
                available += entry.available;
            }
            Map<String, Object> item = new LinkedHashMap<>();
            item.put("name", name.endsWith("-bytes") ? name.substring(0, name.length() - 6) + "-gb" : name);
            item.put("limitName", name);
            item.put("found", complete);
            item.put("stale", historical);
            if (complete) {
                long unit = name.endsWith("-bytes") ? 1073741824L : 1;
                item.put("used", used / unit);
                item.put("available", available / unit);
                item.put("total", (used + available) / unit);
                item.put("cachedAt", time);
                recordTime(time);
            } else {
                partial = true;
                item.put("error", "配额数据暂不可用");
            }
            return item;
        }

        void recordTime(long time) {
            if (time > 0 && (oldest == 0 || time < oldest)) oldest = time;
        }
    }
}

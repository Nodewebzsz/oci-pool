package com.nodewebzsz.ociserver.service.cache;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ociserver.config.TenantProxyBinder;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Component;

import javax.annotation.PreDestroy;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.function.BiConsumer;
import java.util.function.BooleanSupplier;

/** Keeps accepted OCI writes out of the cache until a fresh status request confirms the outcome. */
@Slf4j
@Component
public class OciMutationMonitor {
    private static final long MAX_WAIT_SECONDS = TimeUnit.HOURS.toSeconds(24);
    private final ScheduledExecutorService executor;
    private final BiConsumer<Runnable, Long> schedule;
    private final Set<OciApiCacheManager.Suspension> active = ConcurrentHashMap.newKeySet();

    public OciMutationMonitor() {
        executor = Executors.newScheduledThreadPool(2, task -> {
            Thread worker = new Thread(task, "oci-mutation-status");
            worker.setDaemon(true);
            return worker;
        });
        schedule = (task, delay) -> executor.schedule(task, delay, TimeUnit.SECONDS);
    }

    public OciMutationMonitor(BiConsumer<Runnable, Long> schedule) {
        this.schedule = schedule;
        this.executor = null;
    }

    public void watch(Tenant tenant, String region, BooleanSupplier settled, OciCacheDomain... domains) {
        String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
        OciApiCacheManager.Suspension suspension = OciApiCacheManager.global().suspendWrites(tenancy, region, domains);
        active.add(suspension);
        scheduleCheck(tenant, settled, suspension, 2, MAX_WAIT_SECONDS, System.nanoTime());
    }

    private void scheduleCheck(Tenant tenant, BooleanSupplier settled, OciApiCacheManager.Suspension suspension,
                               long seconds, long remaining, long started) {
        try {
            schedule.accept(() -> {
                boolean done = false;
                try {
                    done = TenantProxyBinder.callWithTenant(tenant, settled::getAsBoolean);
                } catch (RuntimeException e) {
                    log.debug("OCI mutation status unavailable for tenant {}", tenant.getId(), e);
                }
                if (done) {
                    release(suspension);
                } else if (active.contains(suspension)) {
                    long budget = Math.min(remaining - seconds,
                            MAX_WAIT_SECONDS - TimeUnit.NANOSECONDS.toSeconds(System.nanoTime() - started));
                    if (budget <= 0) {
                        log.warn("OCI mutation still unconfirmed after 24h for tenant {}; expiring cache suspension", tenant.getId());
                        release(suspension);
                        return;
                    }
                    long delay = MAX_WAIT_SECONDS - budget >= 3600 ? 900 : Math.min(60, seconds * 2);
                    scheduleCheck(tenant, settled, suspension, Math.min(budget, delay), budget, started);
                }
            }, seconds);
        } catch (java.util.concurrent.RejectedExecutionException stopped) {
            release(suspension);
        }
    }

    private void release(OciApiCacheManager.Suspension suspension) {
        if (active.remove(suspension)) suspension.close();
    }

    @PreDestroy
    public void close() {
        if (executor != null) executor.shutdownNow();
        active.forEach(this::release);
    }
}

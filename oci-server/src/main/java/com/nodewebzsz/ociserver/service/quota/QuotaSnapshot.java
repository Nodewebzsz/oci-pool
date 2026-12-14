package com.nodewebzsz.ociserver.service.quota;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;

/** A service document keeps OCI's original limit names, units and ordering across page sizes. */
final class QuotaSnapshot {
    public Freshness catalog = new Freshness();
    public Freshness domainList = new Freshness();
    public Map<String, Definition> definitions = new LinkedHashMap<>();
    public List<String> domains = new ArrayList<>();
    public Map<String, Map<String, Usage>> usage = new LinkedHashMap<>();

    static class Definition {
        public boolean perDomain;
        public boolean positive;
    }

    static class Freshness {
        private static final int[] RETRY_MINUTES = {5, 30, 360, 1440};
        public long fetchedAt;
        public long lastForcedAt;
        public int failures;
        public long retryAt;
        public String lastError;
        public boolean dirty;

        boolean expired(long now, long ttl) {
            return fetchedAt > 0 && now - fetchedAt >= ttl;
        }

        boolean needsLoad(long now, long ttl, boolean force, boolean refreshExpired) {
            if (force && (lastForcedAt == 0 || now - lastForcedAt >= 10_000)) return true;
            if (now < retryAt) return false;
            return dirty || fetchedAt == 0 || (refreshExpired && (failures > 0 || expired(now, ttl)));
        }

        void success(long now, boolean force) {
            fetchedAt = now;
            if (force) lastForcedAt = now;
            failures = 0;
            retryAt = 0;
            dirty = false;
            lastError = null;
        }

        void failed(long now, boolean force, RuntimeException error) {
            if (force) lastForcedAt = now;
            int delay = RETRY_MINUTES[Math.min(failures, RETRY_MINUTES.length - 1)];
            retryAt = now + TimeUnit.MINUTES.toMillis(delay);
            failures++;
            lastError = error.getClass().getSimpleName();
        }
    }

    static final class Usage extends Freshness {
        public long used;
        public long available;
    }
}

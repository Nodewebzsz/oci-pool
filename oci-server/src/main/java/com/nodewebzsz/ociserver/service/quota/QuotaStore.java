package com.nodewebzsz.ociserver.service.quota;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.nodewebzsz.dao.cache.OciCredentialScope;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;

import javax.sql.DataSource;
import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;

@Component
public class QuotaStore {
    public static class Settings {
        public String mode = "economical";
        public int catalogDays = 7;
        public int usageMinutes = 1440;

        long usageTtl() {
            return TimeUnit.MINUTES.toMillis(usageMinutes);
        }
    }

    static final class Scope {
        final String tenancy;
        final String region;
        final String service;
        final String key;
        boolean invalidated;
        boolean suspended;

        Scope(Tenant tenant, String service) {
            this.tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
            this.region = OciCacheKey.normalizeRegion(tenant.getRegionEn(), tenant.getRegion());
            this.service = service;
            key = tenancy + "|" + region + "|" + OciCredentialScope.digest(tenant) + "|" + service;
        }
    }

    private final ObjectMapper json = new ObjectMapper();
    private final JdbcTemplate db;
    private final TransactionTemplate transaction;
    private final Set<Scope> active = new HashSet<>();
    private final Set<Change> pending = new HashSet<>();

    public QuotaStore(DataSource source, PlatformTransactionManager transactionManager) {
        db = new JdbcTemplate(source);
        transaction = new TransactionTemplate(transactionManager);
        transaction.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        db.execute("CREATE TABLE IF NOT EXISTS oci_quota_snapshot (scope_key VARCHAR(600) PRIMARY KEY, " +
                "tenancy VARCHAR(255) NOT NULL, region_code VARCHAR(80) NOT NULL, service_name VARCHAR(128) NOT NULL, " +
                "payload LONGTEXT NOT NULL, synced_at BIGINT NOT NULL)");
        db.execute("CREATE TABLE IF NOT EXISTS oci_quota_settings (id INT PRIMARY KEY, mode_name VARCHAR(16), " +
                "catalog_days INT, usage_minutes INT, oci_calls BIGINT NOT NULL)");
        db.update("INSERT INTO oci_quota_settings SELECT 1, 'economical', 7, 1440, 0 " +
                "WHERE NOT EXISTS (SELECT 1 FROM oci_quota_settings WHERE id=1)");
    }

    Settings settings() {
        return db.queryForObject("SELECT * FROM oci_quota_settings WHERE id=1", (rs, i) -> {
            Settings settings = new Settings();
            settings.mode = rs.getString("mode_name");
            settings.catalogDays = rs.getInt("catalog_days");
            settings.usageMinutes = rs.getInt("usage_minutes");
            return settings;
        });
    }

    public void configure(Settings settings) {
        if (!Arrays.asList("economical", "smart", "realtime").contains(settings.mode)
                || settings.catalogDays < 1 || settings.catalogDays > 365
                || settings.usageMinutes < 1 || settings.usageMinutes > 525600) {
            throw new IllegalArgumentException("请检查缓存模式和有效期");
        }
        db.update("UPDATE oci_quota_settings SET mode_name=?, catalog_days=?, usage_minutes=? WHERE id=1",
                settings.mode, settings.catalogDays, settings.usageMinutes);
    }

    public Map<String, Object> stats() {
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("settings", settings());
        result.put("ociCalls", db.queryForObject("SELECT oci_calls FROM oci_quota_settings WHERE id=1", Long.class));
        db.query("SELECT COUNT(*), COALESCE(SUM(OCTET_LENGTH(payload)),0), MAX(synced_at) FROM oci_quota_snapshot", rs -> {
            result.put("snapshots", rs.getLong(1));
            result.put("bytes", rs.getLong(2));
            result.put("lastSync", rs.getLong(3));
        });
        return result;
    }

    // The monitor covers local database operations only. OCI calls run outside it.
    synchronized QuotaSnapshot begin(Scope scope) {
        QuotaSnapshot snapshot = db.query("SELECT payload FROM oci_quota_snapshot WHERE scope_key=?",
                rs -> rs.next() ? decode(rs.getString(1)) : new QuotaSnapshot(), scope.key);
        scope.suspended = pending.stream().anyMatch(change -> change.matches(scope));
        active.add(scope);
        return snapshot;
    }

    synchronized void finish(Scope scope, QuotaSnapshot snapshot, int calls, long syncedAt, boolean changed) {
        active.remove(scope);
        if (!changed) return;
        transaction.executeWithoutResult(status -> {
            db.update("UPDATE oci_quota_settings SET oci_calls=oci_calls+? WHERE id=1", calls);
            if (scope.invalidated || scope.suspended) return;
            String payload = encode(snapshot);
            int updated = db.update("UPDATE oci_quota_snapshot SET payload=?, synced_at=CASE WHEN ? > synced_at " +
                    "THEN ? ELSE synced_at END WHERE scope_key=?", payload, syncedAt, syncedAt, scope.key);
            if (updated == 0) {
                db.update("INSERT INTO oci_quota_snapshot VALUES (?,?,?,?,?,?)", scope.key, scope.tenancy,
                        scope.region, scope.service, payload, syncedAt);
            }
        });
    }

    public synchronized void clear(String tenancy) {
        active.stream().filter(scope -> tenancy == null || scope.tenancy.equals(tenancy))
                .forEach(scope -> scope.invalidated = true);
        transaction.executeWithoutResult(status -> {
            if (tenancy == null) db.update("DELETE FROM oci_quota_snapshot");
            else db.update("DELETE FROM oci_quota_snapshot WHERE tenancy=?", tenancy);
        });
    }

    private static final class Change {
        final String tenancy;
        final String region;
        final Set<String> services;

        Change(String tenancy, String region, String[] services) {
            this.tenancy = tenancy;
            this.region = OciCacheKey.normalizeRegion(region, region);
            this.services = new HashSet<>(Arrays.asList(services));
        }

        boolean matches(Scope scope) {
            return scope.tenancy.equals(tenancy) && (region.isEmpty() || region.equals(scope.region))
                    && services.contains(scope.service);
        }
    }

    public synchronized Runnable suspend(String tenancy, String region, String shape, String... services) {
        Change change = new Change(tenancy, region, services);
        markDirty(tenancy, region, shape, services);
        pending.add(change);
        return () -> {
            synchronized (QuotaStore.this) {
                pending.remove(change);
                active.stream().filter(change::matches).forEach(scope -> scope.invalidated = true);
            }
        };
    }

    public synchronized void markDirty(String tenancy, String region, String shape, String... services) {
        Change change = new Change(tenancy, region, services);
        active.stream().filter(change::matches).forEach(scope -> scope.invalidated = true);
        transaction.executeWithoutResult(status -> db.query(
                "SELECT scope_key, region_code, service_name, payload FROM oci_quota_snapshot WHERE tenancy=?", rs -> {
                    String service = rs.getString(3);
                    if (!change.services.contains(service) || (!change.region.isEmpty() && !change.region.equals(rs.getString(2)))) return;
                    QuotaSnapshot snapshot = decode(rs.getString(4));
                    snapshot.usage.forEach((name, byDomain) -> {
                        if (!"compute".equals(service) || affectsShape(shape, name)) {
                            byDomain.values().forEach(value -> {
                                value.dirty = true;
                                value.retryAt = 0;
                            });
                        }
                    });
                    db.update("UPDATE oci_quota_snapshot SET payload=? WHERE scope_key=?", encode(snapshot), rs.getString(1));
                }, tenancy));
    }

    private static boolean affectsShape(String shape, String name) {
        if (shape == null) return true;
        String family = shape.toLowerCase(Locale.ROOT).replace('.', '-');
        if (!family.startsWith("vm-") && !family.startsWith("bm-")) return true;
        // Shared compute limits apply to every shape. Exclude only known unrelated families.
        for (String token : Arrays.asList("-a1-", "-a2-", "-e2-", "-e3-", "-e4-", "-e5-", "-e6-")) {
            if (name.contains(token) || name.startsWith(token.substring(1))) return family.contains(token);
        }
        return true;
    }

    private String encode(QuotaSnapshot snapshot) {
        try {
            return json.writeValueAsString(snapshot);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("配额快照写入失败", e);
        }
    }

    private QuotaSnapshot decode(String payload) {
        try {
            return json.readValue(payload, QuotaSnapshot.class);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("配额快照读取失败", e);
        }
    }
}

package com.nodewebzsz.ocicommon.cache;

import com.nodewebzsz.ocicommon.enums.RegionEnum;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.Objects;

/**
 * OCI API 不可变复合缓存键
 * <p>
 * 统一规范 tenancy（主账号 OCID）与 regionCode（标准区域代码），确保同一主账号下的主行与子区域行共享正确维度的缓存。
 */
public final class OciCacheKey {

    private final OciCacheDomain domain;
    private final String tenancy;
    private final String regionCode;
    private final String subKey;
    private final List<String> authorizationScope;

    private OciCacheKey(OciCacheDomain domain, String tenancy, String regionCode, String subKey) {
        this(domain, tenancy, regionCode, subKey, Collections.emptyList());
    }

    private OciCacheKey(OciCacheDomain domain, String tenancy, String regionCode, String subKey,
                        List<String> authorizationScope) {
        this.authorizationScope = authorizationScope;
        this.domain = Objects.requireNonNull(domain, "domain must not be null");
        this.tenancy = safeTrim(tenancy);
        this.regionCode = normalizeRegionCode(regionCode);
        this.subKey = safeTrim(subKey);
    }

    public static OciCacheKey ofGlobal(OciCacheDomain domain, String subKey) {
        return new OciCacheKey(domain, "", "", subKey);
    }

    public static OciCacheKey ofTenancy(OciCacheDomain domain, String tenancy, String subKey) {
        return new OciCacheKey(domain, tenancy, "", subKey);
    }

    public static OciCacheKey ofRegion(OciCacheDomain domain, String tenancy, String regionCode, String subKey) {
        return new OciCacheKey(domain, tenancy, regionCode, subKey);
    }

    /** Bind the snapshot to its effective authorization while preserving its invalidation keys. */
    public OciCacheKey withAuthorizationScope(String... scope) {
        return new OciCacheKey(domain, tenancy, regionCode, subKey, Arrays.asList(scope.clone()));
    }

    /**
     * 归一化主账号租户 OCID；缺失时回退为数据库主键标识，避免键冲突
     */
    public static String normalizeTenancy(String tenancy, Long tenantId) {
        String trimmed = safeTrim(tenancy);
        if (!trimmed.isEmpty()) {
            return trimmed;
        }
        return tenantId == null ? "unknown" : ("tid:" + tenantId);
    }

    public static String realmOf(String tenancy) {
        String[] parts = safeTrim(tenancy).split("\\.", 4);
        return parts.length == 4 && parts[0].equals("ocid1") && parts[1].equals("tenancy") && !parts[2].isEmpty()
                ? parts[2].toLowerCase(Locale.ROOT) : "oc1";
    }

    /**
     * 优先使用英文区域代码，其次通过 RegionEnum 将中文区域名映射为标准区域代码（小写）
     */
    public static String normalizeRegion(String regionEn, String region) {
        String raw = safeTrim(regionEn);
        if (raw.isEmpty()) {
            raw = safeTrim(region);
        }
        return normalizeRegionCode(raw);
    }

    private static String normalizeRegionCode(String raw) {
        String trimmed = safeTrim(raw);
        if (trimmed.isEmpty()) {
            return "";
        }
        String resolved = RegionEnum.getRegionCode(trimmed);
        return safeTrim(resolved).toLowerCase(Locale.ROOT);
    }

    private static String safeTrim(String value) {
        return value == null ? "" : value.trim();
    }

    public OciCacheDomain getDomain() {
        return domain;
    }

    public String getTenancy() {
        return tenancy;
    }

    public String getRegionCode() {
        return regionCode;
    }

    public String getSubKey() {
        return subKey;
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) {
            return true;
        }
        if (!(o instanceof OciCacheKey)) {
            return false;
        }
        OciCacheKey that = (OciCacheKey) o;
        return domain == that.domain
                && Objects.equals(tenancy, that.tenancy)
                && Objects.equals(regionCode, that.regionCode)
                && Objects.equals(subKey, that.subKey)
                && authorizationScope.equals(that.authorizationScope);
    }

    @Override
    public int hashCode() {
        return Objects.hash(domain, tenancy, regionCode, subKey, authorizationScope);
    }

    @Override
    public String toString() {
        return domain.name() + "|" + tenancy + "|" + regionCode + "|" + subKey;
    }
}

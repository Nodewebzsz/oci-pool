package com.nodewebzsz.dao.cache;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;

import java.util.Objects;

/** Local credential metadata used to isolate cached OCI results. */
public final class OciCredentialScope {
    private OciCredentialScope() {
    }

    public static OciCacheKey key(OciCacheKey key, Tenant tenant) {
        return key(key, tenant, null);
    }

    public static OciCacheKey key(OciCacheKey key, Tenant tenant, String resourceScope) {
        Objects.requireNonNull(tenant, "Tenant is required for a private OCI cache");
        String user = tenant.getTenantId();
        String fingerprint = tenant.getFingerprint();
        String fallbackId = user == null || user.isEmpty() || fingerprint == null || fingerprint.isEmpty()
                ? String.valueOf(tenant.getId()) : null;
        return key.withAuthorizationScope(user, fingerprint, tenant.getPermissionMode(), tenant.getPermissionsJson(),
                tenant.getAccountScopeJson(), tenant.getManagedDomainId(), tenant.getManagedDomainGrantsJson(),
                tenant.getManagedPolicyId(), fallbackId, resourceScope);
    }
}

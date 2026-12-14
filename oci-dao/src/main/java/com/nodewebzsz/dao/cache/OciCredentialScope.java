package com.nodewebzsz.dao.cache;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;

import java.util.Objects;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Base64;

/** Local credential metadata used to isolate cached OCI results. */
public final class OciCredentialScope {
    private OciCredentialScope() {
    }

    public static OciCacheKey key(OciCacheKey key, Tenant tenant) {
        return key(key, tenant, null);
    }

    public static OciCacheKey key(OciCacheKey key, Tenant tenant, String resourceScope) {
        return key.withAuthorizationScope(scope(tenant, resourceScope));
    }

    public static String digest(Tenant tenant) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            for (String part : scope(tenant, null)) {
                if (part != null) {
                    digest.update(Base64.getEncoder().encode(part.getBytes(StandardCharsets.UTF_8)));
                }
                digest.update((byte) (part == null ? 0 : 1));
            }
            return Base64.getUrlEncoder().withoutPadding().encodeToString(digest.digest());
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    private static String[] scope(Tenant tenant, String resourceScope) {
        Objects.requireNonNull(tenant, "Tenant is required for a private OCI cache");
        String user = tenant.getTenantId();
        String fingerprint = tenant.getFingerprint();
        String fallbackId = user == null || user.isEmpty() || fingerprint == null || fingerprint.isEmpty()
                ? String.valueOf(tenant.getId()) : null;
        return new String[]{user, fingerprint, tenant.getPermissionMode(), tenant.getPermissionsJson(),
                tenant.getAccountScopeJson(), tenant.getManagedDomainId(), tenant.getManagedDomainGrantsJson(),
                tenant.getManagedPolicyId(), fallbackId, resourceScope};
    }
}

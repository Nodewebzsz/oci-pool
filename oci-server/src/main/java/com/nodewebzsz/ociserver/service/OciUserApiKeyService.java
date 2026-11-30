package com.nodewebzsz.ociserver.service;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ociserver.config.ProxyContext;
import com.nodewebzsz.ociserver.config.TenantProxyBinder;
import com.nodewebzsz.ociserver.pojo.response.OciUserApiKeyResp;
import com.nodewebzsz.ociserver.service.permissions.ManagedAccountAccessService;
import com.nodewebzsz.ociserver.service.permissions.OciPermissionDeniedException;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.nodewebzsz.ociserver.utils.oracle.OciUtils;
import com.oracle.bmc.auth.SimpleAuthenticationDetailsProvider;
import com.oracle.bmc.identity.Identity;
import com.oracle.bmc.identity.IdentityClient;
import com.oracle.bmc.identity.model.ApiKey;
import com.oracle.bmc.identity.requests.DeleteApiKeyRequest;
import com.oracle.bmc.identity.requests.ListApiKeysRequest;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Service;

import javax.annotation.Resource;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.regex.Pattern;

/**
 * OCI IAM 用户 API 密钥查看与一键吊销服务
 */
@Slf4j
@Service
public class OciUserApiKeyService {

    private static final Pattern USER_OCID_PATTERN = Pattern.compile("^ocid1\\.user\\.[A-Za-z0-9._-]+$");
    private static final Pattern FINGERPRINT_PATTERN = Pattern.compile("^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){15,31}$");
    private static final DateTimeFormatter TIME_FORMATTER = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");

    @Resource
    private TenantRepository tenantRepository;

    @FunctionalInterface
    interface IdentityClientFactory {
        Identity open(Tenant homeTenant);
    }

    private final IdentityClientFactory clientFactory;

    public OciUserApiKeyService() {
        this.clientFactory = homeTenant -> {
            SimpleAuthenticationDetailsProvider provider = OciUtils.getProvider(homeTenant);
            return IdentityClient.builder()
                    .clientConfigurator(ProxyContext.get())
                    .build(provider);
        };
    }

    OciUserApiKeyService(TenantRepository tenantRepository, IdentityClientFactory clientFactory) {
        this.tenantRepository = tenantRepository;
        this.clientFactory = clientFactory;
    }

    /**
     * 查询指定 OCI 用户的全部 API 密钥，并标记当前面板正在使用的密钥
     */
    public List<OciUserApiKeyResp> listApiKeys(Long tenantId, String userId) {
        String normalizedUserId = validateUserId(userId);
        Tenant tenant = resolveTenant(tenantId);
        Tenant homeTenant = resolveHomeTenant(tenant);
        List<Tenant> relatedTenants = findRelatedTenants(homeTenant);
        boolean managed = OciPermissions.isManaged(homeTenant);

        try {
            TenantProxyBinder.applyForTenantId(homeTenant.getId());
            try (Identity identity = clientFactory.open(homeTenant)) {
                List<ApiKey> rawKeys = identity.listApiKeys(ListApiKeysRequest.builder()
                        .userId(normalizedUserId)
                        .build()).getItems();
                return mapAndSortKeys(homeTenant, relatedTenants, managed, normalizedUserId, rawKeys);
            }
        } catch (OciPermissionDeniedException | IllegalArgumentException e) {
            throw e;
        } catch (Exception e) {
            log.warn("查询 OCI 用户 API 密钥失败, tenantId={}, userId={}, err={}", tenantId, normalizedUserId, e.getMessage());
            throw new IllegalStateException("查询 API 密钥失败: " + e.getMessage(), e);
        } finally {
            TenantProxyBinder.clear();
        }
    }

    /**
     * 一键吊销指定 OCI 用户的 API 密钥（强制防误删当前面板正在使用的密钥）
     */
    public void deleteApiKey(Long tenantId, String userId, String fingerprint) {
        String normalizedUserId = validateUserId(userId);
        String normalizedFingerprint = validateFingerprint(fingerprint);
        Tenant tenant = resolveTenant(tenantId);
        Tenant homeTenant = resolveHomeTenant(tenant);

        // 受限 API 账号沿用统一权限模型，防止越权吊销非授权用户密钥或自身专用 API 凭据
        if (OciPermissions.isManaged(homeTenant)) {
            ManagedAccountAccessService.requireUserAction(homeTenant, "USER_DELETE", normalizedUserId);
        }

        List<Tenant> relatedTenants = findRelatedTenants(homeTenant);
        if (isCurrentPanelKey(homeTenant, relatedTenants, normalizedUserId, normalizedFingerprint)) {
            throw new IllegalArgumentException("该密钥为当前面板正在使用的 API 凭据，禁止吊销以防失去管理权限");
        }

        try {
            TenantProxyBinder.applyForTenantId(homeTenant.getId());
            try (Identity identity = clientFactory.open(homeTenant)) {
                identity.deleteApiKey(DeleteApiKeyRequest.builder()
                        .userId(normalizedUserId)
                        .fingerprint(normalizedFingerprint)
                        .build());
                log.info("已吊销 OCI 用户 API 密钥, tenantId={}, userId={}, fingerprint={}",
                        homeTenant.getId(), normalizedUserId, normalizedFingerprint);
            }
        } catch (OciPermissionDeniedException | IllegalArgumentException e) {
            throw e;
        } catch (Exception e) {
            log.warn("吊销 OCI 用户 API 密钥失败, tenantId={}, userId={}, fingerprint={}, err={}",
                    tenantId, normalizedUserId, normalizedFingerprint, e.getMessage());
            throw new IllegalStateException("吊销 API 密钥失败: " + e.getMessage(), e);
        } finally {
            TenantProxyBinder.clear();
        }
    }

    static List<OciUserApiKeyResp> mapAndSortKeys(Tenant homeTenant, List<Tenant> relatedTenants,
                                                  boolean managed, String userId, List<ApiKey> rawKeys) {
        List<OciUserApiKeyResp> result = new ArrayList<>();
        if (rawKeys == null) {
            return result;
        }
        for (ApiKey key : rawKeys) {
            if (key == null) {
                continue;
            }
            String fp = StringUtils.trimToEmpty(key.getFingerprint());
            String state = key.getLifecycleState() != null ? key.getLifecycleState().getValue() : "UNKNOWN";
            boolean currentPanelKey = isCurrentPanelKey(homeTenant, relatedTenants, userId, fp);
            boolean deletable = true;
            String protectedReason = null;

            if (currentPanelKey) {
                deletable = false;
                protectedReason = "当前面板正在使用此 API 密钥，已自动保护防止误删";
            } else if ("DELETED".equalsIgnoreCase(state) || "DELETING".equalsIgnoreCase(state)) {
                deletable = false;
                protectedReason = "该密钥已处于删除状态";
            } else if (managed && Objects.equals(homeTenant.getTenantId(), userId)) {
                deletable = false;
                protectedReason = "受限模式下禁止修改专用 API 用户密钥";
            }

            result.add(OciUserApiKeyResp.builder()
                    .keyId(key.getKeyId())
                    .fingerprint(fp)
                    .userId(StringUtils.defaultIfBlank(key.getUserId(), userId))
                    .lifecycleState(state)
                    .timeCreated(formatDate(key.getTimeCreated()))
                    .currentPanelKey(currentPanelKey)
                    .deletable(deletable)
                    .protectedReason(protectedReason)
                    .build());
        }

        // 当前面板正在使用的密钥置顶，其余按创建时间倒序展示
        result.sort(Comparator
                .comparing(OciUserApiKeyResp::isCurrentPanelKey).reversed()
                .thenComparing(r -> StringUtils.defaultString(r.getTimeCreated()), Comparator.reverseOrder()));
        return result;
    }

    static boolean isCurrentPanelKey(Tenant primaryTenant, List<Tenant> relatedTenants,
                                     String userId, String fingerprint) {
        String targetUser = StringUtils.trimToEmpty(userId);
        String targetFp = normalizeFingerprint(fingerprint);
        if (targetUser.isEmpty() || targetFp.isEmpty()) {
            return false;
        }
        if (matchesTenantCredential(primaryTenant, targetUser, targetFp)) {
            return true;
        }
        if (relatedTenants != null) {
            for (Tenant candidate : relatedTenants) {
                if (matchesTenantCredential(candidate, targetUser, targetFp)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static boolean matchesTenantCredential(Tenant tenant, String targetUser, String targetFp) {
        if (tenant == null) {
            return false;
        }
        String savedUser = StringUtils.trimToEmpty(tenant.getTenantId());
        String savedFp = normalizeFingerprint(tenant.getFingerprint());
        return !savedUser.isEmpty()
                && !savedFp.isEmpty()
                && savedUser.equals(targetUser)
                && savedFp.equals(targetFp);
    }

    private Tenant resolveTenant(Long tenantId) {
        if (tenantId == null) {
            throw new IllegalArgumentException("租户 ID 不能为空");
        }
        return tenantRepository.findById(tenantId)
                .orElseThrow(() -> new IllegalArgumentException("租户不存在"));
    }

    private Tenant resolveHomeTenant(Tenant tenant) {
        // OCI IAM API 必须在主区域执行：若当前记录为子区域，优先向上解析主区域父租户
        if (tenant.getParenId() != null && tenant.getParenId() > 0) {
            return tenantRepository.findById(tenant.getParenId()).orElse(tenant);
        }
        return tenant;
    }

    private List<Tenant> findRelatedTenants(Tenant homeTenant) {
        List<Tenant> list = new ArrayList<>();
        list.add(homeTenant);
        if (StringUtils.isNotBlank(homeTenant.getTenancy())) {
            try {
                List<Tenant> sameTenancy = tenantRepository.findByTenancy(homeTenant.getTenancy());
                if (sameTenancy != null) {
                    list.addAll(sameTenancy);
                }
            } catch (Exception ignored) {
                // 降级仅比对主租户记录
            }
        }
        return list;
    }

    static String validateUserId(String userId) {
        String trimmed = StringUtils.trimToEmpty(userId);
        if (!USER_OCID_PATTERN.matcher(trimmed).matches()) {
            throw new IllegalArgumentException("非法的 OCI 用户 ID 格式");
        }
        return trimmed;
    }

    static String validateFingerprint(String fingerprint) {
        String trimmed = StringUtils.trimToEmpty(fingerprint);
        if (!FINGERPRINT_PATTERN.matcher(trimmed).matches()) {
            throw new IllegalArgumentException("非法的 API 密钥指纹格式");
        }
        return trimmed.toLowerCase(Locale.ROOT);
    }

    private static String normalizeFingerprint(String fingerprint) {
        return StringUtils.trimToEmpty(fingerprint).toLowerCase(Locale.ROOT);
    }

    private static String formatDate(Date date) {
        if (date == null) {
            return "";
        }
        return date.toInstant().atZone(ZoneId.systemDefault()).toLocalDateTime().format(TIME_FORMATTER);
    }
}

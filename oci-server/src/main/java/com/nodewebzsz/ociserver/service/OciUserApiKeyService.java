package com.nodewebzsz.ociserver.service;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.enums.RegionEnum;
import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.config.ProxyContext;
import com.nodewebzsz.ociserver.config.TenantProxyBinder;
import com.nodewebzsz.ociserver.pojo.request.CreateOciUserApiKeyRequest;
import com.nodewebzsz.ociserver.pojo.response.CreateOciUserApiKeyResp;
import com.nodewebzsz.ociserver.pojo.response.OciUserApiKeyResp;
import com.nodewebzsz.ociserver.service.permissions.ManagedAccountAccessService;
import com.nodewebzsz.ociserver.service.permissions.OciPermissionDeniedException;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.nodewebzsz.ociserver.utils.oracle.OciUtils;
import com.oracle.bmc.auth.SimpleAuthenticationDetailsProvider;
import com.oracle.bmc.identity.Identity;
import com.oracle.bmc.identity.IdentityClient;
import com.oracle.bmc.identity.model.ApiKey;
import com.oracle.bmc.identity.model.CreateApiKeyDetails;
import com.oracle.bmc.identity.requests.DeleteApiKeyRequest;
import com.oracle.bmc.identity.requests.ListApiKeysRequest;
import com.oracle.bmc.identity.requests.UploadApiKeyRequest;
import com.oracle.bmc.model.BmcException;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Service;

import javax.annotation.Resource;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.SecureRandom;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Comparator;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.UUID;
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
    private static final int MAX_KEYS_PER_USER = 3;
    private static final int MAX_PUBLIC_KEY_PEM_LENGTH = 8192;
    private static final SecureRandom KEY_RANDOM = new SecureRandom();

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
     * 为指定 OCI 用户创建或上传 API 密钥（自动生成时私钥仅在本次响应返回，服务端不落盘、不写日志）
     */
    public ApiResponse createUserApiKey(CreateOciUserApiKeyRequest request) {
        if (request == null) {
            return ApiResponse.error("请求参数不能为空");
        }
        final Tenant homeTenant;
        final String normalizedUserId;
        try {
            Long tid = Long.valueOf(StringUtils.trimToEmpty(request.getTenantId()));
            homeTenant = resolveHomeTenant(resolveTenant(tid));
            normalizedUserId = validateUserId(request.getUserId());
        } catch (IllegalArgumentException e) {
            return ApiResponse.error(e.getMessage());
        }
        OciPermissions.require(homeTenant, "USER_READ");
        if (OciPermissions.isManaged(homeTenant)) {
            throw new OciPermissionDeniedException("受管最小权限租户不支持通过面板创建 OCI API 密钥");
        }

        final boolean generated;
        final String publicKeyPem;
        final String privateKeyPem;
        String suppliedPublicKey = request.getPublicKeyPem();
        if (StringUtils.isBlank(suppliedPublicKey)) {
            try {
                KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
                generator.initialize(2048, KEY_RANDOM);
                KeyPair keyPair = generator.generateKeyPair();
                publicKeyPem = encodePem("PUBLIC KEY", keyPair.getPublic().getEncoded());
                privateKeyPem = encodePem("PRIVATE KEY", keyPair.getPrivate().getEncoded());
                generated = true;
            } catch (Exception e) {
                log.error("生成 RSA 密钥对失败", e);
                return ApiResponse.error("生成 RSA 密钥对失败，请稍后重试");
            }
        } else {
            try {
                publicKeyPem = validatePublicKeyPem(suppliedPublicKey);
                privateKeyPem = null;
                generated = false;
            } catch (IllegalArgumentException e) {
                return ApiResponse.error(e.getMessage());
            }
        }

        try {
            TenantProxyBinder.applyForTenantId(homeTenant.getId());
            try (Identity identity = clientFactory.open(homeTenant)) {
                List<ApiKey> existingKeys = identity.listApiKeys(
                        ListApiKeysRequest.builder().userId(normalizedUserId).build()
                ).getItems();
                if (existingKeys != null && existingKeys.size() >= MAX_KEYS_PER_USER) {
                    return ApiResponse.error("该 OCI 用户已有 3 把 API 密钥（已达 OCI 上限），请先删除不再使用的密钥后再创建");
                }

                ApiKey uploaded = identity.uploadApiKey(UploadApiKeyRequest.builder()
                        .userId(normalizedUserId)
                        .createApiKeyDetails(CreateApiKeyDetails.builder().key(publicKeyPem).build())
                        .opcRetryToken(UUID.randomUUID().toString())
                        .build()).getApiKey();

                String fingerprint = uploaded != null ? uploaded.getFingerprint() : null;
                String state = uploaded != null && uploaded.getLifecycleState() != null
                        ? uploaded.getLifecycleState().getValue() : "ACTIVE";
                String regionCode = resolveConfigRegion(homeTenant);
                String suggestedFileName = buildSuggestedPrivateKeyFileName(fingerprint);
                String ociConfigSnippet = buildOciConfigSnippet(
                        normalizedUserId, fingerprint, homeTenant.getTenancy(), regionCode, suggestedFileName);

                // 严禁在日志中输出 privateKeyPem
                log.info("已为 OCI 用户创建 API 密钥, tenantId={}, userId={}, fingerprint={}, generated={}",
                        homeTenant.getId(), normalizedUserId, fingerprint, generated);

                CreateOciUserApiKeyResp resp = CreateOciUserApiKeyResp.builder()
                        .keyId(uploaded != null ? uploaded.getKeyId() : null)
                        .fingerprint(fingerprint)
                        .lifecycleState(state)
                        .timeCreated(uploaded != null ? uploaded.getTimeCreated() : new Date())
                        .generated(generated)
                        .privateKeyPem(privateKeyPem)
                        .publicKeyPem(publicKeyPem)
                        .ociConfigSnippet(ociConfigSnippet)
                        .suggestedFileName(suggestedFileName)
                        .build();
                return ApiResponse.success(resp);
            }
        } catch (OciPermissionDeniedException e) {
            throw e;
        } catch (BmcException e) {
            log.warn("创建 OCI 用户 API 密钥失败, tenantId={}, status={}", homeTenant.getId(), e.getStatusCode());
            return ApiResponse.error(formatCreateError(e));
        } catch (Exception e) {
            log.warn("创建 OCI 用户 API 密钥异常, tenantId={}", homeTenant.getId(), e);
            return ApiResponse.error("创建 OCI API 密钥失败，请稍后重试");
        } finally {
            TenantProxyBinder.clear();
        }
    }

    static String validatePublicKeyPem(String rawPem) {
        String trimmed = rawPem.trim().replace("\r\n", "\n").replace("\r", "\n");
        if (trimmed.length() > MAX_PUBLIC_KEY_PEM_LENGTH) {
            throw new IllegalArgumentException("公钥内容过长，请检查是否为有效的 PEM 公钥");
        }
        if (trimmed.contains("PRIVATE KEY")) {
            throw new IllegalArgumentException("请勿上传私钥，此处仅接受 PEM 格式公钥（BEGIN PUBLIC KEY）");
        }
        boolean validPublic = (trimmed.startsWith("-----BEGIN PUBLIC KEY-----")
                && trimmed.endsWith("-----END PUBLIC KEY-----"))
                || (trimmed.startsWith("-----BEGIN RSA PUBLIC KEY-----")
                && trimmed.endsWith("-----END RSA PUBLIC KEY-----"));
        if (!validPublic) {
            throw new IllegalArgumentException("公钥格式无效，必须以 -----BEGIN PUBLIC KEY----- 开头并以对应 END 行结尾");
        }
        return trimmed + "\n";
    }

    private static String encodePem(String label, byte[] derBytes) {
        String base64 = Base64.getEncoder().encodeToString(derBytes);
        StringBuilder sb = new StringBuilder();
        sb.append("-----BEGIN ").append(label).append("-----\n");
        for (int i = 0; i < base64.length(); i += 64) {
            sb.append(base64, i, Math.min(i + 64, base64.length())).append('\n');
        }
        sb.append("-----END ").append(label).append("-----\n");
        return sb.toString();
    }

    private static String resolveConfigRegion(Tenant tenant) {
        if (tenant != null && StringUtils.isNotBlank(tenant.getRegion())) {
            String code = RegionEnum.getRegionCode(tenant.getRegion());
            if (StringUtils.isNotBlank(code)) {
                return code.trim();
            }
            return tenant.getRegion().trim();
        }
        return "<your-region>";
    }

    private static String buildSuggestedPrivateKeyFileName(String fingerprint) {
        if (StringUtils.isBlank(fingerprint)) {
            return "oci_api_key.pem";
        }
        String compact = fingerprint.replace(":", "").trim().toLowerCase(Locale.ROOT);
        String suffix = compact.length() >= 8 ? compact.substring(0, 8) : compact;
        return "oci_api_key_" + suffix + ".pem";
    }

    private static String buildOciConfigSnippet(String userId, String fingerprint, String tenancy,
                                                String regionCode, String keyFileName) {
        return "[DEFAULT]\n"
                + "user=" + StringUtils.defaultString(userId) + "\n"
                + "fingerprint=" + StringUtils.defaultString(fingerprint) + "\n"
                + "tenancy=" + StringUtils.defaultString(tenancy) + "\n"
                + "region=" + regionCode + "\n"
                + "key_file=~/.oci/" + keyFileName + "\n";
    }

    private static String formatCreateError(BmcException e) {
        int status = e.getStatusCode();
        if (status == 401 || status == 403) {
            return "无权创建该用户的 API 密钥：当前租户凭证可能缺少 IAM 密钥写入权限（HTTP " + status + "）";
        }
        if (status == 409) {
            return "该公钥指纹已存在，或该用户 API 密钥数量已达上限（3 把）（HTTP 409）";
        }
        if (status == 400) {
            return "公钥格式不被 OCI 接受，请检查是否为有效的 RSA 公钥（HTTP 400）";
        }
        return "创建 OCI API 密钥失败（HTTP " + status + "）";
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

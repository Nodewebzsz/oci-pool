package com.nodewebzsz.ociserver.service.cache;

import com.nodewebzsz.ociserver.service.quota.QuotaStore;
import com.nodewebzsz.ociserver.config.SpringAppContext;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionSynchronization;
import com.nodewebzsz.dao.entity.InstanceDetails;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.OracleInstanceDetailRepository;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ociserver.config.event.OracleInstanceSuccessEvent;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;
import java.util.Arrays;
import java.util.List;

/**
 * OCI API 写穿透缓存主动失效器
 * <p>
 * 负责在面板执行写操作或后台抢机开机成功事件触发时，按主账号 tenancy OCID 与区域精准清理受影响的缓存域，
 * 保证用户下次打开配额、区域、存储、网络、VNIC、IAM 页面时立即看到最新云端状态。
 */
@Slf4j
@Component
public class OciCacheInvalidator {

    @Autowired(required = false)
    private TenantRepository tenantRepository;

    @Autowired
    private QuotaStore quotaStore;

    @Autowired(required = false)
    private OracleInstanceDetailRepository instanceDetailRepository;

    private OciApiCacheManager cacheManager() {
        return OciApiCacheManager.global();
    }

    /**
     * 监听抢机/开机成功事件，自动驱逐对应主账号的配额、块存储与网络缓存
     */
    @EventListener
    public void onInstanceBootSuccess(OracleInstanceSuccessEvent event) {
        if (event == null) {
            return;
        }
        String tenancy = null;
        if (event.getProvider() != null && event.getProvider().getTenantId() != null) {
            tenancy = event.getProvider().getTenantId();
        } else if (event.getUser() != null) {
            tenancy = event.getUser().getTenancy();
        }
        if (tenancy == null || tenancy.trim().isEmpty()) {
            return;
        }
        String regionCode = event.getUser() != null
                ? OciCacheKey.normalizeRegion(event.getUser().getRegion(), event.getUser().getRegion())
                : "";
        if (quotaStore != null) {
            String shape = event.getDetail() == null ? null : event.getDetail().getShape();
            quotaStore.markDirty(tenancy, regionCode, shape, "compute", "block-storage", "vcn");
        }
        if (!regionCode.isEmpty()) {
            cacheManager().evictByTenancyAndRegion(
                    tenancy,
                    regionCode,
                    OciCacheDomain.QUOTA_SUMMARY,
                    OciCacheDomain.QUOTA_PAGE,
                    OciCacheDomain.BLOCK_STORAGE,
                    OciCacheDomain.NETWORK
            );
        } else {
            cacheManager().evictByTenancy(
                    tenancy,
                    OciCacheDomain.QUOTA_SUMMARY,
                    OciCacheDomain.QUOTA_PAGE,
                    OciCacheDomain.BLOCK_STORAGE,
                    OciCacheDomain.NETWORK
            );
        }
        log.debug("[OCI-Cache] 开机成功事件触发精准失效 tenancy={}, region={}", tenancy, regionCode);
    }

    /**
     * 按租户数据库 ID（字符串）精准驱逐指定缓存域
     */
    public void evictTenantDomains(String tenantId, OciCacheDomain... domains) {
        if (tenantId == null || tenantId.trim().isEmpty() || domains == null || domains.length == 0) {
            return;
        }
        try {
            evictTenantDomains(Long.valueOf(tenantId.trim()), domains);
        } catch (NumberFormatException ignored) {
        }
    }

    /**
     * 按租户数据库 ID 精准驱逐指定缓存域
     */
    public void evictTenantDomains(Long tenantId, OciCacheDomain... domains) {
        if (tenantId == null || domains == null || domains.length == 0) {
            return;
        }
        Tenant tenant = findTenant(tenantId);
        if (tenant != null) {
            evictTenantDomains(tenant, domains);
        } else {
            cacheManager().evictByTenancy(OciCacheKey.normalizeTenancy(null, tenantId), domains);
        }
    }

    /**
     * 按租户实体精准驱逐指定缓存域（区域级域优先按 tenancy + regionCode 驱逐，租户全局域按 tenancy 驱逐）
     */
    public void evictTenantDomains(Tenant tenant, OciCacheDomain... domains) {
        if (tenant == null || domains == null || domains.length == 0) {
            return;
        }
        String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
        String regionCode = OciCacheKey.normalizeRegion(tenant.getRegionEn(), tenant.getRegion());
        String[] services = quotaServices(domains);
        if (quotaStore != null && services.length > 0) {
            quotaStore.markDirty(tenancy, regionCode, null, services);
        }
        for (OciCacheDomain domain : domains) {
            if (domain == null) {
                continue;
            }
            if (domain.isRegionScoped() && !regionCode.isEmpty()) {
                cacheManager().evictByTenancyAndRegion(tenancy, regionCode, domain);
            } else {
                cacheManager().evictByTenancy(tenancy, domain);
            }
        }
    }

    static String[] quotaServices(OciCacheDomain... domains) {
        List<OciCacheDomain> affected = Arrays.asList(domains);
        if (!affected.contains(OciCacheDomain.QUOTA_PAGE) && !affected.contains(OciCacheDomain.QUOTA_SUMMARY)) {
            return new String[0];
        }
        boolean storage = affected.contains(OciCacheDomain.BLOCK_STORAGE);
        boolean network = affected.contains(OciCacheDomain.NETWORK);
        if (storage && network) return new String[]{"compute", "block-storage", "vcn"};
        if (storage) return new String[]{"block-storage"};
        if (network) return new String[]{"vcn"};
        return new String[]{"compute"};
    }

    /**
     * 清空该租户所属主账号的全部业务缓存（用于凭证更新、删除 API、手动全量同步等）
     */
    public void evictTenantAll(Long tenantId) {
        if (tenantId == null) {
            return;
        }
        Tenant tenant = findTenant(tenantId);
        if (tenant != null) {
            evictTenantAll(tenant);
        } else {
            cacheManager().evictByTenancy(OciCacheKey.normalizeTenancy(null, tenantId));
        }
    }

    public void evictTenantAll(Tenant tenant) {
        if (tenant == null) {
            return;
        }
        String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
        cacheManager().evictByTenancy(tenancy);
        if (quotaStore != null) quotaStore.clear(tenancy);
    }

    public static void evictCredentialsAfterCommit(Tenant tenant) {
        String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
        afterCommit(() -> clearCredentials(tenancy));
    }

    public static void clearCredentials(String tenancy) {
        OciApiCacheManager.global().evictByTenancy(tenancy);
        if (SpringAppContext.isReady()) SpringAppContext.getBean(QuotaStore.class).clear(tenancy);
    }

    public static void evictTenantAfterCommit(Tenant tenant) {
        String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
        afterCommit(() -> OciApiCacheManager.global().evictByTenancy(tenancy));
    }

    public static void afterCommit(Runnable evict) {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    evict.run();
                }
            });
        } else {
            evict.run();
        }
    }

    /**
     * 实例创建、销毁、变配、引导卷扩容等写操作后的联动失效
     */
    public void evictForInstanceMutation(Long tenantId) {
        evictTenantDomains(
                tenantId,
                OciCacheDomain.QUOTA_SUMMARY,
                OciCacheDomain.QUOTA_PAGE,
                OciCacheDomain.BLOCK_STORAGE,
                OciCacheDomain.NETWORK
        );
    }

    /**
     * 按实例 OCID 查租户并执行实例变更联动失效（同时清理 VNIC 缓存）
     */
    public void evictByInstanceId(String instanceId) {
        if (instanceId == null || instanceId.trim().isEmpty()) {
            return;
        }
        cacheManager().evictBySubKey(OciCacheDomain.VNIC, instanceId.trim());
        if (instanceDetailRepository != null) {
            try {
                InstanceDetails detail = instanceDetailRepository.findByInstanceId(instanceId.trim());
                if (detail != null && detail.getTenantId() > 0L) {
                    evictForInstanceMutation(detail.getTenantId());
                }
            } catch (Exception e) {
                log.debug("按 instanceId={} 联动驱逐租户缓存跳过: {}", instanceId, e.getMessage());
            }
        }
    }

    /**
     * VNIC / IPv6 / 换公网 IP 变更后的联动失效
     */
    public void evictForInstanceVnic(String instanceId, Long tenantId) {
        if (instanceId != null && !instanceId.trim().isEmpty()) {
            cacheManager().evictBySubKey(OciCacheDomain.VNIC, instanceId.trim());
        }
        if (tenantId != null) {
            evictTenantDomains(
                    tenantId,
                    OciCacheDomain.NETWORK,
                    OciCacheDomain.QUOTA_SUMMARY,
                    OciCacheDomain.QUOTA_PAGE
            );
        } else if (instanceId != null && !instanceId.trim().isEmpty()) {
            evictByInstanceId(instanceId);
        }
    }

    private Tenant findTenant(Long tenantId) {
        if (tenantRepository == null || tenantId == null) {
            return null;
        }
        try {
            return tenantRepository.findById(tenantId).orElse(null);
        } catch (Exception e) {
            log.debug("查询租户 tenantId={} 用于缓存失效失败: {}", tenantId, e.getMessage());
            return null;
        }
    }
}

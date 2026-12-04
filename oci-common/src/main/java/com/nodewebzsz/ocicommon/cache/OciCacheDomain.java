package com.nodewebzsz.ocicommon.cache;

/**
 * OCI API 业务缓存域定义，每个域归属固定的缓存层级与过期策略
 */
public enum OciCacheDomain {

    /** OCI 全球可用区域字典（跨租户共享） */
    GLOBAL_REGIONS(OciCacheTier.L1_STATIC_24H, false),

    /** 租户在特定区域的可用性域（AD）列表 */
    AVAILABILITY_DOMAINS(OciCacheTier.L1_STATIC_24H, true),

    /** 租户对象存储 Namespace（终身固定） */
    OBJECT_NAMESPACE(OciCacheTier.L1_STATIC_24H, false),

    /** 官方 Linux 平台系统镜像（按 region + shape 共享） */
    SYSTEM_IMAGES(OciCacheTier.L1_IMAGES_12H, true),

    /** OCI GenAI 可用模型列表 */
    GENAI_MODELS(OciCacheTier.L1_IMAGES_12H, true),

    /** 租户已订阅区域列表 */
    REGION_SUBSCRIPTION(OciCacheTier.L2_METADATA_6H, false),

    /** 账号每日账单花费 */
    DAILY_COST(OciCacheTier.L2_COST_2H, false),

    /** Always Free 核心配额汇总 */
    QUOTA_SUMMARY(OciCacheTier.L2_QUOTA_30M, true),

    /** 按服务分页查询的配额明细 */
    QUOTA_PAGE(OciCacheTier.L2_QUOTA_30M, true),

    /** 块存储与快照总览 */
    BLOCK_STORAGE(OciCacheTier.L3_GOVERNANCE_3M, true),

    /** 对象存储桶列表 */
    OBJECT_STORAGE(OciCacheTier.L3_GOVERNANCE_3M, true),

    /** 容器镜像仓库（OCIR）总览与镜像列表 */
    CONTAINER_REGISTRY(OciCacheTier.L3_GOVERNANCE_3M, true),

    /** VCN 网络总览与详情 */
    NETWORK(OciCacheTier.L3_GOVERNANCE_3M, true),

    /** 安全规则列表 */
    SECURITY_RULES(OciCacheTier.L3_GOVERNANCE_3M, true),

    /** 实例 VNIC 详情 */
    VNIC(OciCacheTier.L3_GOVERNANCE_3M, false),

    /** IAM 用户、API 密钥、凭证、策略与 MFA 状态 */
    IAM(OciCacheTier.L3_GOVERNANCE_3M, false);

    private final OciCacheTier tier;
    private final boolean regionScoped;

    OciCacheDomain(OciCacheTier tier, boolean regionScoped) {
        this.tier = tier;
        this.regionScoped = regionScoped;
    }

    public OciCacheTier getTier() {
        return tier;
    }

    public boolean isRegionScoped() {
        return regionScoped;
    }
}

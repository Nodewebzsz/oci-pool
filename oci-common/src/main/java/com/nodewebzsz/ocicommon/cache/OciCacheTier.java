package com.nodewebzsz.ocicommon.cache;

import java.util.concurrent.TimeUnit;

/**
 * OCI API 分级缓存时长与容量配置层级
 */
public enum OciCacheTier {

    /** L1：准静态公共/物理字典（全球区域、AD 可用性域、对象存储 Namespace），保留 24 小时 */
    L1_STATIC_24H(TimeUnit.HOURS.toMillis(24), 1024),

    /** L1：官方系统镜像与 GenAI 可用模型列表，保留 12 小时 */
    L1_IMAGES_12H(TimeUnit.HOURS.toMillis(12), 512),

    /** L2：低频变更租户元数据（已订阅区域列表），保留 6 小时 */
    L2_METADATA_6H(TimeUnit.HOURS.toMillis(6), 1024),

    /** L2：每日账单花费（OCI Usage API 本身按小时/天出账），保留 2 小时 */
    L2_COST_2H(TimeUnit.HOURS.toMillis(2), 1024),

    /** L2：账号配额明细与 Always Free 汇总，保留 30 分钟，写操作主动失效 */
    L2_QUOTA_30M(TimeUnit.MINUTES.toMillis(30), 2048),

    /** L3：运维面板防抖短缓存（网络、块存储、对象存储、OCIR、VNIC、IAM、安全规则），保留 3 分钟 */
    L3_GOVERNANCE_3M(TimeUnit.MINUTES.toMillis(3), 2048);

    private final long ttlMs;
    private final long maxSize;

    OciCacheTier(long ttlMs, long maxSize) {
        this.ttlMs = ttlMs;
        this.maxSize = maxSize;
    }

    public long getTtlMs() {
        return ttlMs;
    }

    public long getMaxSize() {
        return maxSize;
    }
}

package com.nodewebzsz.ociserver.pojo.response;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

/**
 * OCI IAM 用户 API 密钥展示模型
 */
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class OciUserApiKeyResp {

    /** OCI keyId（通常为 tenancyId/userId/fingerprint） */
    private String keyId;

    /** API 密钥指纹（冒号分隔十六进制） */
    private String fingerprint;

    /** 所属 OCI 用户 OCID */
    private String userId;

    /** 生命周期状态（ACTIVE / INACTIVE / DELETING / DELETED） */
    private String lifecycleState;

    /** 创建时间（yyyy-MM-dd HH:mm:ss） */
    private String timeCreated;

    /** 是否为当前面板正在使用的 API 密钥 */
    private boolean currentPanelKey;

    /** 是否允许在面板中直接吊销 */
    private boolean deletable;

    /** 不可吊销时的原因说明 */
    private String protectedReason;
}

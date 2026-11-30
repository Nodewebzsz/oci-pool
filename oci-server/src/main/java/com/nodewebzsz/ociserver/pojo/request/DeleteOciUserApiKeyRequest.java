package com.nodewebzsz.ociserver.pojo.request;

import lombok.Data;

import javax.validation.constraints.NotBlank;

/**
 * 吊销 OCI IAM 用户 API 密钥请求
 */
@Data
public class DeleteOciUserApiKeyRequest {

    @NotBlank(message = "租户 ID 不能为空")
    private String tenantId;

    @NotBlank(message = "OCI 用户 ID 不能为空")
    private String userId;

    @NotBlank(message = "API 密钥指纹不能为空")
    private String fingerprint;
}

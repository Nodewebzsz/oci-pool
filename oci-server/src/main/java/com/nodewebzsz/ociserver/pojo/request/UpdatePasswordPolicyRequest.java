package com.nodewebzsz.ociserver.pojo.request;


import lombok.Data;

@Data
public class UpdatePasswordPolicyRequest {
    private String tenantId;
    private boolean enablePasswordExpiry;
    private Integer expiryDays; // 可选，默认120天
    private Boolean refresh;
}

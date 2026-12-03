package com.nodewebzsz.ociserver.pojo.response;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

/**
 * IP 纯净度数据源与 API Key 配置响应（仅返回脱敏掩码与来源，不回传明文密钥）
 */
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class IpReputationConfigRes {

    /** 优先主数据源：auto / ipapi_is / ipquery / proxycheck */
    private String preferredProvider;

    private boolean ipapiIsConfigured;
    private String ipapiIsMasked;
    /** 生效来源：db / env / none */
    private String ipapiIsSource;

    private boolean abuseIpDbConfigured;
    private String abuseIpDbMasked;
    private String abuseIpDbSource;

    private boolean ipqsConfigured;
    private String ipqsMasked;
    private String ipqsSource;

    private boolean proxyCheckConfigured;
    private String proxyCheckMasked;
    private String proxyCheckSource;
}

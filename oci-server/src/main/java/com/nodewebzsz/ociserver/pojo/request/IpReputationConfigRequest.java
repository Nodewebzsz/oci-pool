package com.nodewebzsz.ociserver.pojo.request;

import lombok.Data;

/**
 * IP 纯净度数据源与 API Key 配置更新请求
 */
@Data
public class IpReputationConfigRequest {

    /** 优先主数据源：auto / ipapi_is / ipquery / proxycheck */
    private String preferredProvider;

    /** ipapi.is API Key（留空表示保留原密钥，除非 clearIpapiIsKey=true） */
    private String ipapiIsKey;
    private boolean clearIpapiIsKey;

    /** AbuseIPDB API Key（留空表示保留原密钥，除非 clearAbuseIpDbKey=true） */
    private String abuseIpDbKey;
    private boolean clearAbuseIpDbKey;

    /** IPQualityScore API Key（留空表示保留原密钥，除非 clearIpqsKey=true） */
    private String ipqsKey;
    private boolean clearIpqsKey;

    /** proxycheck.io API Key（留空表示保留原密钥，除非 clearProxyCheckKey=true） */
    private String proxyCheckKey;
    private boolean clearProxyCheckKey;
}

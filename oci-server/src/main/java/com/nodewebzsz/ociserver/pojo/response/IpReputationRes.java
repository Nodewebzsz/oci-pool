package com.nodewebzsz.ociserver.pojo.response;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

/**
 * 公网 IP 纯净度与风险体检统一响应模型（供 Web / Mac / iOS 三端复用）
 */
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class IpReputationRes {

    private String ip;

    /** 综合纯净度评分（0~100，越高越纯净；缺少风险指标时为 null） */
    private Integer score;

    /** 评分等级文案：极佳 / 良好 / 一般 / 较差 / 风险受限 / 离线降级 */
    private String scoreLevel;

    /** IP 属性标签：机房 IP / 住宅 IP / 代理 IP / 未知属性 */
    private String ipType;

    /** 是否原生 IP（true=原生，false=广播，null=未知） */
    private Boolean isNative;

    /** 原生/广播可读标签：原生日本 / 广播 IP / 美国 / 归属待定 */
    private String nativeLabel;

    /** 国家两位代码（如 JP / US / SG） */
    private String countryCode;

    /** 国家中文或可读名称 */
    private String countryName;

    /** 城市名称 */
    private String city;

    /** ASN 编号（如 AS31898） */
    private String asn;

    /** 归属组织（如 Oracle Corporation） */
    private String org;

    /** 滥用/欺诈评分（0~100，越低越安全；缺少风险指标时为 null） */
    private Integer abuseScore;

    /** 风险等级文案：极低风险 / 低风险 / 中等风险 / 高风险 / 风险未知 / 待在线检测 */
    private String riskLevel;

    /** 是否已获取有效的风险/滥用评估指标（false 表示仅具备基础归属/ASN 画像，风险未评估） */
    private boolean riskEvaluated;

    private boolean isDatacenter;
    private boolean isProxy;
    private boolean isVpn;
    private boolean isTor;
    private boolean isAbuser;

    /** 命中的数据源名称（如 ipapi.is / ipwho.is / geolite2） */
    private String provider;

    /** 是否命中服务端 24h 缓存 */
    private boolean cached;

    /** 最近一次检测时间（yyyy-MM-dd HH:mm:ss） */
    private String checkedAt;
}

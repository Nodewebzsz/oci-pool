package com.nodewebzsz.ociserver.service;

import com.nodewebzsz.ociserver.pojo.response.IpReputationRes;

/**
 * 公网 IP 纯净度与风险体检服务
 */
public interface IpReputationService {

    /**
     * 查询指定公网 IP 的纯净度与风险画像
     *
     * @param ip      公网 IPv4 或 IPv6 字面量
     * @param refresh 是否强制绕过 24h 缓存重新检测（受单 IP 冷却窗口保护）
     * @return 体检结果
     */
    IpReputationRes inspectIp(String ip, boolean refresh);

    /**
     * 清空内存缓存（当数据源或 API Key 配置更新时调用）
     */
    void clearCache();
}

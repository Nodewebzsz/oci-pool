package com.nodewebzsz.ociserver.service.impl;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.nodewebzsz.ociserver.pojo.response.IpReputationRes;
import com.nodewebzsz.ociserver.service.IpReputationService;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.utils.PingUtil;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestTemplate;

import java.net.Inet4Address;
import java.net.Inet6Address;
import java.net.InetAddress;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 统一公网 IP 纯净度体检服务实现（方案 B）：
 * 1. 严格校验公网 IP 字面量，禁止域名解析，防范 SSRF；
 * 2. 内置 24h 内存缓存与 15s 单 IP 强制刷新冷却；
 * 3. 默认免费源 ipapi.is -> ipwho.is -> 本地 GeoLite2 自动降级；
 * 4. 若配置了 ABUSEIPDB_API_KEY 或 IPQS_API_KEY，自动融合权威欺诈/滥用分。
 */
@Slf4j
@Service
public class IpReputationServiceImpl implements IpReputationService {

    private static final long CACHE_TTL_MS = 24L * 60 * 60 * 1000;
    /** 缺少完整风险指标（如免费受限响应或离线降级）的缓存保留 10 分钟，避免配置 Key 或上游恢复后长期滞留 */
    private static final long LIMITED_CACHE_TTL_MS = 10L * 60 * 1000;
    private static final long REFRESH_COOLDOWN_MS = 15L * 1000;
    private static final int MAX_CACHE_ENTRIES = 2000;
    /** 缓存解析协议版本；解析规则升级后递增，自动淘汰旧结构内存缓存 */
    static final int CACHE_SCHEMA_VERSION = 3;
    private static final DateTimeFormatter TIME_FMT = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");

    private static final Pattern IPV4_LITERAL = Pattern.compile(
            "^((25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)\\.){3}(25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)$"
    );
    private static final Pattern IPV6_LITERAL = Pattern.compile("^[0-9a-fA-F:]+$");
    private static final Pattern LEADING_NUMBER = Pattern.compile("([0-9]+(?:\\.[0-9]+)?)");
    private static final Pattern ASN_TEXT_PATTERN = Pattern.compile("^(?:AS)?(\\d+)(?:\\s+(.*))?$", Pattern.CASE_INSENSITIVE);

    private static final Map<String, String> COUNTRY_CN = buildCountryNames();
    private static final Map<String, String> COUNTRY_NAME_TO_CODE = buildCountryNameToCode();

    @Autowired(required = false)
    private SystemConfigService systemConfigService;

    private final ObjectMapper objectMapper = new ObjectMapper();
    private final RestTemplate httpClient;
    private final ConcurrentHashMap<String, CacheEntry> cache = new ConcurrentHashMap<String, CacheEntry>();

    public IpReputationServiceImpl() {
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(4500);
        factory.setReadTimeout(5000);
        this.httpClient = new RestTemplate(factory);
    }

    @Override
    public IpReputationRes inspectIp(String rawIp, boolean refresh) {
        String ip = validatePublicIp(rawIp);
        long now = currentTimeMillis();

        CacheEntry cached = cache.get(ip);
        if (cached != null) {
            if (!isCacheEntryValid(cached)) {
                // 旧版协议或缺少基础画像的异常缓存立即失效，避免错误结论持续命中
                cache.remove(ip, cached);
                cached = null;
            } else {
                long ageMs = now - cached.savedAtMs;
                long effectiveTtl = cached.result.isRiskEvaluated() ? CACHE_TTL_MS : LIMITED_CACHE_TTL_MS;
                if (!refresh && ageMs < effectiveTtl) {
                    return copyWithCachedFlag(cached.result, true);
                }
                // 强制刷新冷却保护，避免短时间连击耗尽免费额度
                if (refresh && ageMs < REFRESH_COOLDOWN_MS) {
                    return copyWithCachedFlag(cached.result, true);
                }
            }
        }

        IpReputationRes fresh = queryProviders(ip);
        if (cache.size() >= maxCacheEntries()) {
            evictExpiredOrOldest(now);
        }
        cache.put(ip, new CacheEntry(fresh, now, CACHE_SCHEMA_VERSION));
        return copyWithCachedFlag(fresh, false);
    }

    /** 清空全部内存缓存（可用于配置变更或人工重置） */
    public void clearCache() {
        cache.clear();
    }

    /**
     * 严格校验公网 IPv4 / IPv6 字面量，阻止域名、私网、回环、ULA 与文档保留段（防 SSRF），并返回规范化地址作为缓存键
     */
    public String validatePublicIp(String rawIp) {
        if (StringUtils.isBlank(rawIp)) {
            throw new IllegalArgumentException("公网 IP 不能为空");
        }
        String ip = rawIp.trim();
        boolean looksIpv4 = IPV4_LITERAL.matcher(ip).matches();
        boolean looksIpv6 = ip.contains(":") && IPV6_LITERAL.matcher(ip).matches();
        if (!looksIpv4 && !looksIpv6) {
            throw new IllegalArgumentException("仅支持合法的 IPv4 或 IPv6 地址字面量");
        }
        try {
            InetAddress addr = InetAddress.getByName(ip);
            if (addr.isAnyLocalAddress()
                    || addr.isLoopbackAddress()
                    || addr.isSiteLocalAddress()
                    || addr.isLinkLocalAddress()
                    || addr.isMulticastAddress()) {
                throw new IllegalArgumentException("不支持检测内网、回环或保留地址");
            }
            if (addr instanceof Inet4Address) {
                validatePublicIpv4Bytes(addr.getAddress());
            } else if (addr instanceof Inet6Address) {
                byte[] b = addr.getAddress();
                int b0 = b[0] & 0xFF;
                int b1 = b[1] & 0xFF;
                int b2 = b[2] & 0xFF;
                int b3 = b[3] & 0xFF;
                // 拦截 IPv6 ULA (fc00::/7)、Discard (100::/64)、Documentation (2001:db8::/32)、6to4 保留等
                if ((b0 & 0xFE) == 0xFC
                        || (b0 == 0x01 && b1 == 0x00 && b2 == 0x00 && b3 == 0x00)
                        || (b0 == 0x20 && b1 == 0x01 && b2 == 0x0D && b3 == 0xB8)) {
                    throw new IllegalArgumentException("不支持检测保留或私有 IPv6 网段地址");
                }
                // 拦截 IPv4-mapped IPv6 中的私有/保留 IPv4（例如 ::ffff:10.0.0.1）
                boolean isV4Mapped = true;
                for (int i = 0; i < 10; i++) {
                    if (b[i] != 0) {
                        isV4Mapped = false;
                        break;
                    }
                }
                if (isV4Mapped && (b[10] & 0xFF) == 0xFF && (b[11] & 0xFF) == 0xFF) {
                    byte[] v4 = new byte[]{b[12], b[13], b[14], b[15]};
                    InetAddress mapped = InetAddress.getByAddress(v4);
                    if (mapped.isAnyLocalAddress() || mapped.isLoopbackAddress()
                            || mapped.isSiteLocalAddress() || mapped.isLinkLocalAddress()
                            || mapped.isMulticastAddress()) {
                        throw new IllegalArgumentException("不支持检测映射内网或保留地址");
                    }
                    validatePublicIpv4Bytes(v4);
                }
            }
            // 使用规范化字面量作为统一缓存键，避免等价 IPv6 文本（如省略 0 与全展开）重复建键
            return addr.getHostAddress();
        } catch (IllegalArgumentException e) {
            throw e;
        } catch (Exception e) {
            throw new IllegalArgumentException("IP 地址解析失败");
        }
    }

    private void validatePublicIpv4Bytes(byte[] b) {
        int b0 = b[0] & 0xFF;
        int b1 = b[1] & 0xFF;
        int b2 = b[2] & 0xFF;
        // 拦截 0.0.0.0/8、RFC 6598 CGNAT 100.64.0.0/10、192.0.0.0/24、192.0.2.0/24、198.18.0.0/15、198.51.100.0/24、203.0.113.0/24、224.0.0.0/4+
        if (b0 == 0
                || (b0 == 100 && b1 >= 64 && b1 <= 127)
                || (b0 == 192 && b1 == 0 && (b2 == 0 || b2 == 2))
                || (b0 == 198 && (b1 == 18 || b1 == 19))
                || (b0 == 198 && b1 == 51 && b2 == 100)
                || (b0 == 203 && b1 == 0 && b2 == 113)
                || b0 >= 224) {
            throw new IllegalArgumentException("不支持检测保留网段 IP 地址");
        }
    }

    private IpReputationRes queryProviders(String ip) {
        String preferred = resolvePreferredProvider();
        IpReputationRes res = null;
        IpReputationRes basicFallback = null;

        if ("ipquery".equals(preferred)) {
            res = queryIpQueryIo(ip);
            if (res == null || !res.isRiskEvaluated()) {
                basicFallback = firstNonNull(basicFallback, res);
                res = queryProxyCheckIo(ip);
            }
            if (res == null || !res.isRiskEvaluated()) {
                basicFallback = firstNonNull(basicFallback, res);
                res = queryIpApiIs(ip);
            }
        } else if ("proxycheck".equals(preferred)) {
            res = queryProxyCheckIo(ip);
            if (res == null || !res.isRiskEvaluated()) {
                basicFallback = firstNonNull(basicFallback, res);
                res = queryIpQueryIo(ip);
            }
            if (res == null || !res.isRiskEvaluated()) {
                basicFallback = firstNonNull(basicFallback, res);
                res = queryIpApiIs(ip);
            }
        } else {
            // auto / ipapi_is：优先尝试 ipapi.is（有 Key 返回完整风险 + 原生判定）；若返回免 Key 精简结构无风险指标，自动补全 ipquery.io -> proxycheck.io
            res = queryIpApiIs(ip);
            if (res == null || !res.isRiskEvaluated()) {
                basicFallback = res;
                IpReputationRes ipQueryRes = queryIpQueryIo(ip);
                if (ipQueryRes != null && ipQueryRes.isRiskEvaluated()) {
                    res = ipQueryRes;
                } else {
                    IpReputationRes proxyCheckRes = queryProxyCheckIo(ip);
                    if (proxyCheckRes != null && proxyCheckRes.isRiskEvaluated()) {
                        res = proxyCheckRes;
                    } else {
                        res = firstNonNull(basicFallback, firstNonNull(ipQueryRes, proxyCheckRes));
                    }
                }
            }
        }

        if (res == null) {
            res = basicFallback;
        }
        if (res == null) {
            res = queryIpWhoIs(ip);
        }
        if (res == null) {
            res = fallbackGeoLite(ip);
        }
        enrichWithOptionalKeys(ip, res);
        recomputeDerivedLabels(res);
        res.setCheckedAt(LocalDateTime.now().format(TIME_FMT));
        return res;
    }

    private IpReputationRes firstNonNull(IpReputationRes a, IpReputationRes b) {
        return a != null ? a : b;
    }

    private IpReputationRes queryIpApiIs(String ip) {
        try {
            String key = resolveApiKey(SystemConfigService.IP_REP_IPAPI_IS_KEY, "IPAPI_IS_KEY");
            String url = "https://api.ipapi.is/?q=" + ip;
            if (StringUtils.isNotBlank(key)) {
                url += "&key=" + key.trim();
            }
            JsonNode root = fetchJson(url, Collections.<String, String>emptyMap());
            if (root == null || !root.isObject() || root.has("error")) {
                return null;
            }

            boolean hasDcFlag = isBooleanField(root, "is_datacenter");
            boolean hasProxyFlag = isBooleanField(root, "is_proxy");
            boolean hasVpnFlag = isBooleanField(root, "is_vpn");
            boolean hasTorFlag = isBooleanField(root, "is_tor");
            boolean hasAbuserFlag = isBooleanField(root, "is_abuser");
            // NOTE: 只有当供应商显式返回完整风险布尔集时，才认定风险指标已被评估，绝不把缺失字段默认当成无风险
            boolean hasCompleteRiskFlags = hasDcFlag && hasProxyFlag && hasVpnFlag && hasTorFlag && hasAbuserFlag;

            JsonNode asnNode = root.path("asn");
            JsonNode locNode = root.path("location");
            JsonNode compNode = root.path("company");

            String asnText = "";
            String asnOrg = "";
            String asnCountry = "";
            String asnAbuserRaw = "";
            if (asnNode.isObject()) {
                asnText = extractAsnNumber(asnNode.path("asn").asText(""));
                asnOrg = asnNode.path("org").asText("").trim();
                asnCountry = resolveCountryCode(asnNode.path("country").asText(""), "");
                asnAbuserRaw = asnNode.path("abuser_score").asText("");
            } else if (asnNode.isTextual() || asnNode.isNumber()) {
                // 兼容 ipapi.is 免费精简响应：扁平字符串如 "AS31898 Oracle Corporation"
                String rawAsn = asnNode.asText("").trim();
                asnText = extractAsnNumber(rawAsn);
                asnOrg = extractAsnOrg(rawAsn);
            }

            String companyName = "";
            String compAbuserRaw = "";
            if (compNode.isObject()) {
                companyName = compNode.path("name").asText("").trim();
                compAbuserRaw = compNode.path("abuser_score").asText("");
            } else if (compNode.isTextual()) {
                companyName = compNode.asText("").trim();
            }
            String org = asnNode.isObject()
                    ? firstNonBlank(asnOrg, companyName)
                    : firstNonBlank(companyName, asnOrg);

            String rawCountryCode = "";
            String rawCountryName = "";
            String city = "";
            if (locNode.isObject()) {
                rawCountryCode = locNode.path("country_code").asText("").trim();
                rawCountryName = locNode.path("country").asText("").trim();
                city = locNode.path("city").asText("").trim();
            }
            if (StringUtils.isBlank(rawCountryCode)) {
                rawCountryCode = root.path("country_code").asText("").trim();
            }
            if (StringUtils.isBlank(rawCountryName)) {
                rawCountryName = root.path("country").asText("").trim();
            }
            if (StringUtils.isBlank(city)) {
                city = root.path("city").asText("").trim();
            }

            String locCountry = resolveCountryCode(rawCountryCode, rawCountryName);
            String countryName = resolveCountryCn(locCountry, rawCountryName);

            boolean hasBasicIdentity = StringUtils.isNotBlank(asnText)
                    || StringUtils.isNotBlank(org)
                    || StringUtils.isNotBlank(locCountry)
                    || StringUtils.isNotBlank(countryName)
                    || StringUtils.isNotBlank(city);
            if (!hasBasicIdentity && !hasCompleteRiskFlags) {
                log.warn("ipapi.is 返回不完整响应，触发降级 ip={}", ip);
                return null;
            }

            Boolean isNative = null;
            if (StringUtils.isNotBlank(locCountry) && StringUtils.isNotBlank(asnCountry)) {
                isNative = locCountry.equalsIgnoreCase(asnCountry);
            }

            boolean isProxy = hasProxyFlag && root.path("is_proxy").asBoolean(false);
            boolean isVpn = hasVpnFlag && root.path("is_vpn").asBoolean(false);
            boolean isTor = hasTorFlag && root.path("is_tor").asBoolean(false);
            boolean isAbuser = hasAbuserFlag && root.path("is_abuser").asBoolean(false);
            boolean isDc = hasDcFlag
                    ? root.path("is_datacenter").asBoolean(false)
                    : looksLikeDatacenterOrg(org, asnText);

            Integer abuseScore = null;
            String ipType;
            if (hasCompleteRiskFlags) {
                double abuserRatio = Math.max(
                        parseLeadingRatio(compAbuserRaw),
                        parseLeadingRatio(asnAbuserRaw)
                );
                int computedAbuse = (int) Math.min(100, Math.round(abuserRatio * 100.0));
                if (isAbuser && computedAbuse < 35) {
                    computedAbuse = 35;
                }
                if (isTor && computedAbuse < 65) {
                    computedAbuse = 65;
                }
                abuseScore = computedAbuse;
                ipType = (isProxy || isVpn || isTor)
                        ? "代理 IP"
                        : (isDc ? "机房 IP" : "住宅 IP");
            } else {
                // 缺少风险指标时绝不误判为住宅 IP，仅在命中云商/机房特征时标注机房 IP
                if (isProxy || isVpn || isTor) {
                    ipType = "代理 IP";
                } else if (isDc) {
                    ipType = "机房 IP";
                } else {
                    ipType = "未知属性";
                }
            }

            return IpReputationRes.builder()
                    .ip(ip)
                    .ipType(ipType)
                    .isNative(isNative)
                    .countryCode(locCountry)
                    .countryName(countryName)
                    .city(city)
                    .asn(asnText)
                    .org(org)
                    .abuseScore(abuseScore)
                    .riskEvaluated(hasCompleteRiskFlags)
                    .isDatacenter(isDc)
                    .isProxy(isProxy)
                    .isVpn(isVpn)
                    .isTor(isTor)
                    .isAbuser(isAbuser)
                    .provider("ipapi.is")
                    .build();
        } catch (Exception e) {
            log.warn("ipapi.is 查询失败 ip={}: {}", ip, e.getMessage());
            return null;
        }
    }

    private IpReputationRes queryIpQueryIo(String ip) {
        try {
            JsonNode root = fetchJson("https://api.ipquery.io/" + ip, Collections.<String, String>emptyMap());
            if (root == null || !root.isObject() || root.has("error")) {
                return null;
            }
            JsonNode riskNode = root.path("risk");
            if (!riskNode.isObject()) {
                return null;
            }
            boolean hasRiskFields = isBooleanField(riskNode, "is_datacenter")
                    && isBooleanField(riskNode, "is_proxy")
                    && isBooleanField(riskNode, "is_vpn")
                    && isBooleanField(riskNode, "is_tor")
                    && riskNode.has("risk_score")
                    && riskNode.get("risk_score").isNumber();
            if (!hasRiskFields) {
                return null;
            }

            JsonNode ispNode = root.path("isp");
            JsonNode locNode = root.path("location");
            String asnText = extractAsnNumber(ispNode.path("asn").asText(""));
            String org = firstNonBlank(ispNode.path("org").asText("").trim(), ispNode.path("isp").asText("").trim());
            String rawCountryCode = locNode.path("country_code").asText("").trim();
            String rawCountryName = locNode.path("country").asText("").trim();
            String countryCode = resolveCountryCode(rawCountryCode, rawCountryName);
            String countryName = resolveCountryCn(countryCode, rawCountryName);
            String city = locNode.path("city").asText("").trim();

            boolean isDc = riskNode.path("is_datacenter").asBoolean(false);
            boolean isProxy = riskNode.path("is_proxy").asBoolean(false);
            boolean isVpn = riskNode.path("is_vpn").asBoolean(false);
            boolean isTor = riskNode.path("is_tor").asBoolean(false);
            int riskScore = Math.max(0, Math.min(100, riskNode.path("risk_score").asInt(0)));
            if (isTor && riskScore < 65) {
                riskScore = 65;
            }
            boolean isAbuser = riskScore >= 60;
            String ipType = (isProxy || isVpn || isTor)
                    ? "代理 IP"
                    : (isDc ? "机房 IP" : "住宅 IP");

            return IpReputationRes.builder()
                    .ip(ip)
                    .ipType(ipType)
                    .isNative(null)
                    .countryCode(countryCode)
                    .countryName(countryName)
                    .city(city)
                    .asn(asnText)
                    .org(org)
                    .abuseScore(riskScore)
                    .riskEvaluated(true)
                    .isDatacenter(isDc)
                    .isProxy(isProxy)
                    .isVpn(isVpn)
                    .isTor(isTor)
                    .isAbuser(isAbuser)
                    .provider("ipquery.io")
                    .build();
        } catch (Exception e) {
            log.warn("ipquery.io 查询失败 ip={}: {}", ip, e.getMessage());
            return null;
        }
    }

    private IpReputationRes queryProxyCheckIo(String ip) {
        try {
            String key = resolveApiKey(SystemConfigService.IP_REP_PROXYCHECK_KEY, "PROXYCHECK_API_KEY");
            String url = "https://proxycheck.io/v2/" + ip + "?vpn=1&asn=1&risk=1";
            if (StringUtils.isNotBlank(key)) {
                url += "&key=" + key.trim();
            }
            JsonNode root = fetchJson(url, Collections.<String, String>emptyMap());
            if (root == null || !root.isObject() || !"ok".equalsIgnoreCase(root.path("status").asText(""))) {
                return null;
            }
            JsonNode info = root.path(ip);
            if (!info.isObject() || !info.has("proxy") || !info.has("risk") || !info.get("risk").isNumber()) {
                return null;
            }

            String asnText = extractAsnNumber(info.path("asn").asText(""));
            String org = firstNonBlank(info.path("organisation").asText("").trim(), info.path("provider").asText("").trim());
            String rawCountryCode = info.path("isocode").asText("").trim();
            String rawCountryName = info.path("country").asText("").trim();
            String countryCode = resolveCountryCode(rawCountryCode, rawCountryName);
            String countryName = resolveCountryCn(countryCode, rawCountryName);
            String city = info.path("city").asText("").trim();

            boolean proxyFlag = "yes".equalsIgnoreCase(info.path("proxy").asText("").trim());
            String typeLower = info.path("type").asText("").trim().toLowerCase(Locale.ROOT);
            boolean isVpn = typeLower.contains("vpn");
            boolean isTor = typeLower.contains("tor");
            boolean isProxy = proxyFlag;
            boolean isDc = typeLower.contains("hosting") || looksLikeDatacenterOrg(org, asnText);
            int riskScore = Math.max(0, Math.min(100, info.path("risk").asInt(0)));
            boolean isAbuser = typeLower.contains("compromised") || typeLower.contains("abuse") || riskScore >= 65;

            String ipType;
            if (isProxy || isVpn || isTor) {
                ipType = "代理 IP";
            } else if (isDc) {
                ipType = "机房 IP";
            } else if (typeLower.contains("residential")) {
                ipType = "住宅 IP";
            } else {
                ipType = "未知属性";
            }

            return IpReputationRes.builder()
                    .ip(ip)
                    .ipType(ipType)
                    .isNative(null)
                    .countryCode(countryCode)
                    .countryName(countryName)
                    .city(city)
                    .asn(asnText)
                    .org(org)
                    .abuseScore(riskScore)
                    .riskEvaluated(true)
                    .isDatacenter(isDc)
                    .isProxy(isProxy)
                    .isVpn(isVpn)
                    .isTor(isTor)
                    .isAbuser(isAbuser)
                    .provider("proxycheck.io")
                    .build();
        } catch (Exception e) {
            log.warn("proxycheck.io 查询失败 ip={}: {}", ip, e.getMessage());
            return null;
        }
    }

    private IpReputationRes queryIpWhoIs(String ip) {
        try {
            JsonNode root = fetchJson("https://ipwho.is/" + ip, Collections.<String, String>emptyMap());
            if (root == null || !root.isObject() || !root.path("success").asBoolean(false)) {
                return null;
            }
            JsonNode conn = root.path("connection");
            String asnText = extractAsnNumber(conn.path("asn").asText(""));
            String org = firstNonBlank(conn.path("org").asText("").trim(), conn.path("isp").asText("").trim());
            String rawCountryCode = root.path("country_code").asText("").trim();
            String rawCountryName = root.path("country").asText("").trim();
            String countryCode = resolveCountryCode(rawCountryCode, rawCountryName);
            String countryName = resolveCountryCn(countryCode, rawCountryName);
            String city = root.path("city").asText("").trim();

            if (StringUtils.isBlank(asnText) && StringUtils.isBlank(org)
                    && StringUtils.isBlank(countryCode) && StringUtils.isBlank(countryName)
                    && StringUtils.isBlank(city)) {
                log.warn("ipwho.is 返回不完整响应，触发降级 ip={}", ip);
                return null;
            }

            boolean isDc = looksLikeDatacenterOrg(org, asnText);
            return IpReputationRes.builder()
                    .ip(ip)
                    .ipType(isDc ? "机房 IP" : "未知属性")
                    .isNative(null)
                    .countryCode(countryCode)
                    .countryName(countryName)
                    .city(city)
                    .asn(asnText)
                    .org(org)
                    .abuseScore(null)
                    .riskEvaluated(false)
                    .isDatacenter(isDc)
                    .provider("ipwho.is")
                    .build();
        } catch (Exception e) {
            log.warn("ipwho.is 降级查询失败 ip={}: {}", ip, e.getMessage());
            return null;
        }
    }

    private IpReputationRes fallbackGeoLite(String ip) {
        String geo = "";
        try {
            geo = PingUtil.getGeoInfoByIP(ip);
        } catch (Exception ignored) {
            // 本地库不可用时返回极简降级结构
        }
        return IpReputationRes.builder()
                .ip(ip)
                .score(null)
                .scoreLevel("离线降级")
                .ipType("未知属性")
                .isNative(null)
                .countryCode("")
                .countryName(StringUtils.isNotBlank(geo) ? geo : "归属待探测")
                .city("")
                .asn("")
                .org("")
                .abuseScore(null)
                .riskLevel("待在线检测")
                .riskEvaluated(false)
                .provider("geolite2")
                .build();
    }

    private void enrichWithOptionalKeys(String ip, IpReputationRes res) {
        String abuseKey = resolveApiKey(SystemConfigService.IP_REP_ABUSEIPDB_KEY, "ABUSEIPDB_API_KEY");
        if (StringUtils.isNotBlank(abuseKey)) {
            try {
                Map<String, String> headers = new HashMap<String, String>();
                headers.put("Key", abuseKey.trim());
                headers.put("Accept", "application/json");
                JsonNode root = fetchJson(
                        "https://api.abuseipdb.com/api/v2/check?ipAddress=" + ip + "&maxAgeInDays=90",
                        headers
                );
                if (root != null && root.has("data")) {
                    int conf = root.path("data").path("abuseConfidenceScore").asInt(-1);
                    if (conf >= 0) {
                        int existing = res.getAbuseScore() == null ? 0 : res.getAbuseScore();
                        res.setAbuseScore(Math.max(existing, conf));
                        res.setRiskEvaluated(true);
                        res.setProvider(res.getProvider() + "+abuseipdb");
                    }
                }
            } catch (Exception e) {
                log.debug("AbuseIPDB 增强查询失败 ip={}: {}", ip, e.getMessage());
            }
        }

        String ipqsKey = resolveApiKey(SystemConfigService.IP_REP_IPQS_KEY, "IPQS_API_KEY");
        if (StringUtils.isNotBlank(ipqsKey)) {
            try {
                JsonNode root = fetchJson(
                        "https://ipqualityscore.com/api/json/ip/" + ipqsKey.trim() + "/" + ip,
                        Collections.<String, String>emptyMap()
                );
                if (root != null && root.path("success").asBoolean(false)) {
                    int fraud = root.path("fraud_score").asInt(-1);
                    if (fraud >= 0) {
                        int existing = res.getAbuseScore() == null ? 0 : res.getAbuseScore();
                        res.setAbuseScore(Math.max(existing, fraud));
                        res.setProxy(res.isProxy() || root.path("proxy").asBoolean(false));
                        res.setVpn(res.isVpn() || root.path("vpn").asBoolean(false));
                        res.setTor(res.isTor() || root.path("tor").asBoolean(false));
                        if (res.isProxy() || res.isVpn() || res.isTor()) {
                            res.setIpType("代理 IP");
                        }
                        res.setRiskEvaluated(true);
                        res.setProvider(res.getProvider() + "+ipqs");
                    }
                }
            } catch (Exception e) {
                // IPQS 将密钥置于 URL 路径；HTTP 异常消息可能包含完整 URL，禁止记录原始消息。
                log.debug("IPQualityScore 增强查询失败 ip={}, exception={}", ip, e.getClass().getSimpleName());
            }
        }
    }

    private void recomputeDerivedLabels(IpReputationRes res) {
        String cName = StringUtils.isNotBlank(res.getCountryName()) ? res.getCountryName() : res.getCountryCode();
        if ("geolite2".equals(res.getProvider()) && !res.isRiskEvaluated()) {
            res.setScore(null);
            res.setAbuseScore(null);
            res.setScoreLevel("离线降级");
            res.setRiskLevel("待在线检测");
            res.setNativeLabel(StringUtils.isNotBlank(cName) ? cName : "离线归属");
            return;
        }

        if (Boolean.TRUE.equals(res.getIsNative())) {
            res.setNativeLabel(StringUtils.isNotBlank(cName) ? "原生" + cName : "原生 IP");
        } else if (Boolean.FALSE.equals(res.getIsNative())) {
            res.setNativeLabel(StringUtils.isNotBlank(cName) ? "广播 · " + cName : "广播 IP");
        } else {
            res.setNativeLabel(StringUtils.isNotBlank(cName) ? cName : "归属待定");
        }

        if (!res.isRiskEvaluated()) {
            // 缺少风险证据时保持评分与滥用分为空，显式告知受限/未知
            res.setScore(null);
            res.setAbuseScore(null);
            res.setScoreLevel("风险受限");
            res.setRiskLevel("风险未知");
            return;
        }

        int abuse = res.getAbuseScore() == null ? 0 : Math.max(0, Math.min(100, res.getAbuseScore()));
        res.setAbuseScore(abuse);

        int score = 96;
        if (res.isDatacenter()) {
            score -= 4;
        }
        if (Boolean.FALSE.equals(res.getIsNative())) {
            score -= 8;
        }
        if (res.isProxy() || res.isVpn()) {
            score -= 18;
        }
        if (res.isTor()) {
            score -= 35;
        }
        if (res.isAbuser()) {
            score -= 22;
        }
        score -= (int) Math.round(abuse * 0.65);
        score = Math.max(5, Math.min(100, score));
        res.setScore(score);

        if (score >= 85) {
            res.setScoreLevel("极佳");
        } else if (score >= 70) {
            res.setScoreLevel("良好");
        } else if (score >= 50) {
            res.setScoreLevel("一般");
        } else {
            res.setScoreLevel("较差");
        }

        if (abuse <= 5 && !res.isAbuser() && !res.isTor()) {
            res.setRiskLevel("极低风险");
        } else if (abuse <= 25) {
            res.setRiskLevel("低风险");
        } else if (abuse <= 60) {
            res.setRiskLevel("中等风险");
        } else {
            res.setRiskLevel("高风险");
        }
    }

    /** 便于单测覆写的外部 HTTP JSON 请求入口 */
    protected JsonNode fetchJson(String url, Map<String, String> headers) throws Exception {
        HttpHeaders httpHeaders = new HttpHeaders();
        httpHeaders.set("User-Agent", "OCI-Pool-Server/1.1");
        if (headers != null) {
            for (Map.Entry<String, String> e : headers.entrySet()) {
                httpHeaders.set(e.getKey(), e.getValue());
            }
        }
        HttpEntity<Void> entity = new HttpEntity<Void>(httpHeaders);
        ResponseEntity<String> resp = httpClient.exchange(url, HttpMethod.GET, entity, String.class);
        if (!resp.getStatusCode().is2xxSuccessful() || StringUtils.isBlank(resp.getBody())) {
            return null;
        }
        return objectMapper.readTree(resp.getBody());
    }

    /** 便于单测覆写的环境变量读取 */
    protected String getEnv(String name) {
        return System.getenv(name);
    }

    /** 优先读取面板持久化密钥，其次回退到进程环境变量 */
    protected String resolveApiKey(String configKey, String envName) {
        if (systemConfigService != null) {
            String dbVal = systemConfigService.getEffectiveIpReputationKey(configKey, envName);
            if (StringUtils.isNotBlank(dbVal)) {
                return dbVal;
            }
        }
        return getEnv(envName);
    }

    /** 读取优先主数据源配置（auto / ipapi_is / ipquery / proxycheck） */
    protected String resolvePreferredProvider() {
        if (systemConfigService != null) {
            return systemConfigService.getPreferredIpReputationProvider();
        }
        return "auto";
    }

    /** 便于单测控制时间戳 */
    protected long currentTimeMillis() {
        return System.currentTimeMillis();
    }

    private double parseLeadingRatio(String raw) {
        if (StringUtils.isBlank(raw)) {
            return 0.0;
        }
        Matcher m = LEADING_NUMBER.matcher(raw.trim());
        if (!m.find()) {
            return 0.0;
        }
        try {
            double val = Double.parseDouble(m.group(1));
            return Math.max(0.0, Math.min(1.0, val));
        } catch (NumberFormatException e) {
            return 0.0;
        }
    }

    private boolean isBooleanField(JsonNode root, String field) {
        return root != null && root.has(field) && root.get(field).isBoolean();
    }

    private String extractAsnNumber(String raw) {
        if (StringUtils.isBlank(raw)) {
            return "";
        }
        Matcher m = ASN_TEXT_PATTERN.matcher(raw.trim());
        if (!m.matches()) {
            return "";
        }
        String digits = m.group(1);
        if (StringUtils.isBlank(digits) || "0".equals(digits)) {
            return "";
        }
        return "AS" + digits;
    }

    private String extractAsnOrg(String raw) {
        if (StringUtils.isBlank(raw)) {
            return "";
        }
        Matcher m = ASN_TEXT_PATTERN.matcher(raw.trim());
        if (m.matches() && m.group(2) != null) {
            return m.group(2).trim();
        }
        return "";
    }

    private boolean looksLikeDatacenterOrg(String org, String asn) {
        if ("AS31898".equalsIgnoreCase(asn)) {
            return true;
        }
        if (StringUtils.isBlank(org)) {
            return false;
        }
        String lower = org.toLowerCase(Locale.ROOT);
        return lower.contains("oracle")
                || lower.contains("cloud")
                || lower.contains("hosting")
                || lower.contains("datacenter")
                || lower.contains("data center")
                || lower.contains("amazon")
                || lower.contains("aws")
                || lower.contains("google")
                || lower.contains("microsoft")
                || lower.contains("azure")
                || lower.contains("cloudflare")
                || lower.contains("digitalocean")
                || lower.contains("hetzner")
                || lower.contains("ovh")
                || lower.contains("vultr")
                || lower.contains("linode")
                || lower.contains("akamai")
                || lower.contains("alibaba")
                || lower.contains("aliyun")
                || lower.contains("tencent")
                || lower.contains("server");
    }

    private String resolveCountryCode(String rawCode, String rawName) {
        if (StringUtils.isNotBlank(rawCode)) {
            String trimmed = rawCode.trim().toUpperCase(Locale.ROOT);
            if (trimmed.length() == 2) {
                return trimmed;
            }
            String mappedFromCode = COUNTRY_NAME_TO_CODE.get(rawCode.trim().toLowerCase(Locale.ROOT));
            if (mappedFromCode != null) {
                return mappedFromCode;
            }
        }
        if (StringUtils.isNotBlank(rawName)) {
            String mapped = COUNTRY_NAME_TO_CODE.get(rawName.trim().toLowerCase(Locale.ROOT));
            if (mapped != null) {
                return mapped;
            }
        }
        return "";
    }

    private String resolveCountryCn(String code, String fallback) {
        if (StringUtils.isNotBlank(code)) {
            String cn = COUNTRY_CN.get(code.toUpperCase(Locale.ROOT));
            if (cn != null) {
                return cn;
            }
        }
        return StringUtils.isNotBlank(fallback) ? fallback : code;
    }

    private String firstNonBlank(String a, String b) {
        return StringUtils.isNotBlank(a) ? a : (b == null ? "" : b);
    }

    private boolean isCacheEntryValid(CacheEntry entry) {
        if (entry == null || entry.result == null || entry.schemaVersion != CACHE_SCHEMA_VERSION) {
            return false;
        }
        IpReputationRes res = entry.result;
        if (!res.isRiskEvaluated() && (res.getScore() != null || res.getAbuseScore() != null)) {
            return false;
        }
        // 防御旧版或异常缓存：声称风险已评估但所有基础归属/ASN 字段全为空
        boolean hasIdentity = StringUtils.isNotBlank(res.getAsn())
                || StringUtils.isNotBlank(res.getOrg())
                || StringUtils.isNotBlank(res.getCountryCode())
                || StringUtils.isNotBlank(res.getCountryName())
                || StringUtils.isNotBlank(res.getCity());
        if (res.isRiskEvaluated() && "ipapi.is".equals(res.getProvider()) && !hasIdentity) {
            return false;
        }
        return true;
    }

    private IpReputationRes copyWithCachedFlag(IpReputationRes src, boolean isCached) {
        return IpReputationRes.builder()
                .ip(src.getIp())
                .score(src.getScore())
                .scoreLevel(src.getScoreLevel())
                .ipType(src.getIpType())
                .isNative(src.getIsNative())
                .nativeLabel(src.getNativeLabel())
                .countryCode(src.getCountryCode())
                .countryName(src.getCountryName())
                .city(src.getCity())
                .asn(src.getAsn())
                .org(src.getOrg())
                .abuseScore(src.getAbuseScore())
                .riskLevel(src.getRiskLevel())
                .riskEvaluated(src.isRiskEvaluated())
                .isDatacenter(src.isDatacenter())
                .isProxy(src.isProxy())
                .isVpn(src.isVpn())
                .isTor(src.isTor())
                .isAbuser(src.isAbuser())
                .provider(src.getProvider())
                .cached(isCached)
                .checkedAt(src.getCheckedAt())
                .build();
    }

    private synchronized void evictExpiredOrOldest(long now) {
        for (Map.Entry<String, CacheEntry> e : cache.entrySet()) {
            CacheEntry entry = e.getValue();
            if (!isCacheEntryValid(entry)) {
                cache.remove(e.getKey(), entry);
                continue;
            }
            long ttl = entry.result.isRiskEvaluated() ? CACHE_TTL_MS : LIMITED_CACHE_TTL_MS;
            if (now - entry.savedAtMs >= ttl) {
                cache.remove(e.getKey(), entry);
            }
        }
        int maxEntries = maxCacheEntries();
        if (cache.size() >= maxEntries) {
            List<Map.Entry<String, CacheEntry>> entries = new ArrayList<Map.Entry<String, CacheEntry>>(cache.entrySet());
            Collections.sort(entries, new Comparator<Map.Entry<String, CacheEntry>>() {
                @Override
                public int compare(Map.Entry<String, CacheEntry> a, Map.Entry<String, CacheEntry> b) {
                    return Long.compare(a.getValue().savedAtMs, b.getValue().savedAtMs);
                }
            });
            int removeCount = Math.max(1, entries.size() / 5);
            for (int i = 0; i < removeCount && i < entries.size(); i++) {
                cache.remove(entries.get(i).getKey());
            }
        }
    }

    /** 便于单测覆写的最大缓存容量 */
    protected int maxCacheEntries() {
        return MAX_CACHE_ENTRIES;
    }

    int cacheSize() {
        return cache.size();
    }

    /** 仅用于单测注入历史/损坏缓存条目，验证自动失效逻辑 */
    void putCacheEntryForTest(String ip, IpReputationRes result, long savedAtMs, int schemaVersion) {
        cache.put(validatePublicIp(ip), new CacheEntry(result, savedAtMs, schemaVersion));
    }

    private static Map<String, String> buildCountryNames() {
        Map<String, String> m = new HashMap<String, String>();
        m.put("JP", "日本");
        m.put("KR", "韩国");
        m.put("SG", "新加坡");
        m.put("US", "美国");
        m.put("DE", "德国");
        m.put("GB", "英国");
        m.put("UK", "英国");
        m.put("NL", "荷兰");
        m.put("FR", "法国");
        m.put("CA", "加拿大");
        m.put("AU", "澳大利亚");
        m.put("IN", "印度");
        m.put("BR", "巴西");
        m.put("CH", "瑞士");
        m.put("SE", "瑞典");
        m.put("IT", "意大利");
        m.put("ES", "西班牙");
        m.put("AE", "阿联酋");
        m.put("IL", "以色列");
        m.put("ZA", "南非");
        m.put("HK", "香港");
        m.put("TW", "台湾");
        m.put("CN", "中国");
        m.put("MX", "墨西哥");
        m.put("CL", "智利");
        m.put("CO", "哥伦比亚");
        m.put("SA", "沙特阿拉伯");
        m.put("RS", "塞尔维亚");
        m.put("IE", "爱尔兰");
        m.put("PL", "波兰");
        m.put("FI", "芬兰");
        m.put("NO", "挪威");
        m.put("MY", "马来西亚");
        m.put("ID", "印度尼西亚");
        m.put("TH", "泰国");
        m.put("VN", "越南");
        m.put("PH", "菲律宾");
        m.put("NZ", "新西兰");
        return Collections.unmodifiableMap(m);
    }

    private static Map<String, String> buildCountryNameToCode() {
        Map<String, String> m = new HashMap<String, String>();
        m.put("united states", "US");
        m.put("united states of america", "US");
        m.put("usa", "US");
        m.put("japan", "JP");
        m.put("south korea", "KR");
        m.put("korea, republic of", "KR");
        m.put("republic of korea", "KR");
        m.put("korea", "KR");
        m.put("singapore", "SG");
        m.put("germany", "DE");
        m.put("united kingdom", "GB");
        m.put("great britain", "GB");
        m.put("netherlands", "NL");
        m.put("france", "FR");
        m.put("canada", "CA");
        m.put("australia", "AU");
        m.put("india", "IN");
        m.put("brazil", "BR");
        m.put("switzerland", "CH");
        m.put("sweden", "SE");
        m.put("italy", "IT");
        m.put("spain", "ES");
        m.put("united arab emirates", "AE");
        m.put("israel", "IL");
        m.put("south africa", "ZA");
        m.put("hong kong", "HK");
        m.put("taiwan", "TW");
        m.put("china", "CN");
        m.put("mexico", "MX");
        m.put("chile", "CL");
        m.put("colombia", "CO");
        m.put("saudi arabia", "SA");
        m.put("serbia", "RS");
        m.put("ireland", "IE");
        m.put("poland", "PL");
        m.put("finland", "FI");
        m.put("norway", "NO");
        m.put("malaysia", "MY");
        m.put("indonesia", "ID");
        m.put("thailand", "TH");
        m.put("vietnam", "VN");
        m.put("philippines", "PH");
        m.put("new zealand", "NZ");
        return Collections.unmodifiableMap(m);
    }

    private static final class CacheEntry {
        final IpReputationRes result;
        final long savedAtMs;
        final int schemaVersion;

        CacheEntry(IpReputationRes result, long savedAtMs, int schemaVersion) {
            this.result = result;
            this.savedAtMs = savedAtMs;
            this.schemaVersion = schemaVersion;
        }
    }
}

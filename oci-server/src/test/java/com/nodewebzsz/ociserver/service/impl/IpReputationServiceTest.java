package com.nodewebzsz.ociserver.service.impl;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.nodewebzsz.ociserver.pojo.response.IpReputationRes;
import org.junit.jupiter.api.Test;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

import static org.junit.jupiter.api.Assertions.*;

class IpReputationServiceTest {

    private static final ObjectMapper MAPPER = new ObjectMapper();

    @Test
    void rejectsInvalidAndPrivateIpsToPreventSsrf() {
        IpReputationServiceImpl svc = new IpReputationServiceImpl();
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp(""));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("example.com"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("127.0.0.1"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("10.0.0.18"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("192.168.1.5"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("172.16.0.1"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("100.64.0.1"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("169.254.169.254"));
        assertEquals("138.2.45.142", svc.validatePublicIp(" 138.2.45.142 "));
    }

    @Test
    void parsesIpApiIsNativeOciDatacenterAndRespectsCacheAndCooldown() {
        final AtomicInteger callCount = new AtomicInteger(0);
        final AtomicLong clock = new AtomicLong(1_000_000L);

        IpReputationServiceImpl svc = new IpReputationServiceImpl() {
            @Override
            protected JsonNode fetchJson(String url, Map<String, String> headers) throws Exception {
                callCount.incrementAndGet();
                return MAPPER.readTree(
                        "{"
                                + "\"is_datacenter\":true,\"is_proxy\":false,\"is_vpn\":false,\"is_tor\":false,\"is_abuser\":false,"
                                + "\"asn\":{\"asn\":31898,\"org\":\"Oracle Corporation\",\"country\":\"JP\",\"abuser_score\":\"0.0005 (Very Low)\"},"
                                + "\"company\":{\"name\":\"Oracle Corporation\",\"abuser_score\":\"0.0002 (Very Low)\"},"
                                + "\"location\":{\"country\":\"Japan\",\"country_code\":\"JP\",\"city\":\"Tokyo\"}"
                                + "}"
                );
            }

            @Override
            protected String getEnv(String name) {
                return null;
            }

            @Override
            protected long currentTimeMillis() {
                return clock.get();
            }
        };

        IpReputationRes first = svc.inspectIp("138.2.45.142", false);
        assertFalse(first.isCached());
        assertTrue(first.isRiskEvaluated());
        assertEquals(Integer.valueOf(92), first.getScore());
        assertEquals("极佳", first.getScoreLevel());
        assertEquals("机房 IP", first.getIpType());
        assertEquals(Boolean.TRUE, first.getIsNative());
        assertEquals("原生日本", first.getNativeLabel());
        assertEquals("AS31898", first.getAsn());
        assertEquals(Integer.valueOf(0), first.getAbuseScore());
        assertEquals("极低风险", first.getRiskLevel());
        assertEquals("ipapi.is", first.getProvider());
        assertEquals(1, callCount.get());

        // 24h 内常规请求命中缓存
        clock.addAndGet(5000L);
        IpReputationRes second = svc.inspectIp("138.2.45.142", false);
        assertTrue(second.isCached());
        assertEquals(1, callCount.get());

        // 15s 冷却期内强制刷新仍返回缓存
        IpReputationRes cooled = svc.inspectIp("138.2.45.142", true);
        assertTrue(cooled.isCached());
        assertEquals(1, callCount.get());

        // 超过 15s 冷却后强制刷新重新请求
        clock.addAndGet(20_000L);
        IpReputationRes refreshed = svc.inspectIp("138.2.45.142", true);
        assertFalse(refreshed.isCached());
        assertEquals(2, callCount.get());
    }

    @Test
    void detectsBroadcastIpAndBlendsOptionalAbuseIpDbKey() {
        final Map<String, String> env = new HashMap<String, String>();
        env.put("ABUSEIPDB_API_KEY", "test-key");

        IpReputationServiceImpl svc = new IpReputationServiceImpl() {
            @Override
            protected JsonNode fetchJson(String url, Map<String, String> headers) throws Exception {
                if (url.contains("ipapi.is")) {
                    return MAPPER.readTree(
                            "{"
                                    + "\"is_datacenter\":true,\"is_proxy\":false,\"is_vpn\":false,\"is_tor\":false,\"is_abuser\":false,"
                                    + "\"asn\":{\"asn\":31898,\"org\":\"Oracle\",\"country\":\"US\",\"abuser_score\":\"0.001\"},"
                                    + "\"location\":{\"country\":\"Japan\",\"country_code\":\"JP\",\"city\":\"Tokyo\"}"
                                    + "}"
                    );
                }
                if (url.contains("abuseipdb.com")) {
                    assertEquals("test-key", headers.get("Key"));
                    return MAPPER.readTree("{\"data\":{\"abuseConfidenceScore\":40}}");
                }
                return null;
            }

            @Override
            protected String getEnv(String name) {
                return env.get(name);
            }
        };

        IpReputationRes res = svc.inspectIp("140.238.19.84", false);
        assertTrue(res.isRiskEvaluated());
        assertEquals(Boolean.FALSE, res.getIsNative());
        assertEquals("广播 · 日本", res.getNativeLabel());
        assertEquals(Integer.valueOf(40), res.getAbuseScore());
        assertEquals("中等风险", res.getRiskLevel());
        assertEquals("ipapi.is+abuseipdb", res.getProvider());
        assertNotNull(res.getScore());
        assertTrue(res.getScore() < 70);
    }

    @Test
    void fallsBackToIpWhoIsWhenPrimaryFails() {
        IpReputationServiceImpl svc = new IpReputationServiceImpl() {
            @Override
            protected JsonNode fetchJson(String url, Map<String, String> headers) throws Exception {
                if (url.contains("ipapi.is")) {
                    throw new RuntimeException("timeout");
                }
                if (url.contains("ipwho.is")) {
                    return MAPPER.readTree(
                            "{"
                                    + "\"success\":true,\"country\":\"Singapore\",\"country_code\":\"SG\",\"city\":\"Singapore\","
                                    + "\"connection\":{\"asn\":31898,\"org\":\"Oracle Cloud\"}"
                                    + "}"
                    );
                }
                return null;
            }

            @Override
            protected String getEnv(String name) {
                return null;
            }
        };

        IpReputationRes res = svc.inspectIp("152.70.1.10", false);
        assertEquals("ipwho.is", res.getProvider());
        assertEquals("新加坡", res.getCountryName());
        assertEquals("AS31898", res.getAsn());
        assertEquals("机房 IP", res.getIpType());
        assertFalse(res.isRiskEvaluated());
        assertNull(res.getScore());
        assertEquals("风险受限", res.getScoreLevel());
        assertNull(res.getAbuseScore());
        assertEquals("风险未知", res.getRiskLevel());
    }

    @Test
    void parsesRealFreeTierFlatIpApiIsResponseWithoutFakeLowRiskScore() {
        // 使用真实归档的 ipapi.is 免费精简响应（ipapi-provider-response.json）
        final String realFlatJson = "{"
                + "\"ip\":\"165.1.65.29\","
                + "\"hostname\":null,"
                + "\"is_bogon\":false,"
                + "\"company\":\"Oracle Corporation\","
                + "\"asn\":\"AS31898 Oracle Corporation\","
                + "\"city\":\"Seven Trees\","
                + "\"region\":\"California\","
                + "\"country\":\"United States\","
                + "\"lat\":37.2379,"
                + "\"lon\":-121.7946,"
                + "\"timezone\":\"America/Los_Angeles\","
                + "\"docs\":\"https://ipapi.is/free-tier.html?ref=api\""
                + "}";

        IpReputationServiceImpl svc = new IpReputationServiceImpl() {
            @Override
            protected JsonNode fetchJson(String url, Map<String, String> headers) throws Exception {
                if (url.contains("165.1.65.29")) {
                    return MAPPER.readTree(realFlatJson);
                }
                // 非云商精简响应：缺少风险标志时不得误判为住宅 IP
                return MAPPER.readTree("{"
                        + "\"ip\":\"73.15.20.30\","
                        + "\"company\":\"Comcast Cable Communications\","
                        + "\"asn\":\"AS7922 Comcast Cable Communications\","
                        + "\"city\":\"San Jose\","
                        + "\"country\":\"United States\""
                        + "}");
            }

            @Override
            protected String getEnv(String name) {
                return null;
            }
        };

        IpReputationRes ociRes = svc.inspectIp("165.1.65.29", false);
        assertEquals("AS31898", ociRes.getAsn());
        assertEquals("Oracle Corporation", ociRes.getOrg());
        assertEquals("US", ociRes.getCountryCode());
        assertEquals("美国", ociRes.getCountryName());
        assertEquals("Seven Trees", ociRes.getCity());
        assertEquals("美国", ociRes.getNativeLabel());
        assertEquals("机房 IP", ociRes.getIpType());
        assertTrue(ociRes.isDatacenter());
        assertFalse(ociRes.isRiskEvaluated());
        assertNull(ociRes.getScore());
        assertEquals("风险受限", ociRes.getScoreLevel());
        assertNull(ociRes.getAbuseScore());
        assertEquals("风险未知", ociRes.getRiskLevel());

        IpReputationRes ispRes = svc.inspectIp("73.15.20.30", false);
        assertEquals("AS7922", ispRes.getAsn());
        assertEquals("Comcast Cable Communications", ispRes.getOrg());
        assertEquals("未知属性", ispRes.getIpType());
        assertFalse(ispRes.isDatacenter());
        assertFalse(ispRes.isRiskEvaluated());
        assertNull(ispRes.getScore());
        assertNull(ispRes.getAbuseScore());
    }

    @Test
    void rejectsEmptyOrPartialResponsesAndInvalidatesCorruptLegacyCache() {
        final AtomicLong clock = new AtomicLong(5_000_000L);
        final AtomicInteger mode = new AtomicInteger(0);
        final AtomicInteger calls = new AtomicInteger(0);

        IpReputationServiceImpl svc = new IpReputationServiceImpl() {
            @Override
            protected JsonNode fetchJson(String url, Map<String, String> headers) throws Exception {
                calls.incrementAndGet();
                if (url.contains("ipapi.is")) {
                    int m = mode.get();
                    if (m == 0) {
                        return MAPPER.readTree("{}");
                    }
                    if (m == 1) {
                        return MAPPER.readTree("{\"ip\":\"165.1.65.29\",\"docs\":\"https://ipapi.is/free-tier.html\"}");
                    }
                    if (m == 2) {
                        // 仅含单个 is_datacenter=false，缺少 proxy/vpn/tor/abuser，不得视为完整风险评估或住宅 IP
                        return MAPPER.readTree("{\"is_datacenter\":false,\"company\":\"Local Telecom\",\"country\":\"Japan\"}");
                    }
                    return MAPPER.readTree("{"
                            + "\"ip\":\"165.1.65.29\","
                            + "\"company\":\"Oracle Corporation\","
                            + "\"asn\":\"AS31898 Oracle Corporation\","
                            + "\"city\":\"Seven Trees\","
                            + "\"country\":\"United States\""
                            + "}");
                }
                if (url.contains("ipwho.is")) {
                    if (mode.get() == 0) {
                        return MAPPER.readTree("{\"success\":true,\"country\":\"Japan\",\"country_code\":\"JP\",\"city\":\"Tokyo\",\"connection\":{\"asn\":31898,\"org\":\"Oracle\"}}");
                    }
                    return MAPPER.readTree("{\"success\":false}");
                }
                return null;
            }

            @Override
            protected String getEnv(String name) {
                return null;
            }

            @Override
            protected long currentTimeMillis() {
                return clock.get();
            }
        };

        // 1. 空对象 {} 触发降级到 ipwho.is，不再伪造 96 分住宅 IP
        mode.set(0);
        IpReputationRes emptyFallback = svc.inspectIp("165.1.65.29", false);
        assertEquals("ipwho.is", emptyFallback.getProvider());
        assertEquals("AS31898", emptyFallback.getAsn());
        assertFalse(emptyFallback.isRiskEvaluated());
        assertNull(emptyFallback.getScore());

        // 2. 仅有 ip/docs 的极简响应触发降级至离线 geolite2（score/abuseScore 均为 null）
        svc.clearCache();
        mode.set(1);
        IpReputationRes minimalFallback = svc.inspectIp("165.1.65.29", false);
        assertEquals("geolite2", minimalFallback.getProvider());
        assertFalse(minimalFallback.isRiskEvaluated());
        assertNull(minimalFallback.getScore());
        assertNull(minimalFallback.getAbuseScore());
        assertEquals("离线降级", minimalFallback.getScoreLevel());
        assertEquals("待在线检测", minimalFallback.getRiskLevel());

        // 3. 缺少 proxy/vpn/tor/abuser 的残缺响应不会误判为住宅 IP 与高分
        svc.clearCache();
        mode.set(2);
        IpReputationRes partialRes = svc.inspectIp("165.1.65.29", false);
        assertEquals("ipapi.is", partialRes.getProvider());
        assertEquals("日本", partialRes.getCountryName());
        assertEquals("未知属性", partialRes.getIpType());
        assertFalse(partialRes.isRiskEvaluated());
        assertNull(partialRes.getScore());
        assertEquals("风险受限", partialRes.getScoreLevel());

        // 4. 注入旧版 schema v1 错误缓存（96 分/住宅 IP/空 ASN），即使未带 refresh=true 也应自动失效并重查
        mode.set(3);
        int beforeCalls = calls.get();
        IpReputationRes legacyBad = IpReputationRes.builder()
                .ip("165.1.65.29")
                .score(96)
                .scoreLevel("极佳")
                .ipType("住宅 IP")
                .abuseScore(0)
                .riskLevel("极低风险")
                .riskEvaluated(true)
                .provider("ipapi.is")
                .build();
        svc.putCacheEntryForTest("165.1.65.29", legacyBad, clock.get(), 1);
        IpReputationRes healed = svc.inspectIp("165.1.65.29", false);
        assertFalse(healed.isCached());
        assertTrue(calls.get() > beforeCalls);
        assertEquals("AS31898", healed.getAsn());
        assertEquals("机房 IP", healed.getIpType());
        assertFalse(healed.isRiskEvaluated());
        assertNull(healed.getScore());

        // 5. 风险受限缓存 10 分钟后自动过期，不会滞留 24 小时
        clock.addAndGet(11L * 60 * 1000);
        IpReputationRes expiredLimited = svc.inspectIp("165.1.65.29", false);
        assertFalse(expiredLimited.isCached());
    }

    @Test
    void rejectsIpv6UlaDocAndCanonicalizesValidIpv6CacheKeys() {
        final AtomicInteger calls = new AtomicInteger(0);
        IpReputationServiceImpl svc = new IpReputationServiceImpl() {
            @Override
            protected JsonNode fetchJson(String url, Map<String, String> headers) throws Exception {
                calls.incrementAndGet();
                return MAPPER.readTree(
                        "{"
                                + "\"is_datacenter\":true,\"is_proxy\":false,\"is_vpn\":false,\"is_tor\":false,\"is_abuser\":false,"
                                + "\"asn\":{\"asn\":13335,\"org\":\"Cloudflare\",\"country\":\"US\",\"abuser_score\":\"0\"},"
                                + "\"location\":{\"country\":\"United States\",\"country_code\":\"US\",\"city\":\"San Jose\"}"
                                + "}"
                );
            }

            @Override
            protected String getEnv(String name) {
                return null;
            }
        };

        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("fc00::1"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("fd12:3456:789a::1"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("2001:db8::1"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("::1"));
        assertThrows(IllegalArgumentException.class, () -> svc.validatePublicIp("fe80::1"));

        IpReputationRes v6First = svc.inspectIp("2606:4700:4700::1111", false);
        IpReputationRes v6Second = svc.inspectIp("2606:4700:4700:0:0:0:0:1111", false);
        assertFalse(v6First.isCached());
        assertTrue(v6Second.isCached());
        assertEquals(1, calls.get());
    }

    @Test
    void supportsIpqsFallbackToGeoLite2TtlExpiryAndPartialEviction() {
        final Map<String, String> env = new HashMap<String, String>();
        env.put("IPQS_API_KEY", "ipqs-secret");
        final AtomicLong clock = new AtomicLong(10_000_000L);
        final AtomicInteger calls = new AtomicInteger(0);

        IpReputationServiceImpl svc = new IpReputationServiceImpl() {
            @Override
            protected JsonNode fetchJson(String url, Map<String, String> headers) throws Exception {
                calls.incrementAndGet();
                if (url.contains("ipqualityscore.com")) {
                    return MAPPER.readTree("{\"success\":true,\"fraud_score\":55,\"proxy\":true,\"vpn\":false,\"tor\":false}");
                }
                // 模拟 ipapi.is 与 ipwho.is 双源同时失败，验证离线 GeoLite2 兜底 + IPQS 融合
                throw new RuntimeException("upstream down");
            }

            @Override
            protected String getEnv(String name) {
                return env.get(name);
            }

            @Override
            protected long currentTimeMillis() {
                return clock.get();
            }

            @Override
            protected int maxCacheEntries() {
                return 3;
            }
        };

        IpReputationRes r1 = svc.inspectIp("1.1.1.1", false);
        assertTrue(r1.getProvider().contains("geolite2"));
        assertTrue(r1.getProvider().contains("ipqs"));
        assertTrue(r1.isRiskEvaluated());
        assertEquals(Integer.valueOf(55), r1.getAbuseScore());
        assertEquals("代理 IP", r1.getIpType());
        assertNotNull(r1.getScore());
        assertTrue(r1.isProxy());

        // 超过 24h 后缓存失效重新拉取
        clock.addAndGet(25L * 60 * 60 * 1000);
        IpReputationRes r1Expired = svc.inspectIp("1.1.1.1", false);
        assertFalse(r1Expired.isCached());

        // 验证达到容量上限后仅淘汰最旧项而非整表清空
        clock.addAndGet(1000L);
        svc.inspectIp("8.8.8.8", false);
        clock.addAndGet(1000L);
        svc.inspectIp("8.8.4.4", false);
        clock.addAndGet(1000L);
        svc.inspectIp("9.9.9.9", false);
        assertTrue(svc.cacheSize() >= 2 && svc.cacheSize() <= 3);
    }

    @Test
    void controllerReturnsRealHttp400OnInvalidIp() throws Exception {
        com.nodewebzsz.ociserver.controller.IpReputationController controller =
                new com.nodewebzsz.ociserver.controller.IpReputationController();
        java.lang.reflect.Field field = com.nodewebzsz.ociserver.controller.IpReputationController.class
                .getDeclaredField("ipReputationService");
        field.setAccessible(true);
        field.set(controller, new IpReputationServiceImpl());

        org.springframework.http.ResponseEntity<com.nodewebzsz.ocicommon.param.ApiResponse> resp =
                controller.inspectIp("127.0.0.1", false);
        assertEquals(400, resp.getStatusCodeValue());
        assertNotNull(resp.getBody());
        assertEquals(400, resp.getBody().getCode());
    }

    @Test
    void upgradesLimitedFreeIpApiIsToIpQueryIoAndFallsBackToProxyCheckIo() {
        final AtomicInteger stage = new AtomicInteger(0);
        IpReputationServiceImpl svc = new IpReputationServiceImpl() {
            @Override
            protected JsonNode fetchJson(String url, Map<String, String> headers) throws Exception {
                if (url.contains("api.ipapi.is")) {
                    // 真实免费精简响应：缺少风险指标
                    return MAPPER.readTree("{"
                            + "\"ip\":\"165.1.65.29\","
                            + "\"company\":\"Oracle Corporation\","
                            + "\"asn\":\"AS31898 Oracle Corporation\","
                            + "\"city\":\"Seven Trees\","
                            + "\"country\":\"United States\""
                            + "}");
                }
                if (url.contains("api.ipquery.io")) {
                    if (stage.get() == 0) {
                        return MAPPER.readTree("{"
                                + "\"ip\":\"165.1.65.29\","
                                + "\"isp\":{\"asn\":\"AS31898\",\"org\":\"Oracle Corporation\",\"isp\":\"Oracle Cloud Infrastructure\"},"
                                + "\"location\":{\"country\":\"United States\",\"country_code\":\"US\",\"city\":\"San Jose\"},"
                                + "\"risk\":{\"is_mobile\":false,\"is_vpn\":false,\"is_tor\":false,\"is_proxy\":false,\"is_datacenter\":true,\"risk_score\":0}"
                                + "}");
                    }
                    throw new RuntimeException("ipquery unavailable");
                }
                if (url.contains("proxycheck.io")) {
                    return MAPPER.readTree("{"
                            + "\"status\":\"ok\","
                            + "\"165.1.65.29\":{"
                            + "\"asn\":\"AS31898\","
                            + "\"organisation\":\"Oracle Corporation\","
                            + "\"country\":\"United States\","
                            + "\"isocode\":\"US\","
                            + "\"city\":\"San Jose\","
                            + "\"risk\":66,"
                            + "\"proxy\":\"yes\","
                            + "\"type\":\"VPN\""
                            + "}"
                            + "}");
                }
                return null;
            }

            @Override
            protected String getEnv(String name) {
                return null;
            }
        };

        // 1. ipapi.is 缺少风险指标时自动补全到免 Key 的 ipquery.io
        stage.set(0);
        IpReputationRes ipQueryRes = svc.inspectIp("165.1.65.29", false);
        assertEquals("ipquery.io", ipQueryRes.getProvider());
        assertTrue(ipQueryRes.isRiskEvaluated());
        assertEquals("AS31898", ipQueryRes.getAsn());
        assertEquals("Oracle Corporation", ipQueryRes.getOrg());
        assertEquals("美国", ipQueryRes.getCountryName());
        assertEquals("机房 IP", ipQueryRes.getIpType());
        assertEquals(Integer.valueOf(92), ipQueryRes.getScore());
        assertEquals("极佳", ipQueryRes.getScoreLevel());
        assertEquals(Integer.valueOf(0), ipQueryRes.getAbuseScore());
        assertEquals("极低风险", ipQueryRes.getRiskLevel());

        // 2. ipquery.io 失败时自动降级到 proxycheck.io 并识别 VPN 与高风险分
        svc.clearCache();
        stage.set(1);
        IpReputationRes proxyCheckRes = svc.inspectIp("165.1.65.29", false);
        assertEquals("proxycheck.io", proxyCheckRes.getProvider());
        assertTrue(proxyCheckRes.isRiskEvaluated());
        assertEquals("代理 IP", proxyCheckRes.getIpType());
        assertTrue(proxyCheckRes.isVpn());
        assertEquals(Integer.valueOf(66), proxyCheckRes.getAbuseScore());
        assertEquals("高风险", proxyCheckRes.getRiskLevel());
        assertNotNull(proxyCheckRes.getScore());
        assertTrue(proxyCheckRes.getScore() < 50);
    }

    @Test
    void masksApiSecretsAndNormalizesPreferredProvider() {
        assertEquals("auto", com.nodewebzsz.ociserver.service.impl.system.SystemConfigService.normalizeIpReputationProvider(null));
        assertEquals("ipquery", com.nodewebzsz.ociserver.service.impl.system.SystemConfigService.normalizeIpReputationProvider(" IPQUERY "));
        assertThrows(IllegalArgumentException.class,
                () -> com.nodewebzsz.ociserver.service.impl.system.SystemConfigService.normalizeIpReputationProvider("unknown"));
        assertEquals("abcd****wxyz", com.nodewebzsz.ociserver.service.impl.system.SystemConfigService.maskApiSecret("abcd123456wxyz"));
        assertEquals("a****", com.nodewebzsz.ociserver.service.impl.system.SystemConfigService.maskApiSecret("abc12"));
        assertEquals("", com.nodewebzsz.ociserver.service.impl.system.SystemConfigService.maskApiSecret("   "));
    }
    @Test
    void ipqsFailureLogsDoNotExposeApiKeyInRequestPath() {
        final String secret = "fake-ipqs-regression-secret";
        ch.qos.logback.classic.Logger logger = (ch.qos.logback.classic.Logger)
                org.slf4j.LoggerFactory.getLogger(IpReputationServiceImpl.class);
        ch.qos.logback.classic.Level previousLevel = logger.getLevel();
        ch.qos.logback.core.read.ListAppender<ch.qos.logback.classic.spi.ILoggingEvent> logs =
                new ch.qos.logback.core.read.ListAppender<>();
        logs.start();
        logger.addAppender(logs);
        logger.setLevel(ch.qos.logback.classic.Level.DEBUG);
        try {
            IpReputationServiceImpl svc = new IpReputationServiceImpl() {
                @Override
                protected String getEnv(String name) {
                    return "IPQS_API_KEY".equals(name) ? secret : null;
                }

                @Override
                protected JsonNode fetchJson(String url, Map<String, String> headers) {
                    if (url.contains("ipqualityscore.com")) {
                        throw new org.springframework.web.client.ResourceAccessException(
                                "I/O error on GET request for \"" + url + "\": Read timed out");
                    }
                    return null;
                }
            };
            assertNotNull(svc.inspectIp("1.1.1.1", false));
            assertTrue(logs.list.stream().anyMatch(event ->
                    event.getFormattedMessage().contains("IPQualityScore")));
            assertTrue(logs.list.stream().noneMatch(event ->
                    event.getFormattedMessage().contains(secret)));
        } finally {
            logger.detachAppender(logs);
            logger.setLevel(previousLevel);
            logs.stop();
        }
    }

}

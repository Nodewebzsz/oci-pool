package com.nodewebzsz.ociserver.config.security;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.google.common.net.InetAddresses;
import com.nodewebzsz.ociserver.service.SystemKVStoreService;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import javax.annotation.PostConstruct;
import java.net.InetAddress;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;

/**
 * 端口级隐身 IP 访问白名单服务：
 * - 持久化存储于 SystemKVStore（CLOB 无长度限制）
 * - 运行期使用不可变快照零锁匹配 IPv4 / IPv6 单 IP 与 CIDR
 * - 启用前校验当前客户端 IP 是否被放行，防止管理员误锁自己
 * - 支持环境变量 PANEL_IP_WHITELIST_DISABLE=true 紧急旁路恢复
 */
@Slf4j
@Service
public class IpWhitelistService {

    public static final String KV_KEY = "security.ip.whitelist.config";
    public static final String EMERGENCY_DISABLE_ENV = "PANEL_IP_WHITELIST_DISABLE";
    private static final int MAX_ENTRIES = 500;
    private static final int MAX_RECENT_BLOCKED = 50;
    private static final DateTimeFormatter TIME_FORMATTER = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");

    private final SystemKVStoreService kvStoreService;
    private final ObjectMapper objectMapper;
    private final boolean emergencyBypassed;

    private final AtomicReference<Snapshot> snapshotRef = new AtomicReference<>(Snapshot.disabledDefault());
    private final AtomicLong blockedTotal = new AtomicLong(0);
    private final Deque<BlockedEvent> recentBlocked = new ArrayDeque<>();

    @Autowired
    public IpWhitelistService(SystemKVStoreService kvStoreService, ObjectMapper objectMapper) {
        this(kvStoreService, objectMapper, isEmergencyDisabledFromEnv());
    }

    IpWhitelistService(SystemKVStoreService kvStoreService, ObjectMapper objectMapper, boolean emergencyBypassed) {
        this.kvStoreService = kvStoreService;
        this.objectMapper = objectMapper != null ? objectMapper : new ObjectMapper();
        this.emergencyBypassed = emergencyBypassed;
    }

    private static boolean isEmergencyDisabledFromEnv() {
        String val = System.getenv(EMERGENCY_DISABLE_ENV);
        if (val == null) {
            val = System.getProperty(EMERGENCY_DISABLE_ENV);
        }
        return "true".equalsIgnoreCase(StringUtils.trimToEmpty(val)) || "1".equals(StringUtils.trimToEmpty(val));
    }

    @PostConstruct
    public void loadFromStore() {
        if (kvStoreService == null) {
            return;
        }
        try {
            String raw = kvStoreService.getValue(KV_KEY);
            if (StringUtils.isBlank(raw)) {
                return;
            }
            StoredConfig stored = objectMapper.readValue(raw, StoredConfig.class);
            if (stored == null) {
                return;
            }
            List<WhitelistEntry> entries = normalizeEntries(stored.getEntries());
            boolean allowLoopback = stored.getAllowLoopback() == null || stored.getAllowLoopback();
            snapshotRef.set(buildSnapshot(stored.isEnabled(), allowLoopback, entries));
            log.info("已加载隐身 IP 白名单配置: enabled={}, allowLoopback={}, entries={}",
                    stored.isEnabled(), allowLoopback, entries.size());
        } catch (Exception e) {
            log.warn("加载隐身 IP 白名单配置失败，保持默认关闭态: {}", e.getMessage());
        }
    }

    /**
     * 热路径拦截判定：供 Tomcat Valve 在连接入口零锁调用
     */
    public boolean isRequestAllowed(String clientIp) {
        if (emergencyBypassed) {
            return true;
        }
        Snapshot snapshot = snapshotRef.get();
        if (!snapshot.enabled) {
            return true;
        }
        return matchesSnapshot(snapshot, clientIp);
    }

    public boolean isEnabled() {
        return !emergencyBypassed && snapshotRef.get().enabled;
    }

    public boolean isEmergencyBypassed() {
        return emergencyBypassed;
    }

    /**
     * 记录一次隐身拦截事件（供管理面板查看最近扫描来源）
     */
    public void recordBlocked(String clientIp, String method, String path) {
        blockedTotal.incrementAndGet();
        BlockedEvent event = BlockedEvent.builder()
                .ip(StringUtils.defaultIfBlank(clientIp, "unknown"))
                .method(StringUtils.defaultIfBlank(method, "-"))
                .path(StringUtils.abbreviate(StringUtils.defaultIfBlank(path, "/"), 160))
                .blockedAt(LocalDateTime.now().format(TIME_FORMATTER))
                .build();
        synchronized (recentBlocked) {
            recentBlocked.addFirst(event);
            while (recentBlocked.size() > MAX_RECENT_BLOCKED) {
                recentBlocked.removeLast();
            }
        }
    }

    public void clearBlockedLogs() {
        blockedTotal.set(0);
        synchronized (recentBlocked) {
            recentBlocked.clear();
        }
    }

    /**
     * 获取完整配置与运行状态视图
     */
    public WhitelistView getView(String currentClientIp) {
        Snapshot snap = snapshotRef.get();
        List<BlockedEvent> events;
        synchronized (recentBlocked) {
            events = new ArrayList<>(recentBlocked);
        }
        boolean currentAllowedIfEnabled = matchesSnapshot(snap, currentClientIp);
        return WhitelistView.builder()
                .enabled(snap.enabled)
                .effectiveEnabled(!emergencyBypassed && snap.enabled)
                .allowLoopback(snap.allowLoopback)
                .emergencyBypassed(emergencyBypassed)
                .currentIp(StringUtils.defaultIfBlank(currentClientIp, "unknown"))
                .currentIpAllowed(currentAllowedIfEnabled)
                .entries(new ArrayList<>(snap.entries))
                .blockedTotal(blockedTotal.get())
                .recentBlocked(events)
                .build();
    }

    /**
     * 保存白名单配置（启用时强制校验当前访问 IP 必须被放行，防止管理员误锁自己）
     */
    public synchronized WhitelistView saveConfig(boolean enabled, Boolean allowLoopbackObj,
                                                 List<WhitelistEntry> rawEntries, String currentClientIp) {
        boolean allowLoopback = allowLoopbackObj == null || allowLoopbackObj;
        List<WhitelistEntry> entries = normalizeEntries(rawEntries);
        Snapshot candidate = buildSnapshot(enabled, allowLoopback, entries);

        if (enabled && !emergencyBypassed) {
            if (entries.isEmpty() && !allowLoopback) {
                throw new IllegalArgumentException("启用白名单前请至少添加一条 IP / CIDR 规则");
            }
            if (!matchesSnapshot(candidate, currentClientIp)) {
                throw new IllegalArgumentException(
                        "当前访问 IP（" + StringUtils.defaultIfBlank(currentClientIp, "unknown")
                                + "）不在白名单放行范围内，请先将当前 IP 加入白名单后再开启，以免锁定自己");
            }
        }

        persist(enabled, allowLoopback, entries);
        snapshotRef.set(candidate);
        log.info("隐身 IP 白名单配置已更新: enabled={}, allowLoopback={}, entries={}",
                enabled, allowLoopback, entries.size());
        return getView(currentClientIp);
    }

    /**
     * 一键将当前访问 IP 追加到白名单（不自动改变开关状态）
     */
    public synchronized WhitelistView addCurrentIp(String currentClientIp, String remark) {
        InetAddress addr = parseIpLiteral(currentClientIp);
        if (addr == null) {
            throw new IllegalArgumentException("无法识别当前客户端 IP 地址: " + currentClientIp);
        }
        String canonicalIp = InetAddresses.toAddrString(addr);
        Snapshot current = snapshotRef.get();
        List<WhitelistEntry> nextEntries = new ArrayList<>(current.entries);

        boolean exists = nextEntries.stream().anyMatch(e -> canonicalIp.equalsIgnoreCase(e.getCidr()));
        if (!exists) {
            nextEntries.add(WhitelistEntry.builder()
                    .cidr(canonicalIp)
                    .remark(StringUtils.isNotBlank(remark) ? remark.trim() : "当前访问 IP")
                    .createdAt(LocalDateTime.now().format(TIME_FORMATTER))
                    .build());
        }
        List<WhitelistEntry> normalized = normalizeEntries(nextEntries);
        Snapshot nextSnap = buildSnapshot(current.enabled, current.allowLoopback, normalized);
        persist(current.enabled, current.allowLoopback, normalized);
        snapshotRef.set(nextSnap);
        return getView(canonicalIp);
    }

    private void persist(boolean enabled, boolean allowLoopback, List<WhitelistEntry> entries) {
        if (kvStoreService == null) {
            return;
        }
        try {
            StoredConfig stored = new StoredConfig();
            stored.setEnabled(enabled);
            stored.setAllowLoopback(allowLoopback);
            stored.setEntries(entries);
            String json = objectMapper.writeValueAsString(stored);
            kvStoreService.saveOrUpdate(KV_KEY, json, "端口级隐身 IP 访问白名单配置");
        } catch (Exception e) {
            throw new IllegalStateException("持久化白名单配置失败: " + e.getMessage(), e);
        }
    }

    static List<WhitelistEntry> normalizeEntries(List<WhitelistEntry> rawEntries) {
        if (rawEntries == null || rawEntries.isEmpty()) {
            return Collections.emptyList();
        }
        if (rawEntries.size() > MAX_ENTRIES) {
            throw new IllegalArgumentException("白名单规则数量不能超过 " + MAX_ENTRIES + " 条");
        }
        Map<String, WhitelistEntry> dedup = new LinkedHashMap<>();
        String now = LocalDateTime.now().format(TIME_FORMATTER);
        for (WhitelistEntry raw : rawEntries) {
            if (raw == null || StringUtils.isBlank(raw.getCidr())) {
                continue;
            }
            CidrRule parsed = CidrRule.parse(raw.getCidr());
            String canonical = parsed.canonical();
            String remark = StringUtils.abbreviate(StringUtils.trimToEmpty(raw.getRemark()), 80);
            String createdAt = StringUtils.isNotBlank(raw.getCreatedAt()) ? raw.getCreatedAt().trim() : now;
            dedup.putIfAbsent(canonical, WhitelistEntry.builder()
                    .cidr(canonical)
                    .remark(remark)
                    .createdAt(createdAt)
                    .build());
        }
        return Collections.unmodifiableList(new ArrayList<>(dedup.values()));
    }

    private static Snapshot buildSnapshot(boolean enabled, boolean allowLoopback, List<WhitelistEntry> entries) {
        List<CidrRule> rules = new ArrayList<>(entries.size());
        for (WhitelistEntry entry : entries) {
            rules.add(CidrRule.parse(entry.getCidr()));
        }
        return new Snapshot(enabled, allowLoopback, entries, Collections.unmodifiableList(rules));
    }

    static boolean matchesSnapshot(Snapshot snapshot, String clientIp) {
        InetAddress addr = parseIpLiteral(clientIp);
        if (addr == null) {
            return false;
        }
        if (snapshot.allowLoopback && addr.isLoopbackAddress()) {
            return true;
        }
        for (CidrRule rule : snapshot.rules) {
            if (rule.matches(addr)) {
                return true;
            }
        }
        return false;
    }

    static InetAddress parseIpLiteral(String value) {
        if (value == null) {
            return null;
        }
        String literal = value.trim();
        if (literal.isEmpty() || literal.length() > 45 || literal.indexOf('%') >= 0) {
            return null;
        }
        try {
            return InetAddresses.forString(literal);
        } catch (IllegalArgumentException e) {
            return null;
        }
    }

    static final class Snapshot {
        final boolean enabled;
        final boolean allowLoopback;
        final List<WhitelistEntry> entries;
        final List<CidrRule> rules;

        Snapshot(boolean enabled, boolean allowLoopback, List<WhitelistEntry> entries, List<CidrRule> rules) {
            this.enabled = enabled;
            this.allowLoopback = allowLoopback;
            this.entries = entries;
            this.rules = rules;
        }

        static Snapshot disabledDefault() {
            return new Snapshot(false, true, Collections.emptyList(), Collections.emptyList());
        }
    }

    /**
     * 支持 IPv4、IPv6 及标准 CIDR 前缀的零分配匹配规则
     */
    static final class CidrRule {
        private final byte[] networkBytes;
        private final int prefixLength;
        private final String canonical;

        private CidrRule(byte[] networkBytes, int prefixLength, String canonical) {
            this.networkBytes = networkBytes;
            this.prefixLength = prefixLength;
            this.canonical = canonical;
        }

        static CidrRule parse(String raw) {
            if (raw == null || raw.trim().isEmpty()) {
                throw new IllegalArgumentException("IP / CIDR 规则不能为空");
            }
            String trimmed = raw.trim();
            String[] parts = trimmed.split("/", -1);
            if (parts.length > 2) {
                throw new IllegalArgumentException("非法的 IP / CIDR 格式: " + trimmed);
            }
            InetAddress ip = parseIpLiteral(parts[0]);
            if (ip == null) {
                throw new IllegalArgumentException("非法的 IP 地址: " + trimmed);
            }
            byte[] address = ip.getAddress();
            int maxBits = address.length * 8;
            int prefix = maxBits;
            if (parts.length == 2) {
                if (!parts[1].matches("\\d{1,3}")) {
                    throw new IllegalArgumentException("非法的 CIDR 前缀长度: " + trimmed);
                }
                int parsedPrefix = Integer.parseInt(parts[1]);
                // 兼容 ::ffff:1.2.3.4/120 这类 IPv4-mapped 写法
                boolean mappedIpv4 = parts[0].contains(":") && address.length == 4;
                if (mappedIpv4) {
                    if (parsedPrefix < 96 || parsedPrefix > 128) {
                        throw new IllegalArgumentException("非法的 IPv4 映射 CIDR 前缀长度: " + trimmed);
                    }
                    prefix = parsedPrefix - 96;
                } else {
                    if (parsedPrefix < 0 || parsedPrefix > maxBits) {
                        throw new IllegalArgumentException("非法的 CIDR 前缀长度: " + trimmed);
                    }
                    prefix = parsedPrefix;
                }
            }
            String canonicalAddr = InetAddresses.toAddrString(ip);
            String canonical = (prefix == maxBits) ? canonicalAddr : (canonicalAddr + "/" + prefix);
            return new CidrRule(address, prefix, canonical);
        }

        String canonical() {
            return canonical;
        }

        boolean matches(InetAddress candidate) {
            byte[] candidateBytes = candidate.getAddress();
            if (candidateBytes.length != networkBytes.length) {
                return false;
            }
            int fullBytes = prefixLength / 8;
            for (int i = 0; i < fullBytes; i++) {
                if (candidateBytes[i] != networkBytes[i]) {
                    return false;
                }
            }
            int remainingBits = prefixLength % 8;
            if (remainingBits == 0) {
                return true;
            }
            int mask = 0xFF << (8 - remainingBits);
            return (candidateBytes[fullBytes] & mask) == (networkBytes[fullBytes] & mask);
        }
    }

    @Data
    @NoArgsConstructor
    @AllArgsConstructor
    public static class StoredConfig {
        private boolean enabled;
        private Boolean allowLoopback = Boolean.TRUE;
        private List<WhitelistEntry> entries = new ArrayList<>();
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class WhitelistEntry {
        private String cidr;
        private String remark;
        private String createdAt;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class BlockedEvent {
        private String ip;
        private String method;
        private String path;
        private String blockedAt;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class WhitelistView {
        private boolean enabled;
        private boolean effectiveEnabled;
        private boolean allowLoopback;
        private boolean emergencyBypassed;
        private String currentIp;
        private boolean currentIpAllowed;
        private List<WhitelistEntry> entries;
        private long blockedTotal;
        private List<BlockedEvent> recentBlocked;
    }
}

package com.nodewebzsz.ociserver.service.login;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.nodewebzsz.dao.repository.LoginUserRepository;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ociserver.pojo.request.TelegramConfig;
import com.nodewebzsz.ociserver.service.SystemKVStoreService;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.service.message.TelegramMessageService;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.web.util.HtmlUtils;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.Locale;
import java.util.concurrent.Executor;
import java.util.concurrent.ForkJoinPool;

/**
 * Telegram 私聊登录恢复服务：
 * - 使用独立的 LGR-... 一次性恢复码，仅持久化加盐 SHA-256 摘要，绝不在数据库或日志保存明文
 * - 强绑定签发时的私聊 chatId 与 Bot Token 摘要，防止变更 Bot 或群聊重放
 * - 支持手动在安全设置中签发/轮换/吊销，也支持账号触发临时锁定时自动向私聊下发一次性恢复码
 * - 校验通过后解除 AuthSecurityService 的登录与 MFA 临时锁定并立即作废该恢复码（IP 封禁仍由 /unbanIp 独立管理）
 */
@Service
@Slf4j
public class TelegramLoginRecoveryService {

    public static final String KV_KEY = "security.telegram.login.recovery";
    private static final String CODE_PREFIX = "LGR-";
    private static final char[] CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".toCharArray();
    private static final int CODE_GROUPS = 4;
    private static final int CODE_GROUP_LEN = 4;
    private static final int MAX_RECOVERY_FAILURES = 5;
    private static final long RATE_LIMIT_WINDOW_SECONDS = 15 * 60;
    private static final long AUTO_NOTIFY_COOLDOWN_SECONDS = 60;
    private static final DateTimeFormatter TIME_FMT = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");
    private static final SecureRandom SECURE_RANDOM = new SecureRandom();

    private final SystemKVStoreService kvStoreService;
    private final SystemConfigService systemConfigService;
    private final TelegramMessageService telegramMessageService;
    private final LoginUserRepository loginUserRepository;
    private final TenantRepository tenantRepository;
    private final AuthSecurityService authSecurityService;
    private final ObjectMapper objectMapper;
    private final Clock clock;

    private volatile long lastAutoIssuedEpochSec = 0L;
    // Protected by this monitor; invalidates lock notifications queued before a code lifecycle change.
    private long recoveryGeneration;

    public enum RecoveryResult {
        SUCCESS,
        REJECTED,
        RATE_LIMITED,
        UNAVAILABLE
    }

    @Autowired
    public TelegramLoginRecoveryService(SystemKVStoreService kvStoreService,
                                        SystemConfigService systemConfigService,
                                        TelegramMessageService telegramMessageService,
                                        LoginUserRepository loginUserRepository,
                                        TenantRepository tenantRepository,
                                        AuthSecurityService authSecurityService,
                                        ObjectMapper objectMapper) {
        this(kvStoreService, systemConfigService, telegramMessageService, loginUserRepository,
                tenantRepository, authSecurityService, objectMapper, Clock.systemDefaultZone());
    }

    TelegramLoginRecoveryService(SystemKVStoreService kvStoreService,
                                 SystemConfigService systemConfigService,
                                 TelegramMessageService telegramMessageService,
                                 LoginUserRepository loginUserRepository,
                                 TenantRepository tenantRepository,
                                 AuthSecurityService authSecurityService,
                                 ObjectMapper objectMapper,
                                 Clock clock) {
        this.kvStoreService = kvStoreService;
        this.systemConfigService = systemConfigService;
        this.telegramMessageService = telegramMessageService;
        this.loginUserRepository = loginUserRepository;
        this.tenantRepository = tenantRepository;
        this.authSecurityService = authSecurityService;
        this.objectMapper = objectMapper != null ? objectMapper : new ObjectMapper();
        this.clock = clock != null ? clock : Clock.systemDefaultZone();
    }

    /**
     * 获取当前 Telegram 私聊登录恢复配置与状态（不返回任何明文恢复码或摘要）
     */
    public synchronized RecoveryStatusView getStatus() {
        TelegramConfig config = safeGetTelegramConfig();
        TelegramBinding binding = resolvePrivateBinding(config);
        StoredRecoveryState state = loadState();
        long now = clock.instant().getEpochSecond();

        boolean bindingMatches = binding != null && state != null
                && state.getBoundChatId() == binding.chatId
                && constantTimeEquals(state.getBoundBotHash(), binding.botTokenHash);
        boolean hasActiveCode = state != null
                && StringUtils.isNotBlank(state.getCodeHash())
                && StringUtils.isNotBlank(state.getSalt())
                && bindingMatches;

        boolean rateLimited = false;
        long remainingLockSeconds = 0;
        if (state != null && state.getFailCount() >= MAX_RECOVERY_FAILURES && state.getFailWindowStartEpochSec() > 0) {
            long elapsed = now - state.getFailWindowStartEpochSec();
            if (elapsed >= 0 && elapsed < RATE_LIMIT_WINDOW_SECONDS) {
                rateLimited = true;
                remainingLockSeconds = RATE_LIMIT_WINDOW_SECONDS - elapsed;
            }
        }

        return RecoveryStatusView.builder()
                .telegramEnabled(config != null && config.isEnabled())
                .telegramPrivateChatValid(binding != null)
                .boundChatIdMasked(binding != null ? maskChatId(binding.chatId) : "")
                .hasActiveCode(hasActiveCode)
                .issuedAt(hasActiveCode ? state.getIssuedAt() : null)
                .issuedSource(hasActiveCode ? state.getIssuedSource() : null)
                .rateLimited(rateLimited)
                .remainingLockSeconds(remainingLockSeconds)
                .build();
    }

    /**
     * 手动签发或轮换一次性恢复码，并可选通过 Telegram 私聊同步推送
     */
    public synchronized IssueResult rotateRecoveryCode(boolean sendToTelegram, String source) {
        TelegramConfig config = safeGetTelegramConfig();
        TelegramBinding binding = resolvePrivateBinding(config);
        if (binding == null) {
            throw new IllegalStateException("请先在系统通知设置中启用 Telegram，并配置有效的私聊 Chat ID（正整数）与 Bot Token");
        }

        String plainCode = generateRecoveryCode();
        String salt = generateSaltHex();
        String codeHash = hashRecoveryCode(salt, plainCode);
        String issuedAt = LocalDateTime.now(clock).format(TIME_FMT);

        StoredRecoveryState state = new StoredRecoveryState();
        state.setCodeHash(codeHash);
        state.setSalt(salt);
        state.setBoundChatId(binding.chatId);
        state.setBoundBotHash(binding.botTokenHash);
        state.setIssuedAt(issuedAt);
        state.setIssuedSource(StringUtils.defaultIfBlank(source, "manual"));
        state.setFailCount(0);
        state.setFailWindowStartEpochSec(0L);
        saveState(state);
        recoveryGeneration++;

        boolean delivered = false;
        if (sendToTelegram && telegramMessageService != null) {
            String msg = buildRecoveryIssuedMessage(plainCode, null, issuedAt);
            delivered = telegramMessageService.sendPrivateRecoveryMessage(msg, binding.chatId, binding.botTokenHash);
        }

        return IssueResult.builder()
                .recoveryCode(plainCode)
                .telegramDelivered(delivered)
                .status(getStatus())
                .build();
    }

    /**
     * 停用/作废当前存储的恢复码
     */
    public synchronized RecoveryStatusView revokeRecoveryCode() {
        StoredRecoveryState state = new StoredRecoveryState();
        saveState(state);
        recoveryGeneration++;
        return getStatus();
    }

    /**
     * 账号触发登录或 MFA 临时锁定时，异步自动签发一次性恢复码并通过私聊下发
     */
    public void onAccountLockedAsync(String username, String lockReason) {
        onAccountLockedAsync(username, lockReason, ForkJoinPool.commonPool());
    }

    synchronized void onAccountLockedAsync(String username, String lockReason, Executor executor) {
        long now = clock.instant().getEpochSecond();
        if (now - lastAutoIssuedEpochSec < AUTO_NOTIFY_COOLDOWN_SECONDS) {
            return;
        }
        long generation = recoveryGeneration;
        executor.execute(() -> {
            synchronized (this) {
                if (generation == recoveryGeneration) {
                    issueForAccountLock(username, lockReason);
                }
            }
        });
    }

    synchronized boolean issueForAccountLock(String username, String lockReason) {
        try {
            long now = clock.instant().getEpochSecond();
            if (now - lastAutoIssuedEpochSec < AUTO_NOTIFY_COOLDOWN_SECONDS) {
                return false;
            }
            TelegramConfig config = safeGetTelegramConfig();
            TelegramBinding binding = resolvePrivateBinding(config);
            if (binding == null || telegramMessageService == null) {
                return false;
            }

            // 如果已存在绑定当前私聊与 Bot 的有效恢复码，绝不被暴力破解触发的自动锁覆盖；仅私聊提醒可用 /unlock_login 解锁
            StoredRecoveryState existing = loadState();
            boolean hasValidExisting = existing != null
                    && StringUtils.isNotBlank(existing.getCodeHash())
                    && StringUtils.isNotBlank(existing.getSalt())
                    && existing.getBoundChatId() == binding.chatId
                    && constantTimeEquals(existing.getBoundBotHash(), binding.botTokenHash);

            String issuedAt = LocalDateTime.now(clock).format(TIME_FMT);
            lastAutoIssuedEpochSec = now;
            if (hasValidExisting) {
                String reminder = buildLockReminderMessage(lockReason, issuedAt);
                return telegramMessageService.sendPrivateRecoveryMessage(reminder, binding.chatId, binding.botTokenHash);
            }

            String plainCode = generateRecoveryCode();
            String salt = generateSaltHex();
            String codeHash = hashRecoveryCode(salt, plainCode);

            StoredRecoveryState state = new StoredRecoveryState();
            state.setCodeHash(codeHash);
            state.setSalt(salt);
            state.setBoundChatId(binding.chatId);
            state.setBoundBotHash(binding.botTokenHash);
            state.setIssuedAt(issuedAt);
            state.setIssuedSource("auto_lock");
            state.setFailCount(0);
            state.setFailWindowStartEpochSec(0L);
            saveState(state);

            String msg = buildRecoveryIssuedMessage(plainCode, lockReason, issuedAt);
            return telegramMessageService.sendPrivateRecoveryMessage(msg, binding.chatId, binding.botTokenHash);
        } catch (Exception e) {
            log.warn("自动下发 Telegram 登录恢复码失败，异常类型：{}", e.getClass().getSimpleName());
            return false;
        }
    }

    /**
     * 校验 Telegram 私聊提交的 /unlock_login 四要素，通过后解除登录与 MFA 临时锁定并立即作废恢复码
     */
    public synchronized RecoveryResult recover(long chatId, long fromId, String currentBotToken,
                                               String username, String recoveryCode, String tenantName) {
        try {
            if (chatId <= 0 || fromId != chatId || StringUtils.isBlank(currentBotToken)) {
                return RecoveryResult.REJECTED;
            }
            TelegramConfig config = safeGetTelegramConfig();
            TelegramBinding currentBinding = resolvePrivateBinding(config);
            String currentBotHash = sha256Hex(currentBotToken);
            if (currentBinding == null
                    || currentBinding.chatId != chatId
                    || !constantTimeEquals(currentBinding.botTokenHash, currentBotHash)) {
                return RecoveryResult.REJECTED;
            }

            StoredRecoveryState state = loadState();
            if (state == null || StringUtils.isBlank(state.getCodeHash()) || StringUtils.isBlank(state.getSalt())) {
                return RecoveryResult.REJECTED;
            }
            if (state.getBoundChatId() != chatId || !constantTimeEquals(state.getBoundBotHash(), currentBotHash)) {
                return RecoveryResult.REJECTED;
            }

            long now = clock.instant().getEpochSecond();
            if (state.getFailWindowStartEpochSec() > 0 && now - state.getFailWindowStartEpochSec() >= RATE_LIMIT_WINDOW_SECONDS) {
                state.setFailCount(0);
                state.setFailWindowStartEpochSec(0L);
            }
            if (state.getFailCount() >= MAX_RECOVERY_FAILURES) {
                return RecoveryResult.RATE_LIMITED;
            }

            String user = username == null ? "" : username.trim();
            String code = recoveryCode == null ? "" : recoveryCode.trim().toUpperCase(Locale.ROOT);
            String tenant = tenantName == null ? "" : tenantName.trim();

            boolean codeMatched = !code.isEmpty()
                    && constantTimeEquals(hashRecoveryCode(state.getSalt(), code), state.getCodeHash());
            boolean userValid = !user.isEmpty() && user.length() <= 256
                    && loginUserRepository != null && loginUserRepository.existsByUsername(user);
            boolean tenantValid = !tenant.isEmpty() && tenant.length() <= 256
                    && tenantRepository != null && tenantRepository.countByRecoveryName(tenant) > 0;

            if (!codeMatched || !userValid || !tenantValid) {
                if (state.getFailWindowStartEpochSec() <= 0 || now - state.getFailWindowStartEpochSec() >= RATE_LIMIT_WINDOW_SECONDS) {
                    state.setFailWindowStartEpochSec(now);
                    state.setFailCount(1);
                } else {
                    state.setFailCount(state.getFailCount() + 1);
                }
                saveState(state);
                return state.getFailCount() >= MAX_RECOVERY_FAILURES
                        ? RecoveryResult.RATE_LIMITED
                        : RecoveryResult.REJECTED;
            }

            // 一次性消费：立即清除已使用的恢复码摘要，防止消息删除失败后的重放
            state.setCodeHash(null);
            state.setSalt(null);
            state.setIssuedAt(null);
            state.setIssuedSource(null);
            state.setFailCount(0);
            state.setFailWindowStartEpochSec(0L);
            saveState(state);
            recoveryGeneration++;

            if (authSecurityService != null) {
                authSecurityService.clearLoginAndMfaLock(user);
            }
            log.info("已通过 Telegram 私聊恢复解除账号临时登录锁定");
            return RecoveryResult.SUCCESS;
        } catch (RuntimeException failure) {
            log.warn("Telegram 登录恢复未完成，异常类型：{}", failure.getClass().getSimpleName());
            return RecoveryResult.UNAVAILABLE;
        }
    }

    private String buildRecoveryIssuedMessage(String plainCode, String lockReason, String issuedAt) {
        StringBuilder sb = new StringBuilder();
        sb.append("🔐 <b>OCI-POOL 登录恢复码（仅私聊可见）</b>\n");
        if (StringUtils.isNotBlank(lockReason)) {
            sb.append("触发原因：").append(HtmlUtils.htmlEscape(lockReason)).append("\n");
        }
        sb.append("签发时间：").append(HtmlUtils.htmlEscape(issuedAt)).append("\n");
        sb.append("一次性恢复码：<code>").append(HtmlUtils.htmlEscape(plainCode)).append("</code>\n\n");
        sb.append("如需解除账号或 MFA 临时锁定，请在本私聊发送以下四行（<b>切勿发送网站密码</b>）：\n");
        sb.append("<pre>/unlock_login\n网站用户名\n").append(HtmlUtils.htmlEscape(plainCode)).append("\n任意一个已录入的租户名称</pre>\n");
        sb.append("⚠️ 该恢复码使用一次或重新轮换后立即失效，请妥善保管并注意清理聊天记录。");
        return sb.toString();
    }

    private String buildLockReminderMessage(String lockReason, String triggeredAt) {
        StringBuilder sb = new StringBuilder();
        sb.append("🔐 <b>OCI-POOL 账号临时锁定提醒</b>\n");
        if (StringUtils.isNotBlank(lockReason)) {
            sb.append("触发原因：").append(HtmlUtils.htmlEscape(lockReason)).append("\n");
        }
        sb.append("触发时间：").append(HtmlUtils.htmlEscape(triggeredAt)).append("\n\n");
        sb.append("当前已有您预先保存的一次性恢复码（未作覆盖）。如需提前解除账号或 MFA 临时锁定，请在本私聊发送以下四行：\n");
        sb.append("<pre>/unlock_login\n网站用户名\n已保存的一次性恢复码\n任意一个已录入的租户名称</pre>");
        return sb.toString();
    }

    private TelegramConfig safeGetTelegramConfig() {
        try {
            return systemConfigService != null ? systemConfigService.getTelegramConfig() : null;
        } catch (Exception e) {
            log.warn("读取 Telegram 配置失败，异常类型：{}", e.getClass().getSimpleName());
            return null;
        }
    }

    private static TelegramBinding resolvePrivateBinding(TelegramConfig config) {
        if (config == null || !config.isEnabled()
                || StringUtils.isBlank(config.getBotToken())
                || StringUtils.isBlank(config.getChatId())) {
            return null;
        }
        String trimmedChatId = config.getChatId().trim();
        if (!trimmedChatId.matches("[1-9][0-9]{0,18}")) {
            return null;
        }
        try {
            long chatId = Long.parseLong(trimmedChatId);
            if (chatId <= 0) {
                return null;
            }
            return new TelegramBinding(chatId, sha256Hex(config.getBotToken()));
        } catch (NumberFormatException e) {
            return null;
        }
    }

    private StoredRecoveryState loadState() {
        if (kvStoreService == null) {
            return null;
        }
        try {
            String raw = kvStoreService.getValue(KV_KEY);
            if (StringUtils.isBlank(raw)) {
                return null;
            }
            return objectMapper.readValue(raw, StoredRecoveryState.class);
        } catch (Exception e) {
            log.warn("读取 Telegram 登录恢复状态失败，异常类型：{}", e.getClass().getSimpleName());
            return null;
        }
    }

    private void saveState(StoredRecoveryState state) {
        if (kvStoreService == null) {
            return;
        }
        try {
            String json = objectMapper.writeValueAsString(state);
            kvStoreService.saveOrUpdate(KV_KEY, json, "Telegram 私聊登录恢复状态（仅含加盐摘要）");
        } catch (Exception e) {
            throw new IllegalStateException("保存 Telegram 登录恢复状态失败", e);
        }
    }

    static String generateRecoveryCode() {
        StringBuilder sb = new StringBuilder(CODE_PREFIX);
        for (int g = 0; g < CODE_GROUPS; g++) {
            if (g > 0) {
                sb.append('-');
            }
            for (int i = 0; i < CODE_GROUP_LEN; i++) {
                sb.append(CODE_ALPHABET[SECURE_RANDOM.nextInt(CODE_ALPHABET.length)]);
            }
        }
        return sb.toString();
    }

    private static String generateSaltHex() {
        byte[] bytes = new byte[16];
        SECURE_RANDOM.nextBytes(bytes);
        StringBuilder sb = new StringBuilder(32);
        for (byte b : bytes) {
            sb.append(String.format("%02x", b & 0xff));
        }
        return sb.toString();
    }

    static String hashRecoveryCode(String salt, String code) {
        return sha256Hex(salt + ":" + code);
    }

    static String sha256Hex(String value) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256")
                    .digest(value.getBytes(StandardCharsets.UTF_8));
            StringBuilder hex = new StringBuilder(64);
            for (byte b : digest) {
                hex.append(String.format("%02x", b & 0xff));
            }
            return hex.toString();
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException("SHA-256 不可用", e);
        }
    }

    private static boolean constantTimeEquals(String a, String b) {
        if (a == null || b == null) {
            return false;
        }
        return MessageDigest.isEqual(
                a.getBytes(StandardCharsets.US_ASCII),
                b.getBytes(StandardCharsets.US_ASCII));
    }

    private static String maskChatId(long chatId) {
        String raw = Long.toString(chatId);
        if (raw.length() <= 4) {
            return "****";
        }
        return raw.substring(0, 2) + "****" + raw.substring(raw.length() - 2);
    }

    private static final class TelegramBinding {
        private final long chatId;
        private final String botTokenHash;

        private TelegramBinding(long chatId, String botTokenHash) {
            this.chatId = chatId;
            this.botTokenHash = botTokenHash;
        }
    }

    @Data
    @NoArgsConstructor
    @AllArgsConstructor
    public static class StoredRecoveryState {
        private String codeHash;
        private String salt;
        private long boundChatId;
        private String boundBotHash;
        private String issuedAt;
        private String issuedSource;
        private long failWindowStartEpochSec;
        private int failCount;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class RecoveryStatusView {
        private boolean telegramEnabled;
        private boolean telegramPrivateChatValid;
        private String boundChatIdMasked;
        private boolean hasActiveCode;
        private String issuedAt;
        private String issuedSource;
        private boolean rateLimited;
        private long remainingLockSeconds;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class IssueResult {
        private String recoveryCode;
        private boolean telegramDelivered;
        private RecoveryStatusView status;
    }
}

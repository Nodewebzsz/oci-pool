package com.nodewebzsz.ociserver.config.telegram;

import com.nodewebzsz.ociserver.pojo.request.TelegramConfig;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.service.login.TelegramLoginRecoveryService;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;
import org.telegram.telegrambots.meta.api.objects.Message;
import org.telegram.telegrambots.meta.api.objects.User;

import java.time.Clock;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;

/**
 * Telegram 私聊登录恢复指令处理器：
 * - 在常规日志、等待输入与 AI 对话之前优先拦截 /unlock_login 与误发的 LGR- 恢复码消息
 * - 强制要求私聊、非机器人、发送者与当前绑定的 chatId 及 Bot Token 一致
 * - 校验消息时效（300 秒）、拒绝转发/编辑消息并去重，同时尽力删除含凭据的聊天消息
 */
@Component
@Slf4j
public class TelegramLoginRecoveryHandler {

    static final String COMMAND = "/unlock_login";
    static final String HELP = "请在当前绑定的 Telegram 私聊中，用一条消息发送以下四行：\n"
            + "/unlock_login\n网站用户名\n独立恢复码\n任意一个已录入的租户名称\n"
            + "请勿发送网站密码。恢复码仅用于解除账号登录与 MFA 临时锁定。";
    static final String SUCCESS = "账号登录与 MFA 临时锁定已解除，请返回面板重新登录（本次恢复码已自动失效）。IP 封禁记录与敏感导出限制保持不变。";
    static final String REJECTED = "恢复验证未通过，请核对用户名、恢复码与租户名称后重新发送。";
    static final String EXPIRED = "此恢复消息已失效，请重新发送一条消息。";
    static final String RATE_LIMITED = "恢复验证尝试过多，请稍后再试。";
    static final String UNAVAILABLE = "登录恢复暂时不可用，请稍后再试。";

    private static final long MAX_AGE_SECONDS = 300;
    private static final long MAX_FUTURE_SECONDS = 30;
    private static final int MAX_REMEMBERED_MESSAGES = 4096;

    private final SystemConfigService configs;
    private final TelegramLoginRecoveryService recovery;
    private final Clock clock;
    // 仅缓存 chatId:messageId 与过期时间戳，绝不缓存任何恢复凭据
    private final Map<String, Long> seenMessages = new LinkedHashMap<>();

    @Autowired
    public TelegramLoginRecoveryHandler(SystemConfigService configs, TelegramLoginRecoveryService recovery) {
        this(configs, recovery, Clock.systemUTC());
    }

    TelegramLoginRecoveryHandler(SystemConfigService configs, TelegramLoginRecoveryService recovery, Clock clock) {
        this.configs = configs;
        this.recovery = recovery;
        this.clock = clock;
    }

    /**
     * 拦截 /unlock_login 指令以及任何误粘贴包含 LGR- 恢复码的文本消息，避免流入日志或 AI 对话
     */
    public static boolean isRecoveryText(String text) {
        if (text == null) {
            return false;
        }
        int start = 0;
        while (start < text.length()
                && (Character.isWhitespace(text.charAt(start)) || Character.isSpaceChar(text.charAt(start)))) {
            start++;
        }
        return text.regionMatches(true, start, COMMAND, 0, COMMAND.length())
                || text.toUpperCase(Locale.ROOT).contains("LGR-");
    }

    /**
     * 处理恢复相关消息；返回 true 表示消息已被消费（不再流入后续逻辑）
     */
    public boolean handle(Message message, String currentBotToken, Messenger messenger) {
        if (message == null || !isRecoveryText(message.getText())) {
            return false;
        }
        boolean authorized = false;
        try {
            authorized = isBoundPrivateSender(message, currentBotToken);
            if (!authorized) {
                return true;
            }

            String text = message.getText();
            // 尽力删除含恢复凭据的消息，且绝不在回复或日志中回显原文
            if (!COMMAND.equals(text.trim()) && message.getMessageId() != null && message.getMessageId() > 0) {
                try {
                    messenger.delete(message.getChatId(), message.getMessageId());
                } catch (Exception exception) {
                    log.warn("Telegram 恢复消息删除失败，异常类型：{}", exception.getClass().getSimpleName());
                }
            }

            long now = clock.instant().getEpochSecond();
            if (message.getDate() == null || message.getDate() <= 0
                    || now - message.getDate().longValue() > MAX_AGE_SECONDS
                    || message.getDate().longValue() - now > MAX_FUTURE_SECONDS
                    || message.getForwardDate() != null || message.getEditDate() != null
                    || message.getMessageId() == null || message.getMessageId() <= 0) {
                reply(messenger, message.getChatId(), EXPIRED);
                return true;
            }
            if (!claimMessage(message, now)) {
                return true;
            }

            String[] lines = text.replace("\r\n", "\n").split("\n", -1);
            if (text.length() > 4096 || lines.length != 4 || !COMMAND.equals(lines[0].trim())
                    || !validLine(lines[1]) || !validLine(lines[2]) || !validLine(lines[3])) {
                reply(messenger, message.getChatId(), HELP);
                return true;
            }

            TelegramLoginRecoveryService.RecoveryResult result = recovery.recover(
                    message.getChatId(),
                    message.getFrom().getId(),
                    currentBotToken,
                    lines[1].trim(),
                    lines[2].trim(),
                    lines[3].trim());

            String response = result == TelegramLoginRecoveryService.RecoveryResult.SUCCESS ? SUCCESS
                    : result == TelegramLoginRecoveryService.RecoveryResult.RATE_LIMITED ? RATE_LIMITED
                    : result == TelegramLoginRecoveryService.RecoveryResult.REJECTED ? REJECTED
                    : UNAVAILABLE;
            reply(messenger, message.getChatId(), response);
        } catch (Exception exception) {
            // 仅记录异常类名，防止异常消息包含敏感恢复凭据
            log.warn("Telegram 恢复流程处理失败，异常类型：{}", exception.getClass().getSimpleName());
            if (authorized) {
                reply(messenger, message.getChatId(), UNAVAILABLE);
            }
        }
        return true;
    }

    private boolean isBoundPrivateSender(Message message, String currentBotToken) {
        User sender = message.getFrom();
        if (message.getChat() == null || !"private".equals(message.getChat().getType())
                || sender == null || !Boolean.FALSE.equals(sender.getIsBot())
                || sender.getId() == null || sender.getId() <= 0
                || message.getChatId() == null || !sender.getId().equals(message.getChatId())) {
            return false;
        }
        TelegramConfig config = configs.getTelegramConfig();
        if (config == null || !config.isEnabled()
                || currentBotToken == null || currentBotToken.isEmpty()
                || !currentBotToken.equals(config.getBotToken())
                || config.getChatId() == null) {
            return false;
        }
        String chatId = config.getChatId().trim();
        if (!chatId.matches("[1-9][0-9]{0,18}")) {
            return false;
        }
        try {
            return Long.parseLong(chatId) == sender.getId();
        } catch (NumberFormatException exception) {
            return false;
        }
    }

    private synchronized boolean claimMessage(Message message, long now) {
        Iterator<Map.Entry<String, Long>> iterator = seenMessages.entrySet().iterator();
        while (iterator.hasNext()) {
            if (iterator.next().getValue() < now) {
                iterator.remove();
            }
        }
        String key = message.getChatId() + ":" + message.getMessageId();
        if (seenMessages.containsKey(key) || seenMessages.size() >= MAX_REMEMBERED_MESSAGES) {
            return false;
        }
        seenMessages.put(key, message.getDate().longValue() + MAX_AGE_SECONDS);
        return true;
    }

    private static boolean validLine(String line) {
        if (line.trim().isEmpty()) {
            return false;
        }
        for (int index = 0; index < line.length(); index++) {
            if (Character.isISOControl(line.charAt(index))) {
                return false;
            }
        }
        return true;
    }

    private static void reply(Messenger messenger, long chatId, String text) {
        try {
            messenger.reply(chatId, text);
        } catch (Exception exception) {
            log.warn("Telegram 恢复响应发送失败，异常类型：{}", exception.getClass().getSimpleName());
        }
    }

    public interface Messenger {
        void reply(long chatId, String text) throws Exception;

        void delete(long chatId, int messageId) throws Exception;
    }
}

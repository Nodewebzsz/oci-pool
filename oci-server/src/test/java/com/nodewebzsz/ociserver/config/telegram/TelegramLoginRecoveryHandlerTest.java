package com.nodewebzsz.ociserver.config.telegram;

import com.nodewebzsz.ociserver.pojo.request.TelegramConfig;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.service.login.TelegramLoginRecoveryService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.telegram.telegrambots.meta.api.objects.Chat;
import org.telegram.telegrambots.meta.api.objects.Message;
import org.telegram.telegrambots.meta.api.objects.User;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class TelegramLoginRecoveryHandlerTest {

    private static final String BOT_TOKEN = "123456:SECRET-BOT-TOKEN";
    private static final long BOUND_CHAT_ID = 55667788L;
    private static final Instant NOW = Instant.parse("2026-05-01T12:00:00Z");

    private SystemConfigService systemConfigService;
    private TelegramLoginRecoveryService recoveryService;
    private TelegramLoginRecoveryHandler handler;
    private RecordingMessenger messenger;

    @BeforeEach
    void setUp() {
        systemConfigService = mock(SystemConfigService.class);
        TelegramConfig tg = new TelegramConfig();
        tg.setEnabled(true);
        tg.setBotToken(BOT_TOKEN);
        tg.setChatId(String.valueOf(BOUND_CHAT_ID));
        when(systemConfigService.getTelegramConfig()).thenReturn(tg);

        recoveryService = mock(TelegramLoginRecoveryService.class);
        handler = new TelegramLoginRecoveryHandler(
                systemConfigService, recoveryService, Clock.fixed(NOW, ZoneOffset.UTC));
        messenger = new RecordingMessenger();
    }

    @Test
    void isRecoveryTextMatchesCommandAndAccidentalRecoveryCode() {
        assertTrue(TelegramLoginRecoveryHandler.isRecoveryText("/unlock_login"));
        assertTrue(TelegramLoginRecoveryHandler.isRecoveryText("  /UNLOCK_LOGIN\nadmin\nLGR-1234\ntenant"));
        assertTrue(TelegramLoginRecoveryHandler.isRecoveryText("my code is lgr-ABCD-1234"));
        assertFalse(TelegramLoginRecoveryHandler.isRecoveryText("/start"));
        assertFalse(TelegramLoginRecoveryHandler.isRecoveryText("hello ai"));
    }

    @Test
    void ignoresNonPrivateOrUnauthorizedSenderWithoutReplying() {
        Message groupMsg = buildMessage(-100999L, BOUND_CHAT_ID, "supergroup", false,
                "/unlock_login\nadmin\nLGR-AAAA-BBBB-CCCC-DDDD\ntenant", 10, (int) NOW.getEpochSecond());

        assertTrue(handler.handle(groupMsg, BOT_TOKEN, messenger));
        assertTrue(messenger.replies.isEmpty());
        assertTrue(messenger.deletedIds.isEmpty());
        verifyNoInteractions(recoveryService);

        Message wrongUserMsg = buildMessage(999999L, 999999L, "private", false,
                "/unlock_login\nadmin\nLGR-AAAA-BBBB-CCCC-DDDD\ntenant", 11, (int) NOW.getEpochSecond());
        assertTrue(handler.handle(wrongUserMsg, BOT_TOKEN, messenger));
        assertTrue(messenger.replies.isEmpty());
        verifyNoInteractions(recoveryService);
    }

    @Test
    void validFourLineCommandDeletesSensitiveMessageAndRepliesSuccess() {
        when(recoveryService.recover(BOUND_CHAT_ID, BOUND_CHAT_ID, BOT_TOKEN,
                "admin", "LGR-AAAA-BBBB-CCCC-DDDD", "sg-tenant"))
                .thenReturn(TelegramLoginRecoveryService.RecoveryResult.SUCCESS);

        Message msg = buildMessage(BOUND_CHAT_ID, BOUND_CHAT_ID, "private", false,
                "/unlock_login\nadmin\nLGR-AAAA-BBBB-CCCC-DDDD\nsg-tenant", 42, (int) NOW.getEpochSecond() - 5);

        assertTrue(handler.handle(msg, BOT_TOKEN, messenger));
        assertEquals(List.of(42), messenger.deletedIds);
        assertEquals(List.of(TelegramLoginRecoveryHandler.SUCCESS), messenger.replies);

        // 同一 messageId 去重，不再二次调用
        assertTrue(handler.handle(msg, BOT_TOKEN, messenger));
        verify(recoveryService, times(1)).recover(anyLong(), anyLong(), anyString(), anyString(), anyString(), anyString());
    }

    @Test
    void rejectsExpiredAndForwardedMessages() {
        Message expired = buildMessage(BOUND_CHAT_ID, BOUND_CHAT_ID, "private", false,
                "/unlock_login\nadmin\nLGR-AAAA-BBBB-CCCC-DDDD\nsg-tenant", 50, (int) NOW.getEpochSecond() - 400);
        assertTrue(handler.handle(expired, BOT_TOKEN, messenger));
        assertEquals(List.of(TelegramLoginRecoveryHandler.EXPIRED), messenger.replies);
        assertEquals(List.of(50), messenger.deletedIds);

        messenger.replies.clear();
        Message forwarded = buildMessage(BOUND_CHAT_ID, BOUND_CHAT_ID, "private", false,
                "/unlock_login\nadmin\nLGR-AAAA-BBBB-CCCC-DDDD\nsg-tenant", 51, (int) NOW.getEpochSecond());
        forwarded.setForwardDate((int) NOW.getEpochSecond() - 10);
        assertTrue(handler.handle(forwarded, BOT_TOKEN, messenger));
        assertEquals(List.of(TelegramLoginRecoveryHandler.EXPIRED), messenger.replies);
        verifyNoInteractions(recoveryService);
    }

    @Test
    void bareCommandRepliesHelpWithoutDeleting() {
        Message bare = buildMessage(BOUND_CHAT_ID, BOUND_CHAT_ID, "private", false,
                "/unlock_login", 60, (int) NOW.getEpochSecond());
        assertTrue(handler.handle(bare, BOT_TOKEN, messenger));
        assertTrue(messenger.deletedIds.isEmpty());
        assertEquals(List.of(TelegramLoginRecoveryHandler.HELP), messenger.replies);
    }

    private static Message buildMessage(long chatId, long fromId, String chatType, boolean isBot,
                                        String text, int messageId, int dateSec) {
        Message msg = new Message();
        Chat chat = new Chat();
        chat.setId(chatId);
        chat.setType(chatType);
        msg.setChat(chat);

        User from = new User();
        from.setId(fromId);
        from.setIsBot(isBot);
        msg.setFrom(from);

        msg.setText(text);
        msg.setMessageId(messageId);
        msg.setDate(dateSec);
        return msg;
    }

    private static final class RecordingMessenger implements TelegramLoginRecoveryHandler.Messenger {
        private final List<String> replies = new ArrayList<>();
        private final List<Integer> deletedIds = new ArrayList<>();

        @Override
        public void reply(long chatId, String text) {
            replies.add(text);
        }

        @Override
        public void delete(long chatId, int messageId) {
            deletedIds.add(messageId);
        }
    }
}

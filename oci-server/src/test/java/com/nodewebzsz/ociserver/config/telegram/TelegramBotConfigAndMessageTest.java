package com.nodewebzsz.ociserver.config.telegram;

import com.nodewebzsz.dao.entity.SystemConfig;
import com.nodewebzsz.dao.repository.SystemConfigRepository;
import com.nodewebzsz.ociserver.pojo.request.ProxyConfig;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.service.message.TelegramMessageService;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;
import org.telegram.telegrambots.bots.DefaultBotOptions;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicBoolean;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class TelegramBotConfigAndMessageTest {

    @Test
    void createBotOptionsHotReloadsLatestProxyConfig() {
        SystemConfigService configService = mock(SystemConfigService.class);
        TelegramBotConfig botConfig = new TelegramBotConfig();
        ReflectionTestUtils.setField(botConfig, "systemConfigService", configService);

        ProxyConfig httpProxy = new ProxyConfig();
        httpProxy.setEnabled(true);
        httpProxy.setType("HTTP");
        httpProxy.setHost("127.0.0.1");
        httpProxy.setPort(7890);
        when(configService.getProxyConfig()).thenReturn(httpProxy);

        DefaultBotOptions first = botConfig.createBotOptions(true);
        assertEquals(DefaultBotOptions.ProxyType.HTTP, first.getProxyType());
        assertEquals("127.0.0.1", first.getProxyHost());
        assertEquals(7890, first.getProxyPort());

        // 切换为 SOCKS5 代理后应立即生效，不复旧单例
        ProxyConfig socksProxy = new ProxyConfig();
        socksProxy.setEnabled(true);
        socksProxy.setType("SOCKS5");
        socksProxy.setHost("10.0.0.2");
        socksProxy.setPort(1080);
        when(configService.getProxyConfig()).thenReturn(socksProxy);

        DefaultBotOptions second = botConfig.createBotOptions(true);
        assertNotSame(first, second);
        assertEquals(DefaultBotOptions.ProxyType.SOCKS5, second.getProxyType());
        assertEquals("10.0.0.2", second.getProxyHost());
        assertEquals(1080, second.getProxyPort());

        // 关闭代理后回到 NO_PROXY
        ProxyConfig disabled = new ProxyConfig();
        disabled.setEnabled(false);
        when(configService.getProxyConfig()).thenReturn(disabled);

        DefaultBotOptions third = botConfig.createBotOptions(true);
        assertEquals(DefaultBotOptions.ProxyType.NO_PROXY, third.getProxyType());
    }

    @Test
    void prepareExplicitBotOptionsRejectsInvalidProxyConfig() {
        SystemConfigService configService = mock(SystemConfigService.class);
        TelegramBotConfig botConfig = new TelegramBotConfig();
        ReflectionTestUtils.setField(botConfig, "systemConfigService", configService);

        ProxyConfig bad = new ProxyConfig();
        bad.setEnabled(true);
        bad.setType("HTTP");
        bad.setHost("");
        bad.setPort(7890);
        when(configService.getProxyConfig()).thenReturn(bad);

        assertThrows(IllegalStateException.class, botConfig::prepareExplicitBotOptions);
    }

    @Test
    void sendPrivateRecoveryMessageVerifiesChatIdAndBotTokenHash() throws Exception {
        SystemConfigRepository repo = mock(SystemConfigRepository.class);
        when(repo.findByKey("telegram.bot.token")).thenReturn(Optional.of(cfg("telegram.bot.token", "999:REAL-TOKEN", true)));
        when(repo.findByKey("telegram.chat.id")).thenReturn(Optional.of(cfg("telegram.chat.id", "12345678", true)));
        when(repo.findByKey("telegram.enabled")).thenReturn(Optional.of(cfg("telegram.enabled", "true", true)));

        AtomicBoolean sent = new AtomicBoolean(false);
        TelegramMessageService svc = new TelegramMessageService() {
            @Override
            protected boolean sendPrivateTelegramRequest(String botToken, long chatId, String message) {
                sent.set(true);
                return true;
            }
        };
        ReflectionTestUtils.setField(svc, "systemConfigRepository", repo);

        String realHash = sha256("999:REAL-TOKEN");
        String wrongHash = sha256("999:WRONG-TOKEN");

        assertFalse(svc.sendPrivateRecoveryMessage("secret", 12345678L, wrongHash));
        assertFalse(svc.sendPrivateRecoveryMessage("secret", 87654321L, realHash));
        assertFalse(sent.get());

        assertTrue(svc.sendPrivateRecoveryMessage("secret", 12345678L, realHash));
        assertTrue(sent.get());
    }

    private static SystemConfig cfg(String key, String value, boolean enabled) {
        SystemConfig c = new SystemConfig();
        c.setKey(key);
        c.setValue(value);
        c.setEnabled(enabled);
        return c;
    }

    private static String sha256(String value) throws Exception {
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8));
        StringBuilder hex = new StringBuilder(64);
        for (byte b : digest) {
            hex.append(String.format("%02x", b & 0xff));
        }
        return hex.toString();
    }
}

package com.nodewebzsz.ociserver.service.login;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.nodewebzsz.dao.repository.LoginUserRepository;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ociserver.pojo.request.TelegramConfig;
import com.nodewebzsz.ociserver.service.SystemKVStoreService;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.service.message.TelegramMessageService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class TelegramLoginRecoveryServiceTest {

    private final Map<String, String> kvStore = new HashMap<>();
    private SystemKVStoreService kvStoreService;
    private SystemConfigService systemConfigService;
    private TelegramMessageService telegramMessageService;
    private LoginUserRepository loginUserRepository;
    private TenantRepository tenantRepository;
    private AuthSecurityService authSecurityService;
    private MutableClock clock;
    private TelegramLoginRecoveryService service;

    private static final String BOT_TOKEN = "123456:ABC-DEF-TOKEN";
    private static final long CHAT_ID = 987654321L;

    @BeforeEach
    void setUp() {
        kvStore.clear();
        kvStoreService = mock(SystemKVStoreService.class);
        when(kvStoreService.getValue(anyString())).thenAnswer(inv -> kvStore.get(inv.getArgument(0)));
        doAnswer(inv -> {
            kvStore.put(inv.getArgument(0), inv.getArgument(1));
            return null;
        }).when(kvStoreService).saveOrUpdate(anyString(), anyString(), anyString());

        systemConfigService = mock(SystemConfigService.class);
        TelegramConfig tg = new TelegramConfig();
        tg.setEnabled(true);
        tg.setBotToken(BOT_TOKEN);
        tg.setChatId(String.valueOf(CHAT_ID));
        when(systemConfigService.getTelegramConfig()).thenReturn(tg);

        telegramMessageService = mock(TelegramMessageService.class);
        when(telegramMessageService.sendPrivateRecoveryMessage(anyString(), eq(CHAT_ID), anyString()))
                .thenReturn(true);

        loginUserRepository = mock(LoginUserRepository.class);
        when(loginUserRepository.existsByUsername("admin")).thenReturn(true);

        tenantRepository = mock(TenantRepository.class);
        when(tenantRepository.countByRecoveryName("my-oci-tenant")).thenReturn(1L);

        authSecurityService = new AuthSecurityService();
        authSecurityService.init();

        clock = new MutableClock(Instant.parse("2026-05-01T10:00:00Z"));
        service = new TelegramLoginRecoveryService(
                kvStoreService,
                systemConfigService,
                telegramMessageService,
                loginUserRepository,
                tenantRepository,
                authSecurityService,
                new ObjectMapper(),
                clock
        );
        authSecurityService.setTelegramLoginRecoveryService(service);
    }

    @Test
    void rotateStoresOnlySaltedHashAndDeliversPrivately() {
        TelegramLoginRecoveryService.IssueResult issued = service.rotateRecoveryCode(true, "manual");

        assertNotNull(issued.getRecoveryCode());
        assertTrue(issued.getRecoveryCode().startsWith("LGR-"));
        assertTrue(issued.isTelegramDelivered());
        assertTrue(issued.getStatus().isHasActiveCode());
        assertTrue(issued.getStatus().isTelegramPrivateChatValid());

        String storedJson = kvStore.get(TelegramLoginRecoveryService.KV_KEY);
        assertNotNull(storedJson);
        assertFalse(storedJson.contains(issued.getRecoveryCode()), "恢复码明文不得持久化到数据库");
        verify(telegramMessageService).sendPrivateRecoveryMessage(
                contains(issued.getRecoveryCode()), eq(CHAT_ID), eq(TelegramLoginRecoveryService.sha256Hex(BOT_TOKEN)));
    }

    @Test
    void rotateRejectsGroupChatIdOrDisabledTelegram() {
        TelegramConfig groupCfg = new TelegramConfig();
        groupCfg.setEnabled(true);
        groupCfg.setBotToken(BOT_TOKEN);
        groupCfg.setChatId("-1001234567890");
        when(systemConfigService.getTelegramConfig()).thenReturn(groupCfg);

        assertThrows(IllegalStateException.class, () -> service.rotateRecoveryCode(true, "manual"));
    }

    @Test
    void recoverUnlocksLoginAndMfaAndInvalidatesOneTimeCode() {
        TelegramLoginRecoveryService.IssueResult issued = service.rotateRecoveryCode(false, "manual");

        // 触发登录与 MFA 临时锁定
        for (int i = 0; i < AuthSecurityService.MAX_LOGIN_FAIL_COUNT; i++) {
            authSecurityService.recordLoginFailure("203.0.113.10", "admin");
        }
        for (int i = 0; i < AuthSecurityService.MAX_MFA_FAIL_COUNT; i++) {
            authSecurityService.recordMfaFailure("203.0.113.10", "admin");
        }
        assertThrows(IllegalStateException.class, () -> authSecurityService.checkLoginLock("203.0.113.10", "admin"));
        assertThrows(IllegalStateException.class, () -> authSecurityService.checkMfaLock("203.0.113.10", "admin"));

        // 合法恢复
        TelegramLoginRecoveryService.RecoveryResult result = service.recover(
                CHAT_ID, CHAT_ID, BOT_TOKEN, "admin", issued.getRecoveryCode(), "my-oci-tenant");
        assertEquals(TelegramLoginRecoveryService.RecoveryResult.SUCCESS, result);

        // 登录与 MFA 锁均已解除
        assertDoesNotThrow(() -> authSecurityService.checkLoginLock("203.0.113.10", "admin"));
        assertDoesNotThrow(() -> authSecurityService.checkMfaLock("203.0.113.10", "admin"));
        assertFalse(service.getStatus().isHasActiveCode());

        // 同一恢复码不得重放
        TelegramLoginRecoveryService.RecoveryResult replay = service.recover(
                CHAT_ID, CHAT_ID, BOT_TOKEN, "admin", issued.getRecoveryCode(), "my-oci-tenant");
        assertEquals(TelegramLoginRecoveryService.RecoveryResult.REJECTED, replay);
    }

    @Test
    void recoverRateLimitsAfterFiveFailuresAndResetsAfterWindow() {
        TelegramLoginRecoveryService.IssueResult issued = service.rotateRecoveryCode(false, "manual");

        for (int i = 0; i < 4; i++) {
            assertEquals(TelegramLoginRecoveryService.RecoveryResult.REJECTED,
                    service.recover(CHAT_ID, CHAT_ID, BOT_TOKEN, "admin", "LGR-WRONG-0000-0000-0000", "my-oci-tenant"));
        }
        assertEquals(TelegramLoginRecoveryService.RecoveryResult.RATE_LIMITED,
                service.recover(CHAT_ID, CHAT_ID, BOT_TOKEN, "admin", "LGR-WRONG-0000-0000-0000", "my-oci-tenant"));
        assertTrue(service.getStatus().isRateLimited());

        // 即使输入正确恢复码，限流窗口内仍被拒绝
        assertEquals(TelegramLoginRecoveryService.RecoveryResult.RATE_LIMITED,
                service.recover(CHAT_ID, CHAT_ID, BOT_TOKEN, "admin", issued.getRecoveryCode(), "my-oci-tenant"));

        // 15 分钟后限流窗口自动重置
        clock.advanceSeconds(15 * 60 + 1);
        assertFalse(service.getStatus().isRateLimited());
        assertEquals(TelegramLoginRecoveryService.RecoveryResult.SUCCESS,
                service.recover(CHAT_ID, CHAT_ID, BOT_TOKEN, "admin", issued.getRecoveryCode(), "my-oci-tenant"));
    }

    @Test
    void issueForAccountLockSendsOneTimeRecoveryCodeAndRespectsCooldown() {
        assertTrue(service.issueForAccountLock("admin", "连续登录密码验证失败"));
        assertTrue(service.getStatus().isHasActiveCode());
        assertEquals("auto_lock", service.getStatus().getIssuedSource());

        // 60 秒冷却期内不重复下发
        assertFalse(service.issueForAccountLock("admin", "连续登录密码验证失败"));
        clock.advanceSeconds(61);
        assertTrue(service.issueForAccountLock("admin", "连续 MFA 验证码验证失败"));
    }

    @Test
    void queuedAutoIssueCannotUndoRecoveryOrRevocation() {
        java.util.List<Runnable> queued = new java.util.ArrayList<>();
        TelegramLoginRecoveryService.IssueResult issued = service.rotateRecoveryCode(false, "manual");
        service.onAccountLockedAsync("admin", "locked", queued::add);
        assertEquals(TelegramLoginRecoveryService.RecoveryResult.SUCCESS,
                service.recover(CHAT_ID, CHAT_ID, BOT_TOKEN, "admin", issued.getRecoveryCode(), "my-oci-tenant"));
        queued.remove(0).run();
        assertFalse(service.getStatus().isHasActiveCode(), "old queued lock must not recreate a consumed code");

        clock.advanceSeconds(61);
        service.onAccountLockedAsync("admin", "locked", queued::add);
        service.revokeRecoveryCode();
        queued.remove(0).run();
        assertFalse(service.getStatus().isHasActiveCode(), "old queued lock must not recreate a revoked code");

        clock.advanceSeconds(61);
        service.onAccountLockedAsync("admin", "new lock", queued::add);
        queued.remove(0).run();
        assertTrue(service.getStatus().isHasActiveCode(), "a newly triggered lock can still issue a code");
    }

    private static final class MutableClock extends Clock {
        private final AtomicReference<Instant> current;

        private MutableClock(Instant initial) {
            this.current = new AtomicReference<>(initial);
        }

        void advanceSeconds(long seconds) {
            current.updateAndGet(t -> t.plusSeconds(seconds));
        }

        @Override
        public java.time.ZoneId getZone() {
            return ZoneOffset.UTC;
        }

        @Override
        public Clock withZone(java.time.ZoneId zone) {
            return this;
        }

        @Override
        public Instant instant() {
            return current.get();
        }
    }
}

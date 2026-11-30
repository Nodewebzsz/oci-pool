package com.nodewebzsz.ociserver.service.security;

import com.nodewebzsz.ocicommon.param.PingResult;
import com.nodewebzsz.ocicommon.utils.PingUtil;
import com.nodewebzsz.ociserver.service.impl.TenantServiceImpl;
import com.nodewebzsz.ociserver.service.impl.VerifyServiceImpl;
import com.nodewebzsz.ociserver.service.login.AuthSecurityService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.file.Path;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;

class SecurityHardeningRegressionTest {

    @Test
    void pingUtilRejectsCommandAndFlagInjection() {
        assertTrue(PingUtil.isValidPingTarget("1.1.1.1"));
        assertTrue(PingUtil.isValidPingTarget("2606:4700:4700::1111"));
        assertTrue(PingUtil.isValidPingTarget("oracle.com"));

        String[] maliciousTargets = {
                "1.1.1.1; id",
                "1.1.1.1 && whoami",
                "1.1.1.1 | cat /etc/passwd",
                "$(whoami)",
                "`id`",
                "-c 1 1.1.1.1",
                "1.1.1.1\nid",
                "   ",
                ""
        };
        for (String payload : maliciousTargets) {
            assertFalse(PingUtil.isValidPingTarget(payload), "应拦截非法目标: " + payload);
            assertThrows(IllegalArgumentException.class, () -> PingUtil.buildPingCommand(payload, 5000, "linux"));
            PingResult result = PingUtil.ping(payload, 1000);
            assertFalse(result.isReachable());
            assertEquals("Error: Invalid host", result.getStatistics());
        }

        List<String> unixCmd = PingUtil.buildPingCommand("8.8.8.8", 5000, "Linux");
        assertEquals(List.of("ping", "-c", "5", "-W", "5", "8.8.8.8"), unixCmd);

        List<String> winCmd = PingUtil.buildPingCommand("8.8.8.8", 5000, "Windows 11");
        assertEquals(List.of("ping", "-n", "5", "-w", "5000", "8.8.8.8"), winCmd);
    }

    @Test
    void tenantKeyFilePathPreventsTraversal(@TempDir Path tempDir) {
        Path normalizedBase = tempDir.toAbsolutePath().normalize();

        Path safe = TenantServiceImpl.resolveSafeKeyFilePath(tempDir.toString(), "../../etc/passwd");
        assertTrue(safe.startsWith(normalizedBase));
        assertEquals(normalizedBase, safe.getParent());
        assertFalse(safe.getFileName().toString().contains(".."));
        assertFalse(safe.getFileName().toString().contains("/"));

        Path winTraversal = TenantServiceImpl.resolveSafeKeyFilePath(tempDir.toString(), "..\\..\\windows\\system.ini");
        assertTrue(winTraversal.startsWith(normalizedBase));
        assertEquals(normalizedBase, winTraversal.getParent());

        Path dotOnly = TenantServiceImpl.resolveSafeKeyFilePath(tempDir.toString(), "....");
        assertTrue(dotOnly.startsWith(normalizedBase));
        assertTrue(dotOnly.getFileName().toString().endsWith("oci_key.pem"));

        assertThrows(IllegalArgumentException.class,
                () -> TenantServiceImpl.resolveSafeKeyFilePath(tempDir.toString(), "bad\0key.pem"));
    }

    @Test
    void authSecurityServiceLocksMfaBruteForce() {
        AuthSecurityService securityService = new AuthSecurityService();
        securityService.init();

        String ip = "203.0.113.10";
        String user = "admin";

        for (int i = 1; i <= 4; i++) {
            String msg = securityService.recordMfaFailure(ip, user);
            assertTrue(msg.contains("还可尝试"));
            assertDoesNotThrow(() -> securityService.checkMfaLock(ip, user));
        }

        String lockMsg = securityService.recordMfaFailure(ip, user);
        assertTrue(lockMsg.contains("已达上限"));

        IllegalStateException ex = assertThrows(IllegalStateException.class,
                () -> securityService.checkMfaLock(ip, user));
        assertTrue(ex.getMessage().contains("锁定"));

        // 更换 IP 仍无法绕过账号维度的 MFA 锁定
        assertThrows(IllegalStateException.class,
                () -> securityService.checkMfaLock("198.51.100.20", user));

        securityService.clearMfaFailure(ip, user);
        assertDoesNotThrow(() -> securityService.checkMfaLock(ip, user));
    }

    @Test
    void verifyCodeGenerationProducesSixDigits() {
        VerifyServiceImpl verifyService = new VerifyServiceImpl();
        for (int i = 0; i < 20; i++) {
            String code = verifyService.generateVerificationCode();
            assertNotNull(code);
            assertTrue(code.matches("\\d{6}"), "验证码必须为 6 位数字: " + code);
        }
    }
}

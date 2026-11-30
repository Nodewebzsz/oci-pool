package com.nodewebzsz.ociserver.config.socket;

import org.junit.jupiter.api.Test;
import org.springframework.web.socket.WebSocketSession;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class WebSocketSessionGuardTest {

    @Test
    void rejectsSessionWithoutHandshakeAttributes() throws Exception {
        WebSocketSessionGuard guard = new WebSocketSessionGuard((loginId, token) -> true);
        WebSocketSession session = mockSession("s-missing", null, null);

        assertFalse(guard.registerAndVerify(session));
        assertEquals(0, guard.getTrackedSessionCount());
        verify(session).close(WebSocketSessionGuard.UNAUTHORIZED_CLOSE);
    }

    @Test
    void closesActiveSessionWhenTokenExpiresDuringVerifyActive() throws Exception {
        AtomicBoolean valid = new AtomicBoolean(true);
        WebSocketSessionGuard guard = new WebSocketSessionGuard((loginId, token) -> valid.get());
        WebSocketSession session = mockSession("s-1", "admin", "tok-1");

        assertTrue(guard.registerAndVerify(session));
        assertEquals(1, guard.getTrackedSessionCount());
        assertTrue(guard.verifyActive(session));

        valid.set(false);
        assertFalse(guard.verifyActive(session));
        assertEquals(0, guard.getTrackedSessionCount());
        verify(session).close(WebSocketSessionGuard.UNAUTHORIZED_CLOSE);
    }

    @Test
    void revokesMatchingSessionsOnLogoutKickoutReplacedAndDisable() throws Exception {
        WebSocketSessionGuard guard = new WebSocketSessionGuard((loginId, token) -> true);
        WebSocketSession user1a = mockSession("s-1a", "user1", "tok-1");
        WebSocketSession user1b = mockSession("s-1b", "user1", "tok-2");
        WebSocketSession user2 = mockSession("s-2", "user2", "tok-3");

        assertTrue(guard.registerAndVerify(user1a));
        assertTrue(guard.registerAndVerify(user1b));
        assertTrue(guard.registerAndVerify(user2));
        assertEquals(3, guard.getTrackedSessionCount());

        // 登出仅关闭 tok-1 对应的会话
        guard.doLogout(null, "user1", "tok-1");
        verify(user1a).close(WebSocketSessionGuard.UNAUTHORIZED_CLOSE);
        verify(user1b, never()).close(WebSocketSessionGuard.UNAUTHORIZED_CLOSE);
        verify(user2, never()).close(WebSocketSessionGuard.UNAUTHORIZED_CLOSE);
        assertEquals(2, guard.getTrackedSessionCount());

        // 封禁账号关闭该 loginId 下剩余会话，不影响其他用户
        guard.doDisable(null, "user1", "login", -1, 3600);
        verify(user1b).close(WebSocketSessionGuard.UNAUTHORIZED_CLOSE);
        verify(user2, never()).close(WebSocketSessionGuard.UNAUTHORIZED_CLOSE);
        assertEquals(1, guard.getTrackedSessionCount());

        // 正常关闭连接时注销跟踪
        guard.unregister(user2);
        assertEquals(0, guard.getTrackedSessionCount());
    }

    private static WebSocketSession mockSession(String id, String loginId, String token) {
        WebSocketSession session = mock(WebSocketSession.class);
        Map<String, Object> attrs = new HashMap<>();
        if (loginId != null) {
            attrs.put(PanelWebSocketHandshake.ATTR_LOGIN_ID, loginId);
        }
        if (token != null) {
            attrs.put(PanelWebSocketHandshake.ATTR_TOKEN_VALUE, token);
        }
        when(session.getId()).thenReturn(id);
        when(session.getAttributes()).thenReturn(attrs);
        when(session.isOpen()).thenReturn(true);
        return session;
    }
}

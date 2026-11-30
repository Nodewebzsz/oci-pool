package com.nodewebzsz.ociserver.config.socket;

import cn.dev33.satoken.dao.SaTokenDao;
import cn.dev33.satoken.listener.SaTokenListenerForSimple;
import cn.dev33.satoken.stp.StpUtil;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.WebSocketSession;

import java.util.Map;
import java.util.Objects;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.BiPredicate;

/**
 * 运行期 WebSocket 鉴权与会话吊销守卫。
 *
 * <p>在握手拦截之上提供纵深防御：校验会话绑定的登录态与 Token 活跃性，
 * 并在 Sa-Token 登出、踢下线、顶替或封禁时立即主动关闭对应长连接。</p>
 */
@Slf4j
@Component
public class WebSocketSessionGuard extends SaTokenListenerForSimple {

    public static final CloseStatus UNAUTHORIZED_CLOSE =
            new CloseStatus(CloseStatus.POLICY_VIOLATION.getCode(), "WebSocket session unauthorized or expired");

    private final Map<String, TrackedSession> activeSessions = new ConcurrentHashMap<>();
    private final BiPredicate<String, String> tokenValidator;

    public WebSocketSessionGuard() {
        this((expectedLoginId, tokenValue) -> {
            if (expectedLoginId == null || expectedLoginId.trim().isEmpty()
                    || tokenValue == null || tokenValue.trim().isEmpty()) {
                return false;
            }
            try {
                Object actualLoginId = StpUtil.getLoginIdByToken(tokenValue);
                if (actualLoginId == null || !expectedLoginId.equals(String.valueOf(actualLoginId))) {
                    return false;
                }
                // 同时校验活跃超时，防止 Token 已过期但仍维持长连接推送
                return StpUtil.getStpLogic().getTokenActiveTimeoutByToken(tokenValue) != SaTokenDao.NOT_VALUE_EXPIRE;
            } catch (Exception e) {
                return false;
            }
        });
    }

    /** 包内构造器：用于单元测试注入自定义校验器，避免依赖全局 Sa-Token 静态状态 */
    WebSocketSessionGuard(BiPredicate<String, String> tokenValidator) {
        this.tokenValidator = tokenValidator;
    }

    /**
     * 在 {@code afterConnectionEstablished} 入口调用：校验握手凭据并注册活跃会话。
     */
    public boolean registerAndVerify(WebSocketSession session) {
        if (session == null) {
            return false;
        }
        String loginId = readAttr(session, PanelWebSocketHandshake.ATTR_LOGIN_ID);
        String tokenValue = readAttr(session, PanelWebSocketHandshake.ATTR_TOKEN_VALUE);
        if (loginId == null || tokenValue == null || !tokenValidator.test(loginId, tokenValue)) {
            log.warn("[WebSocketGuard] Rejecting unauthenticated WebSocket session: sessionId={}", session.getId());
            closeQuietly(session);
            return false;
        }
        activeSessions.put(session.getId(), new TrackedSession(session, loginId, tokenValue));
        return true;
    }

    /**
     * 在处理客户端消息或定时推送敏感数据前调用：校验 Token 是否仍然有效，失效则立即断开。
     */
    public boolean verifyActive(WebSocketSession session) {
        if (session == null) {
            return false;
        }
        String loginId = readAttr(session, PanelWebSocketHandshake.ATTR_LOGIN_ID);
        String tokenValue = readAttr(session, PanelWebSocketHandshake.ATTR_TOKEN_VALUE);
        if (loginId == null || tokenValue == null || !tokenValidator.test(loginId, tokenValue)) {
            log.warn("[WebSocketGuard] Closing expired/revoked WebSocket session: sessionId={}, loginId={}",
                    session.getId(), loginId);
            activeSessions.remove(session.getId());
            closeQuietly(session);
            return false;
        }
        return true;
    }

    public void unregister(WebSocketSession session) {
        if (session != null && session.getId() != null) {
            activeSessions.remove(session.getId());
        }
    }

    public int getTrackedSessionCount() {
        return activeSessions.size();
    }

    @Override
    public void doLogout(String loginType, Object loginId, String tokenValue) {
        if (!matchesLoginType(loginType)) {
            return;
        }
        revokeByTokenOrLogin(tokenValue, loginId == null ? null : String.valueOf(loginId), "logout");
    }

    @Override
    public void doKickout(String loginType, Object loginId, String tokenValue) {
        if (!matchesLoginType(loginType)) {
            return;
        }
        revokeByTokenOrLogin(tokenValue, loginId == null ? null : String.valueOf(loginId), "kickout");
    }

    @Override
    public void doReplaced(String loginType, Object loginId, String tokenValue) {
        if (!matchesLoginType(loginType)) {
            return;
        }
        revokeByTokenOrLogin(tokenValue, loginId == null ? null : String.valueOf(loginId), "replaced");
    }

    @Override
    public void doDisable(String loginType, Object loginId, String service, int level, long disableTime) {
        if (!matchesLoginType(loginType)) {
            return;
        }
        revokeByTokenOrLogin(null, loginId == null ? null : String.valueOf(loginId), "disable");
    }

    private static boolean matchesLoginType(String loginType) {
        if (loginType == null) {
            return true;
        }
        try {
            return StpUtil.getLoginType().equals(loginType);
        } catch (Exception ignored) {
            return true;
        }
    }

    void revokeByTokenOrLogin(String tokenValue, String loginId, String reason) {
        int closed = 0;
        for (Map.Entry<String, TrackedSession> entry : activeSessions.entrySet()) {
            TrackedSession tracked = entry.getValue();
            boolean matchToken = tokenValue != null && !tokenValue.isEmpty()
                    && Objects.equals(tracked.tokenValue, tokenValue);
            boolean matchLoginOnly = (tokenValue == null || tokenValue.isEmpty())
                    && loginId != null && Objects.equals(tracked.loginId, loginId);
            if (matchToken || matchLoginOnly) {
                activeSessions.remove(entry.getKey(), tracked);
                closeQuietly(tracked.session);
                closed++;
            }
        }
        if (closed > 0) {
            log.info("[WebSocketGuard] Session state changed ({}), forcefully closed {} WebSocket sessions: loginId={}",
                    reason, closed, loginId);
        }
    }

    private static String readAttr(WebSocketSession session, String key) {
        Map<String, Object> attrs = session.getAttributes();
        if (attrs == null) {
            return null;
        }
        Object val = attrs.get(key);
        if (!(val instanceof String)) {
            return null;
        }
        String trimmed = ((String) val).trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    private static void closeQuietly(WebSocketSession session) {
        try {
            if (session.isOpen()) {
                synchronized (session) {
                    if (session.isOpen()) {
                        session.close(UNAUTHORIZED_CLOSE);
                    }
                }
            }
        } catch (Exception ignored) {
            // 会话可能已处于关闭态，忽略容器抛出的重复关闭异常
        }
    }

    private static final class TrackedSession {
        final WebSocketSession session;
        final String loginId;
        final String tokenValue;

        TrackedSession(WebSocketSession session, String loginId, String tokenValue) {
            this.session = session;
            this.loginId = loginId;
            this.tokenValue = tokenValue;
        }
    }
}

package com.nodewebzsz.ociserver.config.socket;

import cn.dev33.satoken.SaManager;
import cn.dev33.satoken.dao.SaTokenDao;
import cn.dev33.satoken.exception.NotLoginException;
import cn.dev33.satoken.stp.StpUtil;
import com.nodewebzsz.ocicommon.utils.IpUtils;
import com.nodewebzsz.ociserver.config.exception.IpBannedException;
import com.nodewebzsz.ociserver.config.security.PanelRequestOrigins;
import com.nodewebzsz.ociserver.service.LoginAttemptService;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpStatus;
import org.springframework.http.server.ServerHttpRequest;
import org.springframework.http.server.ServerHttpResponse;
import org.springframework.http.server.ServletServerHttpRequest;
import org.springframework.http.server.ServletServerHttpResponse;
import org.springframework.stereotype.Component;
import org.springframework.web.context.request.RequestAttributes;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;
import org.springframework.web.socket.WebSocketHandler;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;
import org.springframework.web.socket.server.HandshakeInterceptor;

import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;
import java.util.Map;
import java.util.function.Consumer;

/**
 * 统一 WebSocket 握手安全拦截器：
 * 执行 IP 封禁拦截、禁止 URL 查询参数传 Token、Sa-Token 登录态校验与精确 Origin 校验。
 */
@Slf4j
@Component
public final class PanelWebSocketHandshake implements HandshakeInterceptor {
    public static final String ATTR_LOGIN_ID = "wsLoginId";
    public static final String ATTR_TOKEN_VALUE = "wsTokenValue";
    private static final String SESSION_TOKEN = PanelWebSocketHandshake.class.getName() + ".sessionToken";

    private final PanelRequestOrigins origins;
    private final Consumer<String> ipBanChecker;

    @Autowired
    public PanelWebSocketHandshake(PanelRequestOrigins origins,
                                   @Autowired(required = false) LoginAttemptService loginAttemptService) {
        this(origins, loginAttemptService == null ? null : loginAttemptService::assertAllowed);
    }

    /** 兼容既有单参构造（单元测试中不涉及 IP 封禁时使用） */
    public PanelWebSocketHandshake(PanelRequestOrigins origins) {
        this(origins, (Consumer<String>) null);
    }

    /** 包内测试构造：允许注入自定义 IP 封禁校验函数 */
    PanelWebSocketHandshake(PanelRequestOrigins origins, Consumer<String> ipBanChecker) {
        this.origins = origins;
        this.ipBanChecker = ipBanChecker;
    }

    void register(WebSocketHandlerRegistry registry, WebSocketHandler handler, String path) {
        // Spring's transport-only check cannot distinguish a trusted TLS terminator.
        // This interceptor performs the exact origin check before the upgrade.
        registry.addHandler(handler, path).addInterceptors(this).setAllowedOrigins("*");
    }

    @Override
    public boolean beforeHandshake(ServerHttpRequest request, ServerHttpResponse response,
                                   WebSocketHandler handler, Map<String, Object> attributes) {
        HttpServletRequest servletRequest = request instanceof ServletServerHttpRequest
                ? ((ServletServerHttpRequest) request).getServletRequest()
                : null;
        HttpServletResponse servletResponse = response instanceof ServletServerHttpResponse
                ? ((ServletServerHttpResponse) response).getServletResponse()
                : null;
        String path = request != null && request.getURI() != null ? request.getURI().getPath() : "unknown";
        String clientIp = servletRequest != null ? IpUtils.getClientIpAddress(servletRequest) : "unknown";

        // 1. 优先拦截已封禁 IP，防止被封禁来源继续探测或维持长连接
        if (ipBanChecker != null && servletRequest != null) {
            try {
                ipBanChecker.accept(clientIp);
            } catch (IpBannedException e) {
                log.warn("[WebSocketAuth] Rejected banned IP handshake: path={}, ip={}", path, clientIp);
                response.setStatusCode(HttpStatus.FORBIDDEN);
                return false;
            } catch (Exception e) {
                // 封禁校验异常时采取安全优先策略拒绝握手
                log.warn("[WebSocketAuth] IP ban check failed, rejecting handshake: path={}, ip={}, err={}",
                        path, clientIp, e.getClass().getSimpleName());
                response.setStatusCode(HttpStatus.FORBIDDEN);
                return false;
            }
        }

        // 2. 禁止在 URL query 中传递认证 Token，避免凭据泄露至代理日志与浏览器历史
        if (hasQueryTokenParameter(request)) {
            log.warn("[WebSocketAuth] Rejected query-string token handshake: path={}, ip={}", path, clientIp);
            response.setStatusCode(HttpStatus.UNAUTHORIZED);
            return false;
        }

        // 3. 校验 Sa-Token 登录态（确保请求上下文已绑定）
        String loginId;
        String tokenValue;
        RequestAttributes previousAttributes = RequestContextHolder.getRequestAttributes();
        boolean boundRequestContext = false;
        if (previousAttributes == null && servletRequest != null) {
            RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(servletRequest, servletResponse));
            boundRequestContext = true;
        }
        try {
            StpUtil.checkLogin();
            loginId = StpUtil.getLoginIdAsString();
            tokenValue = StpUtil.getTokenValue();
            if (loginId == null || loginId.trim().isEmpty()
                    || tokenValue == null || tokenValue.trim().isEmpty()) {
                response.setStatusCode(HttpStatus.UNAUTHORIZED);
                return false;
            }
        } catch (NotLoginException e) {
            response.setStatusCode(HttpStatus.UNAUTHORIZED);
            return false;
        } catch (Exception e) {
            log.warn("[WebSocketAuth] Session check failed: path={}, ip={}, err={}",
                    path, clientIp, e.getClass().getSimpleName());
            response.setStatusCode(HttpStatus.UNAUTHORIZED);
            return false;
        } finally {
            if (boundRequestContext) {
                RequestContextHolder.resetRequestAttributes();
            }
        }

        // 4. 校验精确同源/可信 Origin，防御 CSWSH
        if (servletRequest == null || !origins.allows(servletRequest)) {
            response.setStatusCode(HttpStatus.FORBIDDEN);
            return false;
        }

        if (attributes != null) {
            attributes.put(SESSION_TOKEN, tokenValue);
            attributes.put(ATTR_LOGIN_ID, loginId);
            attributes.put(ATTR_TOKEN_VALUE, tokenValue);
        }
        return true;
    }

    @Override
    public void afterHandshake(ServerHttpRequest request, ServerHttpResponse response,
                               WebSocketHandler handler, Exception exception) {
    }

    static boolean hasQueryTokenParameter(ServerHttpRequest request) {
        if (request == null || request.getURI() == null) {
            return false;
        }
        String query = request.getURI().getRawQuery();
        if (query == null || query.isEmpty()) {
            return false;
        }
        String tokenName = "satoken";
        try {
            if (SaManager.getConfig() != null && SaManager.getConfig().getTokenName() != null
                    && !SaManager.getConfig().getTokenName().trim().isEmpty()) {
                tokenName = SaManager.getConfig().getTokenName().trim();
            }
        } catch (Exception ignored) {
            // 单元测试环境未初始化 SaManager 时回退默认 token 名
        }
        for (String pair : query.split("&")) {
            int eq = pair.indexOf('=');
            String key = eq >= 0 ? pair.substring(0, eq) : pair;
            if (tokenName.equalsIgnoreCase(key) || "satoken".equalsIgnoreCase(key)) {
                return true;
            }
        }
        return false;
    }

    public static String sessionToken(WebSocketSession session) {
        Object token = session.getAttributes().get(SESSION_TOKEN);
        if (token instanceof String) {
            return (String) token;
        }
        Object attr = session.getAttributes().get(ATTR_TOKEN_VALUE);
        return attr instanceof String ? (String) attr : null;
    }

    public static boolean isSessionValid(WebSocketSession session) {
        String token = sessionToken(session);
        return token != null && StpUtil.getLoginIdByToken(token) != null
                && StpUtil.getStpLogic().getTokenActiveTimeoutByToken(token) != SaTokenDao.NOT_VALUE_EXPIRE;
    }
}

package com.nodewebzsz.ociserver.config.socket;

import cn.dev33.satoken.dao.SaTokenDao;
import cn.dev33.satoken.exception.NotLoginException;
import cn.dev33.satoken.stp.StpUtil;
import com.nodewebzsz.ociserver.config.security.PanelRequestOrigins;
import org.springframework.http.HttpStatus;
import org.springframework.http.server.ServerHttpRequest;
import org.springframework.http.server.ServerHttpResponse;
import org.springframework.http.server.ServletServerHttpRequest;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.WebSocketHandler;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;
import org.springframework.web.socket.server.HandshakeInterceptor;

import java.util.Map;

@Component
public final class PanelWebSocketHandshake implements HandshakeInterceptor {
    private static final String SESSION_TOKEN = PanelWebSocketHandshake.class.getName() + ".sessionToken";
    private final PanelRequestOrigins origins;

    public PanelWebSocketHandshake(PanelRequestOrigins origins) {
        this.origins = origins;
    }

    void register(WebSocketHandlerRegistry registry, WebSocketHandler handler, String path) {
        // Spring's transport-only check cannot distinguish a trusted TLS terminator.
        // This interceptor performs the exact origin check before the upgrade.
        registry.addHandler(handler, path).addInterceptors(this).setAllowedOrigins("*");
    }

    @Override
    public boolean beforeHandshake(ServerHttpRequest request, ServerHttpResponse response,
                                   WebSocketHandler handler, Map<String, Object> attributes) {
        try {
            StpUtil.checkLogin();
        } catch (NotLoginException e) {
            response.setStatusCode(HttpStatus.UNAUTHORIZED);
            return false;
        }
        if (!(request instanceof ServletServerHttpRequest)
                || !origins.allows(((ServletServerHttpRequest) request).getServletRequest())) {
            response.setStatusCode(HttpStatus.FORBIDDEN);
            return false;
        }
        attributes.put(SESSION_TOKEN, StpUtil.getTokenValue());
        return true;
    }

    @Override
    public void afterHandshake(ServerHttpRequest request, ServerHttpResponse response,
                               WebSocketHandler handler, Exception exception) {
    }

    public static String sessionToken(WebSocketSession session) {
        return (String) session.getAttributes().get(SESSION_TOKEN);
    }

    public static boolean isSessionValid(WebSocketSession session) {
        String token = sessionToken(session);
        return token != null && StpUtil.getLoginIdByToken(token) != null
                && StpUtil.getStpLogic().getTokenActiveTimeoutByToken(token) != SaTokenDao.NOT_VALUE_EXPIRE;
    }
}

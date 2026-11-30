package com.nodewebzsz.ociserver.config.socket;

import cn.dev33.satoken.SaManager;
import cn.dev33.satoken.context.SaTokenContext;
import cn.dev33.satoken.spring.SaTokenContextForSpring;
import cn.dev33.satoken.stp.StpUtil;
import com.nodewebzsz.ociserver.config.exception.IpBannedException;
import com.nodewebzsz.ociserver.config.security.ClientIpResolver;
import com.nodewebzsz.ociserver.config.security.PanelRequestOrigins;
import com.nodewebzsz.ociserver.config.socker.AiChatWebSocketHandler;
import com.nodewebzsz.ociserver.config.socker.ConsoleWebSocketHandler;
import com.nodewebzsz.ociserver.config.socker.LogWebSocketHandler;
import com.nodewebzsz.ociserver.config.socker.MonitorWebSocketHandler;
import com.nodewebzsz.ociserver.config.socker.RescueWebSocketHandler;
import com.nodewebzsz.ociserver.config.socker.SshWebSocketHandler;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.http.server.ServletServerHttpRequest;
import org.springframework.http.server.ServletServerHttpResponse;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;
import org.springframework.web.context.support.StaticWebApplicationContext;
import org.springframework.web.servlet.handler.AbstractUrlHandlerMapping;
import org.springframework.web.socket.config.annotation.ServletWebSocketHandlerRegistry;
import org.springframework.web.socket.server.HandshakeInterceptor;
import org.springframework.web.socket.server.support.WebSocketHttpRequestHandler;

import javax.servlet.http.Cookie;
import java.util.HashMap;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;

class PanelWebSocketHandshakeTest {
    private SaTokenContext previousContext;
    private PanelWebSocketHandshake guard;
    private AbstractUrlHandlerMapping mapping;
    private StaticWebApplicationContext context;
    private String token;

    @BeforeEach
    void setUp() {
        previousContext = SaManager.getSaTokenContext();
        SaManager.setSaTokenContext(new SaTokenContextForSpring());
        bind(new MockHttpServletRequest(), new MockHttpServletResponse());
        StpUtil.login("handshake-test");
        token = StpUtil.getTokenValue();

        guard = new PanelWebSocketHandshake(new PanelRequestOrigins(new ClientIpResolver(""), ""));
        ServletWebSocketHandlerRegistry registry = new ServletWebSocketHandlerRegistry();
        new AiChatWebSocketConfig(mock(AiChatWebSocketHandler.class), guard).registerWebSocketHandlers(registry);
        new ConsoleWebSocketConfig(mock(ConsoleWebSocketHandler.class), guard).registerWebSocketHandlers(registry);
        new LogWebSocketConfig(mock(LogWebSocketHandler.class), guard).registerWebSocketHandlers(registry);
        new MonitorWebSocketConfig(mock(MonitorWebSocketHandler.class), guard).registerWebSocketHandlers(registry);
        new RescueWebSocketConfig(mock(RescueWebSocketHandler.class), guard).registerWebSocketHandlers(registry);
        new SshWebSocketConfig(mock(SshWebSocketHandler.class), guard).registerWebSocketHandlers(registry);
        mapping = (AbstractUrlHandlerMapping) registry.getHandlerMapping();
        context = new StaticWebApplicationContext();
        context.refresh();
        mapping.setApplicationContext(context);
    }

    @AfterEach
    void restoreSaTokenContext() {
        if (token != null) {
            StpUtil.getStpLogic().logoutByTokenValue(token);
        }
        RequestContextHolder.resetRequestAttributes();
        SaManager.setSaTokenContext(previousContext);
        if (context != null) {
            context.close();
        }
    }

    @ParameterizedTest
    @ValueSource(strings = {"/ws/aiChat", "/ws/console", "/log/ws", "/ws/monitor", "/ws/rescue", "/ws/ssh"})
    void appliesSessionAndOriginChecksToEveryRegisteredEndpoint(String path) throws Exception {
        WebSocketHttpRequestHandler endpoint = (WebSocketHttpRequestHandler) mapping.getHandlerMap().get(path);
        HandshakeInterceptor interceptor = endpoint.getHandshakeInterceptors().get(0);
        assertSame(guard, interceptor);
        assertFalse(handshake(endpoint, interceptor, path, null, null, 401));
        assertFalse(handshake(endpoint, interceptor, path, token, "http://other.example", 403));
        assertTrue(handshake(endpoint, interceptor, path, token, "http://panel.example:9857", 200));
        assertTrue(handshake(endpoint, interceptor, path, token, null, 200));
        StpUtil.getStpLogic().logoutByTokenValue(token);
        assertFalse(handshake(endpoint, interceptor, path, token, null, 401));
    }

    @Test
    void rejectsBannedIpBeforeSessionValidation() {
        PanelWebSocketHandshake bannedGuard = new PanelWebSocketHandshake(
                new PanelRequestOrigins(new ClientIpResolver(""), ""),
                ip -> {
                    throw new IpBannedException("IP banned");
                });
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/ws/ssh");
        request.setRemoteAddr("203.0.113.9");
        request.addHeader("Host", "panel.example:9857");
        request.setCookies(new Cookie(SaManager.getConfig().getTokenName(), token));
        MockHttpServletResponse response = new MockHttpServletResponse();
        bind(request, response);

        boolean upgraded = bannedGuard.beforeHandshake(
                new ServletServerHttpRequest(request),
                new ServletServerHttpResponse(response),
                mock(SshWebSocketHandler.class),
                new HashMap<>());

        assertFalse(upgraded);
        assertEquals(403, response.getStatus());
    }

    @Test
    void rejectsQueryStringTokenAndPopulatesSessionAttributesOnValidHandshake() {
        MockHttpServletRequest queryReq = new MockHttpServletRequest("GET", "/ws/monitor");
        queryReq.setQueryString("satoken=" + token);
        queryReq.addHeader("Host", "panel.example:9857");
        queryReq.setCookies(new Cookie(SaManager.getConfig().getTokenName(), token));
        MockHttpServletResponse queryResp = new MockHttpServletResponse();
        bind(queryReq, queryResp);

        assertFalse(guard.beforeHandshake(
                new ServletServerHttpRequest(queryReq),
                new ServletServerHttpResponse(queryResp),
                mock(MonitorWebSocketHandler.class),
                new HashMap<>()));
        assertEquals(401, queryResp.getStatus());

        MockHttpServletRequest okReq = new MockHttpServletRequest("GET", "/ws/monitor");
        okReq.addHeader("Host", "panel.example:9857");
        okReq.setCookies(new Cookie(SaManager.getConfig().getTokenName(), token));
        MockHttpServletResponse okResp = new MockHttpServletResponse();
        bind(okReq, okResp);
        HashMap<String, Object> attrs = new HashMap<>();

        assertTrue(guard.beforeHandshake(
                new ServletServerHttpRequest(okReq),
                new ServletServerHttpResponse(okResp),
                mock(MonitorWebSocketHandler.class),
                attrs));
        assertEquals("handshake-test", attrs.get(PanelWebSocketHandshake.ATTR_LOGIN_ID));
        assertEquals(token, attrs.get(PanelWebSocketHandshake.ATTR_TOKEN_VALUE));
    }

    private static void bind(MockHttpServletRequest request, MockHttpServletResponse response) {
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(request, response));
    }

    private boolean handshake(WebSocketHttpRequestHandler endpoint, HandshakeInterceptor guard,
                              String path, String session, String origin, int status) throws Exception {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", path);
        request.addHeader("Host", "panel.example:9857");
        if (origin != null) {
            request.addHeader("Origin", origin);
        }
        if (session != null) {
            request.setCookies(new Cookie(SaManager.getConfig().getTokenName(), session));
        }
        MockHttpServletResponse response = new MockHttpServletResponse();
        bind(request, response);
        boolean upgraded = guard.beforeHandshake(new ServletServerHttpRequest(request),
                new ServletServerHttpResponse(response), endpoint.getWebSocketHandler(), new HashMap<>());
        assertEquals(status, response.getStatus());
        return upgraded;
    }
}

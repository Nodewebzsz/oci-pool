package com.nodewebzsz.ociserver.config;

import com.nodewebzsz.ociserver.config.security.ClientIpResolver;
import com.nodewebzsz.ociserver.config.security.PanelRequestOrigins;
import com.nodewebzsz.ociserver.controller.LoginController;
import com.nodewebzsz.ociserver.controller.OpenBootController;
import com.nodewebzsz.ociserver.controller.dashboard.DashBoardController;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.servlet.HandlerExecutionChain;
import org.springframework.web.servlet.HandlerInterceptor;
import org.springframework.web.servlet.mvc.method.annotation.RequestMappingHandlerMapping;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;

class PanelCorsTest {

    @Test
    void doesNotAllowCredentialsFromArbitraryCrossOriginSitesByDefault() throws Exception {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/api/userInfo");
        request.addHeader("Origin", "https://untrusted.example");
        MockHttpServletResponse response = new MockHttpServletResponse();
        MockFilterChain chain = new MockFilterChain();

        config("").corsFilter().doFilter(request, response, chain);

        assertNotNull(chain.getRequest());
        assertNull(response.getHeader("Access-Control-Allow-Origin"));
        assertNull(response.getHeader("Access-Control-Allow-Credentials"));
    }

    @Test
    void allowsOnlyTheExplicitOriginAndApiPath() throws Exception {
        MetricsConfig config = config("https://panel.example");
        MockHttpServletRequest request = new MockHttpServletRequest("OPTIONS", "/api/userInfo");
        request.addHeader("Origin", "https://panel.example");
        request.addHeader("Access-Control-Request-Method", "GET");
        MockHttpServletResponse response = new MockHttpServletResponse();
        config.corsFilter().doFilter(request, response, new MockFilterChain());
        assertEquals("https://panel.example", response.getHeader("Access-Control-Allow-Origin"));
        assertEquals("true", response.getHeader("Access-Control-Allow-Credentials"));

        MockHttpServletRequest otherPath = new MockHttpServletRequest("GET", "/tenants/export");
        otherPath.addHeader("Origin", "https://panel.example");
        MockHttpServletResponse otherResponse = new MockHttpServletResponse();
        config.corsFilter().doFilter(otherPath, otherResponse, new MockFilterChain());
        assertNull(otherResponse.getHeader("Access-Control-Allow-Origin"));
    }

    @Test
    void allowsSameOriginRequestsBehindTrustedHttpsReverseProxy() throws Exception {
        MetricsConfig config = config("127.0.0.1", "https://other.example");

        // 受信任反代卸载 HTTPS 后转发至 HTTP：同源非预检请求应正常放行，且不返回 ACAO
        MockHttpServletRequest trustedRequest = new MockHttpServletRequest("POST", "/api/userInfo");
        trustedRequest.setScheme("http");
        trustedRequest.setRemoteAddr("127.0.0.1");
        trustedRequest.addHeader("Host", "panel.example");
        trustedRequest.addHeader("Origin", "https://panel.example");
        trustedRequest.addHeader("X-Forwarded-Proto", "https");
        MockHttpServletResponse trustedResponse = new MockHttpServletResponse();
        MockFilterChain trustedChain = new MockFilterChain();
        config.corsFilter().doFilter(trustedRequest, trustedResponse, trustedChain);
        assertEquals(200, trustedResponse.getStatus());
        assertNotNull(trustedChain.getRequest());
        assertNull(trustedResponse.getHeader("Access-Control-Allow-Origin"));

        // 非受信任来源伪造 X-Forwarded-Proto：不得放行，必须被 CORS 拦截为 403
        MockHttpServletRequest untrustedPeerRequest = new MockHttpServletRequest("POST", "/api/userInfo");
        untrustedPeerRequest.setScheme("http");
        untrustedPeerRequest.setRemoteAddr("192.0.2.2");
        untrustedPeerRequest.addHeader("Host", "panel.example");
        untrustedPeerRequest.addHeader("Origin", "https://panel.example");
        untrustedPeerRequest.addHeader("X-Forwarded-Proto", "https");
        MockHttpServletResponse untrustedPeerResponse = new MockHttpServletResponse();
        MockFilterChain untrustedPeerChain = new MockFilterChain();
        config.corsFilter().doFilter(untrustedPeerRequest, untrustedPeerResponse, untrustedPeerChain);
        assertEquals(403, untrustedPeerResponse.getStatus());
        assertNull(untrustedPeerChain.getRequest());

        // 真正跨域的未授权来源：即使来自受信任反代也必须拦截为 403
        MockHttpServletRequest evilOriginRequest = new MockHttpServletRequest("POST", "/api/userInfo");
        evilOriginRequest.setScheme("http");
        evilOriginRequest.setRemoteAddr("127.0.0.1");
        evilOriginRequest.addHeader("Host", "panel.example");
        evilOriginRequest.addHeader("Origin", "https://evil.example");
        evilOriginRequest.addHeader("X-Forwarded-Proto", "https");
        MockHttpServletResponse evilOriginResponse = new MockHttpServletResponse();
        MockFilterChain evilOriginChain = new MockFilterChain();
        config.corsFilter().doFilter(evilOriginRequest, evilOriginResponse, evilOriginChain);
        assertEquals(403, evilOriginResponse.getStatus());
        assertNull(evilOriginChain.getRequest());

        // 显式配置的外部合法跨域来源：仍走标准 CORS 流程并输出 ACAO 与 ACAC
        MockHttpServletRequest allowedCrossOriginRequest = new MockHttpServletRequest("GET", "/api/userInfo");
        allowedCrossOriginRequest.setScheme("http");
        allowedCrossOriginRequest.setRemoteAddr("127.0.0.1");
        allowedCrossOriginRequest.addHeader("Host", "panel.example");
        allowedCrossOriginRequest.addHeader("Origin", "https://other.example");
        allowedCrossOriginRequest.addHeader("X-Forwarded-Proto", "https");
        MockHttpServletResponse allowedCrossOriginResponse = new MockHttpServletResponse();
        MockFilterChain allowedCrossOriginChain = new MockFilterChain();
        config.corsFilter().doFilter(allowedCrossOriginRequest, allowedCrossOriginResponse, allowedCrossOriginChain);
        assertEquals(200, allowedCrossOriginResponse.getStatus());
        assertNotNull(allowedCrossOriginChain.getRequest());
        assertEquals("https://other.example", allowedCrossOriginResponse.getHeader("Access-Control-Allow-Origin"));
        assertEquals("true", allowedCrossOriginResponse.getHeader("Access-Control-Allow-Credentials"));
    }

    @Test
    void controllerMappingsDoNotGrantTheirOwnCrossOriginAccess() throws Exception {
        MockMvc mvc = MockMvcBuilders.standaloneSetup(
                new LoginController(), new OpenBootController(), new DashBoardController()).build();
        RequestMappingHandlerMapping mapping = mvc.getDispatcherServlet().getWebApplicationContext()
                .getBean(RequestMappingHandlerMapping.class);
        for (String path : new String[]{"/perform_login", "/boot/batchStart", "/boot/engine/pause"}) {
            MockHttpServletRequest request = new MockHttpServletRequest("POST", path);
            request.addHeader("Origin", "https://untrusted.example");
            MockHttpServletResponse response = new MockHttpServletResponse();
            HandlerExecutionChain chain = mapping.getHandler(request);
            assertNotNull(chain);
            for (HandlerInterceptor interceptor : chain.getInterceptorList()) {
                interceptor.preHandle(request, response, chain.getHandler());
            }
            assertNull(response.getHeader("Access-Control-Allow-Origin"), path);
        }
    }

    private MetricsConfig config(String origins) {
        return config("", origins);
    }

    private MetricsConfig config(String trustedProxies, String origins) {
        return new MetricsConfig(new PanelRequestOrigins(new ClientIpResolver(trustedProxies), origins));
    }
}

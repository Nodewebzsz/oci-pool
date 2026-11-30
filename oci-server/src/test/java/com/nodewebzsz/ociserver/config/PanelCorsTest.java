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
        return new MetricsConfig(new PanelRequestOrigins(new ClientIpResolver(""), origins));
    }
}

package com.nodewebzsz.ociserver.config.security;

import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class PanelRequestOriginsTest {
    private final PanelRequestOrigins origins = new PanelRequestOrigins(
            new ClientIpResolver("127.0.0.1"), "https://panel.example, http://[::1]:19857");

    @Test
    void appliesExactSchemeHostAndPort() {
        assertTrue(origins.allows(request("http://local.example:9857", "local.example:9857", "192.0.2.2")));
        assertFalse(origins.allows(request("https://local.example:9857", "local.example:9857", "192.0.2.2")));
        assertFalse(origins.allows(request("http://local.example", "local.example:9857", "192.0.2.2")));
        assertTrue(origins.allows(request("https://panel.example:443", "nginx", "192.0.2.2")));
        assertTrue(origins.allows(request("http://[::1]:19857", "nginx", "192.0.2.2")));
    }

    @Test
    void onlyUsesExternalProtocolFromASingleTrustedProxyHeader() {
        MockHttpServletRequest request = request("https://custom.example", "custom.example", "192.0.2.2");
        request.addHeader("X-Forwarded-Proto", "https");
        assertFalse(origins.allows(request));
        request.setRemoteAddr("127.0.0.1");
        assertTrue(origins.allows(request));
        request.addHeader("X-Forwarded-Proto", "http");
        assertFalse(origins.allows(request));
    }

    @Test
    void rejectsInvalidAndMultipleOrigins() {
        assertFalse(origins.allows(request("null", "local.example", "192.0.2.2")));
        assertFalse(origins.allows(request("https://panel.example/path", "local.example", "192.0.2.2")));
        MockHttpServletRequest request = request("https://panel.example", "local.example", "192.0.2.2");
        request.addHeader("Origin", "https://another.example");
        assertFalse(origins.allows(request));
        assertThrows(IllegalArgumentException.class,
                () -> new PanelRequestOrigins(new ClientIpResolver(""), "https://*.example"));
    }

    private MockHttpServletRequest request(String origin, String host, String peer) {
        MockHttpServletRequest request = new MockHttpServletRequest();
        request.addHeader("Host", host);
        request.addHeader("Origin", origin);
        request.setRemoteAddr(peer);
        return request;
    }
}

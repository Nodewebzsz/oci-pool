package com.nodewebzsz.ociserver.config.security;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.nodewebzsz.ociserver.service.SystemKVStoreService;
import org.apache.catalina.Valve;
import org.apache.catalina.connector.Request;
import org.apache.catalina.connector.Response;
import org.apache.coyote.ActionCode;
import org.junit.jupiter.api.Test;

import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class IpWhitelistServiceTest {

    private static class InMemoryKvStore implements SystemKVStoreService {
        private final Map<String, String> store = new HashMap<>();

        @Override
        public void saveOrUpdate(String key, String value, String remark) {
            store.put(key, value);
        }

        @Override
        public String getValue(String key) {
            return store.get(key);
        }

        @Override
        public <T> T getValueAsObject(String key, Class<T> clazz) {
            return null;
        }

        @Override
        public boolean isToday(String key) {
            return false;
        }
    }

    @Test
    void preventsSelfLockoutAndMatchesIpv4AndIpv6Cidr() {
        InMemoryKvStore kv = new InMemoryKvStore();
        IpWhitelistService service = new IpWhitelistService(kv, new ObjectMapper(), false);

        // 当前客户端 IP 不在白名单中时禁止开启
        IllegalArgumentException lockout = assertThrows(IllegalArgumentException.class, () ->
                service.saveConfig(true, true, Collections.singletonList(
                        IpWhitelistService.WhitelistEntry.builder().cidr("198.51.100.0/24").remark("office").build()
                ), "203.0.113.9"));
        assertTrue(lockout.getMessage().contains("不在白名单放行范围内"));
        assertFalse(service.isEnabled());

        // 添加当前网段与 IPv6 网段后允许开启
        service.saveConfig(true, true, Arrays.asList(
                IpWhitelistService.WhitelistEntry.builder().cidr("203.0.113.0/24").remark("home").build(),
                IpWhitelistService.WhitelistEntry.builder().cidr("2001:db8:abcd::/48").remark("v6").build()
        ), "203.0.113.9");

        assertTrue(service.isEnabled());
        assertTrue(service.isRequestAllowed("203.0.113.9"));
        assertTrue(service.isRequestAllowed("203.0.113.250"));
        assertTrue(service.isRequestAllowed("::ffff:203.0.113.42"));
        assertTrue(service.isRequestAllowed("2001:db8:abcd::1"));
        assertTrue(service.isRequestAllowed("127.0.0.1"));
        assertTrue(service.isRequestAllowed("::1"));

        assertFalse(service.isRequestAllowed("198.51.100.1"));
        assertFalse(service.isRequestAllowed("2001:db8:ffff::1"));

        // 重载后持久化配置仍然生效
        IpWhitelistService reloaded = new IpWhitelistService(kv, new ObjectMapper(), false);
        reloaded.loadFromStore();
        assertTrue(reloaded.isEnabled());
        assertTrue(reloaded.isRequestAllowed("203.0.113.9"));
        assertFalse(reloaded.isRequestAllowed("198.51.100.1"));
    }

    @Test
    void emergencyBypassAllowsAllRequests() {
        IpWhitelistService service = new IpWhitelistService(new InMemoryKvStore(), new ObjectMapper(), true);
        service.saveConfig(true, false, Collections.singletonList(
                IpWhitelistService.WhitelistEntry.builder().cidr("203.0.113.10").build()
        ), "198.51.100.55");
        assertFalse(service.isEnabled());
        assertTrue(service.isEmergencyBypassed());
        assertTrue(service.isRequestAllowed("198.51.100.55"));
    }

    @Test
    void stealthValveClosesConnectionForNonWhitelistedIpAndPassesWhitelisted() throws Exception {
        IpWhitelistService service = new IpWhitelistService(new InMemoryKvStore(), new ObjectMapper(), false);
        service.saveConfig(true, true, Collections.singletonList(
                IpWhitelistService.WhitelistEntry.builder().cidr("203.0.113.10").build()
        ), "203.0.113.10");

        ClientIpResolver resolver = new ClientIpResolver("");
        final java.util.concurrent.atomic.AtomicBoolean stealthClosed = new java.util.concurrent.atomic.AtomicBoolean(false);
        IpWhitelistStealthValve valve = new IpWhitelistStealthValve(service, resolver) {
            @Override
            void closeConnectionStealthily(Request request, Response response) {
                stealthClosed.set(true);
                super.closeConnectionStealthily(request, response);
            }
        };
        Valve next = mock(Valve.class);
        valve.setNext(next);

        // 非白名单请求：直接触发隐身关闭且不调用下游
        Request blockedReq = mock(Request.class);
        Response blockedResp = mock(Response.class);
        when(blockedReq.getRemoteAddr()).thenReturn("198.51.100.77");
        when(blockedReq.getMethod()).thenReturn("GET");
        when(blockedReq.getRequestURI()).thenReturn("/login");
        when(blockedReq.getCoyoteRequest()).thenReturn(null);

        valve.invoke(blockedReq, blockedResp);
        assertTrue(stealthClosed.get(), "非白名单来源必须触发隐身断连");
        verify(blockedResp, times(1)).setHeader("Connection", "close");
        verify(blockedResp, times(1)).setStatus(444);
        verify(next, never()).invoke(blockedReq, blockedResp);
        assertEquals(1L, service.getView("203.0.113.10").getBlockedTotal());

        // 白名单请求：放行到下游 Valve
        Request allowedReq = mock(Request.class);
        Response allowedResp = mock(Response.class);
        when(allowedReq.getRemoteAddr()).thenReturn("203.0.113.10");

        valve.invoke(allowedReq, allowedResp);
        verify(next, times(1)).invoke(allowedReq, allowedResp);
    }
}

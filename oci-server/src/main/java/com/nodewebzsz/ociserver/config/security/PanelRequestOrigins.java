package com.nodewebzsz.ociserver.config.security;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import javax.servlet.http.HttpServletRequest;
import java.net.URI;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Enumeration;
import java.util.List;
import java.util.Locale;

@Component
public final class PanelRequestOrigins {
    private final ClientIpResolver clientIps;
    private final List<String> configuredOrigins;

    public PanelRequestOrigins(ClientIpResolver clientIps,
                               @Value("${panel.allowed-origins:}") String configuredOrigins) {
        this.clientIps = clientIps;
        List<String> origins = new ArrayList<>();
        if (!configuredOrigins.trim().isEmpty()) {
            for (String entry : configuredOrigins.split(",", -1)) {
                String origin = normalize(entry.trim());
                if (origin == null) {
                    throw new IllegalArgumentException("panel.allowed-origins must contain exact HTTP(S) origins");
                }
                origins.add(origin);
            }
        }
        this.configuredOrigins = Collections.unmodifiableList(origins);
    }

    public List<String> configuredOrigins() {
        return configuredOrigins;
    }

    public boolean allows(HttpServletRequest request) {
        String header = singleHeader(request, "Origin");
        if (header == null) {
            return true; // Native clients still have to authenticate.
        }
        String origin = normalize(header);
        if (origin == null) {
            return false;
        }
        return configuredOrigins.contains(origin) || matchesSameOrigin(request, origin);
    }

    /**
     * 判断请求是否携带与当前站点一致的同源 Origin（受信任反代链路下按 X-Forwarded-Proto 还原外部协议）
     * @param request HTTP 请求
     * @return 是否为携带 Origin 的同源请求
     */
    public boolean isSameOrigin(HttpServletRequest request) {
        String header = singleHeader(request, "Origin");
        if (header == null) {
            return false;
        }
        String origin = normalize(header);
        return origin != null && matchesSameOrigin(request, origin);
    }

    private boolean matchesSameOrigin(HttpServletRequest request, String normalizedOrigin) {
        String host = singleHeader(request, "Host");
        if (host == null) {
            return false;
        }
        String scheme = request.getScheme();
        if (clientIps.isTrustedPeer(request)) {
            String proto = singleHeader(request, "X-Forwarded-Proto");
            if (proto != null) {
                scheme = proto;
            }
        }
        return normalizedOrigin.equals(normalize(scheme + "://" + host));
    }

    private static String singleHeader(HttpServletRequest request, String name) {
        Enumeration<String> headers = request.getHeaders(name);
        if (headers == null || !headers.hasMoreElements()) {
            return null;
        }
        String header = headers.nextElement();
        return headers.hasMoreElements() ? "" : header;
    }

    private static String normalize(String value) {
        if (value.isEmpty() || value.length() > 1024) {
            return null;
        }
        try {
            URI uri = URI.create(value);
            String scheme = uri.getScheme();
            String host = uri.getHost();
            int port = uri.getPort();
            if (host == null || uri.getRawUserInfo() != null || uri.getRawQuery() != null
                    || uri.getRawFragment() != null || !"".equals(uri.getRawPath())
                    || port == 0 || port > 65535
                    || !("http".equalsIgnoreCase(scheme) || "https".equalsIgnoreCase(scheme))) {
                return null;
            }
            scheme = scheme.toLowerCase(Locale.ROOT);
            int defaultPort = "https".equals(scheme) ? 443 : 80;
            return scheme + "://" + host.toLowerCase(Locale.ROOT)
                    + (port == -1 || port == defaultPort ? "" : ":" + port);
        } catch (IllegalArgumentException e) {
            return null;
        }
    }
}

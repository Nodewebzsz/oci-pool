package com.nodewebzsz.ociserver.config;

import com.nodewebzsz.ociserver.config.security.PanelRequestOrigins;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.CorsUtils;
import org.springframework.web.cors.DefaultCorsProcessor;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;
import org.springframework.web.filter.CorsFilter;

import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.Arrays;

/**
 * @author nodewebzsz
 * @date 2024:11:16日 23:27
 */
@Configuration
public class MetricsConfig {
    private final PanelRequestOrigins origins;

    public MetricsConfig(PanelRequestOrigins origins) {
        this.origins = origins;
    }

    @Bean
    public CorsFilter corsFilter() {
        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        if (!origins.configuredOrigins().isEmpty()) {
            CorsConfiguration config = new CorsConfiguration();
            config.setAllowedOrigins(origins.configuredOrigins());
            config.setAllowCredentials(true);
            config.setAllowedMethods(Arrays.asList("GET", "HEAD", "POST", "PUT", "PATCH", "DELETE"));
            config.setAllowedHeaders(Arrays.asList("Accept", "Authorization", "Content-Type", "X-Requested-With", "satoken"));
            source.registerCorsConfiguration("/api/**", config);
        }
        CorsFilter filter = new CorsFilter(source);
        // NOTE: server.forward-headers-strategy=none 时，受信任 HTTPS 反代转发至内部 HTTP 会导致
        // DefaultCorsProcessor 将同源 POST 等请求误判为跨域；复用 PanelRequestOrigins 校验同源后放行且不输出 ACAO
        filter.setCorsProcessor(new DefaultCorsProcessor() {
            @Override
            public boolean processRequest(CorsConfiguration config,
                                          HttpServletRequest request,
                                          HttpServletResponse response) throws IOException {
                if (!CorsUtils.isPreFlightRequest(request) && origins.isSameOrigin(request)) {
                    return true;
                }
                return super.processRequest(config, request, response);
            }
        });
        return filter;
    }
}

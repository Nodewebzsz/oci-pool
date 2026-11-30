package com.nodewebzsz.ociserver.config;

import com.nodewebzsz.ociserver.config.security.PanelRequestOrigins;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;
import org.springframework.web.filter.CorsFilter;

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
        return new CorsFilter(source);
    }
}

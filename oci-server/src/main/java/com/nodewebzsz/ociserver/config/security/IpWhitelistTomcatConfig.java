package com.nodewebzsz.ociserver.config.security;

import org.springframework.boot.web.embedded.tomcat.TomcatServletWebServerFactory;
import org.springframework.boot.web.server.WebServerFactoryCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * 将隐身 IP 白名单阀门注册到 Tomcat Engine Pipeline 最外层
 */
@Configuration
public class IpWhitelistTomcatConfig {

    @Bean
    public WebServerFactoryCustomizer<TomcatServletWebServerFactory> ipWhitelistStealthValveCustomizer(
            IpWhitelistService whitelistService,
            ClientIpResolver clientIpResolver) {
        return factory -> factory.addEngineValves(new IpWhitelistStealthValve(whitelistService, clientIpResolver));
    }
}

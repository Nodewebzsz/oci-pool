package com.nodewebzsz.ociserver.config.socket;

import com.nodewebzsz.ociserver.config.socker.LogWebSocketHandler;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;

/**
 * @version 1.0.0
 * @ClassName LogWebSocketConfig
 * @Description TODO
 * @Author nodewebzsz
 * @Date 2024-11-18 09:18
 */
@Configuration
@EnableWebSocket
public class LogWebSocketConfig implements WebSocketConfigurer {

    private final LogWebSocketHandler logWebSocketHandler;
    private final PanelWebSocketHandshake handshake;

    public LogWebSocketConfig(@Qualifier("logWebSocketHandler") LogWebSocketHandler logWebSocketHandler,
                                  PanelWebSocketHandshake handshake) {
        this.logWebSocketHandler = logWebSocketHandler;
        this.handshake = handshake;
    }

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        handshake.register(registry, logWebSocketHandler, "/log/ws");
    }
}

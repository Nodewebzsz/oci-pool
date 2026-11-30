package com.nodewebzsz.ociserver.config.socket;

import com.nodewebzsz.ociserver.config.socker.ConsoleWebSocketHandler;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;

/**
 * Oracle Cloud 控制台连接 WebSocket 配置
 *
 * @author nodewebzsz
 * @date 2025-05-24
 */
@Configuration
@EnableWebSocket
public class ConsoleWebSocketConfig implements WebSocketConfigurer {

    private final ConsoleWebSocketHandler consoleWebSocketHandler;
    private final PanelWebSocketHandshake handshake;

    public ConsoleWebSocketConfig(@Qualifier("consoleWebSocketHandler") ConsoleWebSocketHandler consoleWebSocketHandler,
                                  PanelWebSocketHandshake handshake) {
        this.consoleWebSocketHandler = consoleWebSocketHandler;
        this.handshake = handshake;
    }

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        // 添加控制台 WebSocket处理器
        handshake.register(registry, consoleWebSocketHandler, "/ws/console");
    }
}

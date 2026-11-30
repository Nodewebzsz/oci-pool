package com.nodewebzsz.ociserver.config.socket;

import com.nodewebzsz.ociserver.config.socker.AiChatWebSocketHandler;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;

/**
 * AI对话WebSocket配置
 *
 * @author nodewebzsz
 * @date 2025-08-31
 */
@Configuration
@EnableWebSocket
public class AiChatWebSocketConfig implements WebSocketConfigurer {

    private final AiChatWebSocketHandler aiChatWebSocketHandler;
    private final PanelWebSocketHandshake handshake;

    public AiChatWebSocketConfig(@Qualifier("aiChatWebSocketHandler") AiChatWebSocketHandler aiChatWebSocketHandler,
                                  PanelWebSocketHandshake handshake) {
        this.aiChatWebSocketHandler = aiChatWebSocketHandler;
        this.handshake = handshake;
    }

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        handshake.register(registry, aiChatWebSocketHandler, "/ws/aiChat");
    }
}

package com.nodewebzsz.ociserver.config.socket;

import com.nodewebzsz.ociserver.config.socker.RescueWebSocketHandler;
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
public class RescueWebSocketConfig implements WebSocketConfigurer {

    private final RescueWebSocketHandler rescueWebSocketHandler;
    private final PanelWebSocketHandshake handshake;

    public RescueWebSocketConfig(@Qualifier("rescueWebSocketHandler") RescueWebSocketHandler rescueWebSocketHandler,
                                  PanelWebSocketHandshake handshake) {
        this.rescueWebSocketHandler = rescueWebSocketHandler;
        this.handshake = handshake;
    }

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {

        // 添加系统救援WebSocket处理器
        handshake.register(registry, rescueWebSocketHandler, "/ws/rescue");
    }
}

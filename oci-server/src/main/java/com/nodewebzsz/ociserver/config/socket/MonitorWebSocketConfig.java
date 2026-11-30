package com.nodewebzsz.ociserver.config.socket;

import com.nodewebzsz.ociserver.config.socker.MonitorWebSocketHandler;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;


/**
 * 监控模块 WebSocket配置
 *
 * @author nodewebzsz
 */
@Configuration
@EnableWebSocket
public class MonitorWebSocketConfig implements WebSocketConfigurer {

    private final MonitorWebSocketHandler monitorWebSocketHandler;
    private final PanelWebSocketHandshake handshake;

    public MonitorWebSocketConfig(MonitorWebSocketHandler monitorWebSocketHandler,
                                  PanelWebSocketHandshake handshake) {
        this.monitorWebSocketHandler = monitorWebSocketHandler;
        this.handshake = handshake;
    }

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        handshake.register(registry, monitorWebSocketHandler, "/ws/monitor");
    }
}

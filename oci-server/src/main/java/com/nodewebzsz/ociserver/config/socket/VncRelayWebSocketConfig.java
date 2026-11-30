package com.nodewebzsz.ociserver.config.socket;

import com.nodewebzsz.ociserver.config.security.PanelRequestOrigins;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpStatus;
import org.springframework.http.server.ServerHttpRequest;
import org.springframework.http.server.ServerHttpResponse;
import org.springframework.http.server.ServletServerHttpRequest;
import org.springframework.web.socket.WebSocketHandler;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;
import org.springframework.web.socket.server.HandshakeInterceptor;

import javax.servlet.http.HttpServletRequest;
import java.util.Map;
import java.util.regex.Pattern;

@Configuration
@EnableWebSocket
public class VncRelayWebSocketConfig implements WebSocketConfigurer {
    public static final String PATH = "/ws/vnc";
    static final String GRANT = VncRelayWebSocketConfig.class.getName() + ".grant";

    private final VncRelayWebSocket relay;
    private final TicketHandshake handshake;

    public VncRelayWebSocketConfig(VncRelayWebSocket relay, VncSessions sessions, PanelRequestOrigins origins) {
        this.relay = relay;
        this.handshake = new TicketHandshake(sessions, origins);
    }

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        // The ticket interceptor checks the panel origin, including explicitly allowed origins.
        registry.addHandler(relay, PATH).addInterceptors(handshake).setAllowedOriginPatterns("*");
    }

    static final class TicketHandshake implements HandshakeInterceptor {
        private static final Pattern TICKET_FORMAT = Pattern.compile("[A-Za-z0-9_-]{43}");
        private final VncSessions sessions;
        private final PanelRequestOrigins origins;

        TicketHandshake(VncSessions sessions, PanelRequestOrigins origins) {
            this.sessions = sessions;
            this.origins = origins;
        }

        @Override
        public boolean beforeHandshake(ServerHttpRequest request, ServerHttpResponse response,
                                       WebSocketHandler handler, Map<String, Object> attributes) {
            if (!(request instanceof ServletServerHttpRequest)) {
                response.setStatusCode(HttpStatus.UNAUTHORIZED);
                return false;
            }
            HttpServletRequest servlet = ((ServletServerHttpRequest) request).getServletRequest();
            if (!origins.allows(servlet)) {
                response.setStatusCode(HttpStatus.FORBIDDEN);
                return false;
            }
            String[] values = servlet.getParameterValues("ticket");
            VncSessions.Grant grant = values != null && values.length == 1 && TICKET_FORMAT.matcher(values[0]).matches()
                    ? sessions.redeem(values[0]) : null;
            if (grant == null) {
                response.setStatusCode(HttpStatus.UNAUTHORIZED);
                return false;
            }
            attributes.put(GRANT, grant);
            return true;
        }

        @Override
        public void afterHandshake(ServerHttpRequest request, ServerHttpResponse response,
                                   WebSocketHandler handler, Exception exception) {
        }
    }
}

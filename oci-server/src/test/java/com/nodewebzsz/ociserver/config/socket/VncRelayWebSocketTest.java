package com.nodewebzsz.ociserver.config.socket;

import com.nodewebzsz.ociserver.config.security.ClientIpResolver;
import com.nodewebzsz.ociserver.config.security.PanelRequestOrigins;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.server.ServletServerHttpRequest;
import org.springframework.http.server.ServletServerHttpResponse;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.util.concurrent.SettableListenableFuture;
import org.springframework.web.socket.BinaryMessage;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketHandler;
import org.springframework.web.socket.WebSocketHttpHeaders;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.client.WebSocketClient;

import java.net.URI;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class VncRelayWebSocketTest {
    private final VncSessions tickets = new VncSessions();
    private final WebSocketClient client = mock(WebSocketClient.class);
    private final VncRelayWebSocket relay = new VncRelayWebSocket(tickets, client);
    private final PanelRequestOrigins origins = new PanelRequestOrigins(new ClientIpResolver(""), "");
    private final VncRelayWebSocketConfig.TicketHandshake handshake =
            new VncRelayWebSocketConfig.TicketHandshake(tickets, origins);

    @Test
    void crossOriginAttemptDoesNotConsumeTicketAndReplayIsRejected() {
        String ticket = open();
        assertEquals(403, upgrade(new String[]{ticket}, "http://other.example", new HashMap<>()));
        Map<String, Object> attributes = new HashMap<>();
        assertEquals(200, upgrade(ticket, attributes));
        assertEquals(401, upgrade(ticket, new HashMap<>()));
    }

    @Test
    void duplicateTicketParametersAreRejectedBeforeUpgrade() {
        assertEquals(401, upgrade(new String[]{open(), "other"}, new HashMap<>()));
        verifyNoInteractions(client);
    }

    @Test
    void forwardsBothBinaryDirectionsAndClosesTheOtherSide() throws Exception {
        String ticket = open();
        Map<String, Object> attributes = new HashMap<>();
        assertEquals(200, upgrade(ticket, attributes));
        WebSocketSession browser = socket(attributes);
        WebSocketSession backend = socket(new HashMap<>());
        AtomicReference<WebSocketHandler> upstream = new AtomicReference<>();
        when(client.doHandshake(any(), any(WebSocketHttpHeaders.class), eq(URI.create("ws://127.0.0.1:12345/"))))
                .thenAnswer(invocation -> {
                    WebSocketHandler handler = invocation.getArgument(0);
                    upstream.set(handler);
                    handler.afterConnectionEstablished(backend);
                    SettableListenableFuture<WebSocketSession> completed = new SettableListenableFuture<>();
                    completed.set(backend);
                    return completed;
                });

        relay.afterConnectionEstablished(browser);
        BinaryMessage input = new BinaryMessage(new byte[]{1, 2});
        BinaryMessage frame = new BinaryMessage(new byte[]{3, 4});
        relay.handleMessage(browser, input);
        upstream.get().handleMessage(backend, frame);
        verify(backend).sendMessage(input);
        verify(browser).sendMessage(frame);

        relay.afterConnectionClosed(browser, CloseStatus.NORMAL);
        verify(backend).close(CloseStatus.NORMAL);
    }

    @Test
    void textFramesCloseTheDataEndpoint() throws Exception {
        WebSocketSession browser = socket(new HashMap<>());
        relay.handleMessage(browser, new TextMessage("text"));
        verify(browser).close(CloseStatus.NOT_ACCEPTABLE);
    }

    private String open() {
        tickets.open("control", "login", () -> true, () -> {});
        assertTrue(tickets.setTarget("control", 12345, () -> true));
        return tickets.issue("control");
    }

    private int upgrade(String ticket, Map<String, Object> attributes) {
        return upgrade(new String[]{ticket}, "http://panel.example:19857", attributes);
    }

    private int upgrade(String[] tickets, Map<String, Object> attributes) {
        return upgrade(tickets, "http://panel.example:19857", attributes);
    }

    private int upgrade(String[] tickets, String origin, Map<String, Object> attributes) {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/ws/vnc");
        request.addHeader(HttpHeaders.HOST, "panel.example:19857");
        request.addHeader(HttpHeaders.ORIGIN, origin);
        request.addParameter("ticket", tickets);
        MockHttpServletResponse response = new MockHttpServletResponse();
        boolean accepted = handshake.beforeHandshake(new ServletServerHttpRequest(request),
                new ServletServerHttpResponse(response), relay, attributes);
        if (accepted) {
            assertFalse(attributes.isEmpty());
        } else {
            assertNotEquals(HttpStatus.OK.value(), response.getStatus());
        }
        return response.getStatus();
    }

    private static WebSocketSession socket(Map<String, Object> attributes) {
        WebSocketSession socket = mock(WebSocketSession.class);
        when(socket.getAttributes()).thenReturn(attributes);
        when(socket.isOpen()).thenReturn(true);
        return socket;
    }
}

package com.nodewebzsz.ociserver.config.socket;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.BinaryMessage;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.SubProtocolCapable;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketHttpHeaders;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.adapter.NativeWebSocketSession;
import org.springframework.web.socket.client.WebSocketClient;
import org.springframework.web.socket.client.standard.StandardWebSocketClient;
import org.springframework.web.socket.handler.BinaryWebSocketHandler;
import org.springframework.web.socket.handler.ConcurrentWebSocketSessionDecorator;

import java.io.IOException;
import java.net.URI;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.TimeUnit;

@Component
public class VncRelayWebSocket extends BinaryWebSocketHandler implements SubProtocolCapable {
    private static final String LINK = VncRelayWebSocket.class.getName() + ".link";
    private static final List<String> PROTOCOLS = Collections.singletonList("binary");
    private static final int MAX_FRAME_BYTES = 1024 * 1024;
    private static final int MAX_PENDING_BYTES = 2 * MAX_FRAME_BYTES;
    private static final int SEND_TIMEOUT_MS = 5000;

    private final VncSessions sessions;
    private final WebSocketClient upstreamClient;

    @Autowired
    public VncRelayWebSocket(VncSessions sessions) {
        this(sessions, createUpstreamClient());
    }

    private static WebSocketClient createUpstreamClient() {
        StandardWebSocketClient client = new StandardWebSocketClient();
        client.setUserProperties(Collections.singletonMap("org.apache.tomcat.websocket.IO_TIMEOUT_MS", "5000"));
        return client;
    }

    VncRelayWebSocket(VncSessions sessions, WebSocketClient upstreamClient) {
        this.sessions = sessions;
        this.upstreamClient = upstreamClient;
    }

    @Override
    public List<String> getSubProtocols() {
        return PROTOCOLS;
    }

    @Override
    public void afterConnectionEstablished(WebSocketSession browser) {
        VncSessions.Grant grant = (VncSessions.Grant) browser.getAttributes().remove(VncRelayWebSocketConfig.GRANT);
        if (grant == null) {
            closeQuietly(browser, CloseStatus.POLICY_VIOLATION);
            return;
        }
        Link link = new Link(grant, bounded(browser));
        browser.getAttributes().put(LINK, link);
        if (!sessions.attach(grant, link.revoke)) {
            link.close(CloseStatus.POLICY_VIOLATION);
            return;
        }
        WebSocketHttpHeaders headers = new WebSocketHttpHeaders();
        headers.setSecWebSocketProtocol(PROTOCOLS);
        URI target = URI.create("ws://127.0.0.1:" + grant.port() + "/");
        try {
            upstreamClient.doHandshake(link.upstreamHandler(), headers, target).get(5, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            link.close(CloseStatus.SERVER_ERROR);
        } catch (Exception e) {
            link.close(CloseStatus.SERVER_ERROR);
        }
    }

    @Override
    protected void handleBinaryMessage(WebSocketSession browser, BinaryMessage message) {
        Link link = link(browser);
        if (link == null) {
            closeQuietly(browser, CloseStatus.POLICY_VIOLATION);
            return;
        }
        link.forward(link.upstream, message);
    }

    @Override
    protected void handleTextMessage(WebSocketSession browser, TextMessage message) {
        close(browser, CloseStatus.NOT_ACCEPTABLE);
    }

    @Override
    public void handleTransportError(WebSocketSession browser, Throwable exception) {
        close(browser, CloseStatus.SERVER_ERROR);
    }

    @Override
    public void afterConnectionClosed(WebSocketSession browser, CloseStatus status) {
        close(browser, CloseStatus.NORMAL);
    }

    private static Link link(WebSocketSession browser) {
        return (Link) browser.getAttributes().get(LINK);
    }

    private void close(WebSocketSession browser, CloseStatus status) {
        Link link = link(browser);
        if (link != null) {
            link.close(status);
        } else {
            closeQuietly(browser, status);
        }
    }

    private static WebSocketSession bounded(WebSocketSession session) {
        session.setBinaryMessageSizeLimit(MAX_FRAME_BYTES);
        session.setTextMessageSizeLimit(1024);
        if (session instanceof NativeWebSocketSession) {
            javax.websocket.Session nativeSession = ((NativeWebSocketSession) session).getNativeSession(javax.websocket.Session.class);
            if (nativeSession != null) {
                nativeSession.getUserProperties().put("org.apache.tomcat.websocket.BLOCKING_SEND_TIMEOUT", (long) SEND_TIMEOUT_MS);
            }
        }
        return new ConcurrentWebSocketSessionDecorator(session, SEND_TIMEOUT_MS, MAX_PENDING_BYTES);
    }

    private static void closeQuietly(WebSocketSession session, CloseStatus status) {
        if (session != null && session.isOpen()) {
            try {
                session.close(status);
            } catch (IOException | RuntimeException ignored) {
                // Closing the other socket still needs to proceed.
            }
        }
    }

    private final class Link {
        private final VncSessions.Grant grant;
        private final WebSocketSession browser;
        private final Runnable revoke = () -> close(CloseStatus.POLICY_VIOLATION);
        private volatile WebSocketSession upstream;
        private boolean closed;

        private Link(VncSessions.Grant grant, WebSocketSession browser) {
            this.grant = grant;
            this.browser = browser;
        }

        private BinaryWebSocketHandler upstreamHandler() {
            return new BinaryWebSocketHandler() {
                @Override
                public void afterConnectionEstablished(WebSocketSession session) {
                    attachUpstream(bounded(session));
                }

                @Override
                protected void handleBinaryMessage(WebSocketSession session, BinaryMessage message) {
                    forward(browser, message);
                }

                @Override
                protected void handleTextMessage(WebSocketSession session, TextMessage message) {
                    close(CloseStatus.NOT_ACCEPTABLE);
                }

                @Override
                public void handleTransportError(WebSocketSession session, Throwable exception) {
                    close(CloseStatus.SERVER_ERROR);
                }

                @Override
                public void afterConnectionClosed(WebSocketSession session, CloseStatus status) {
                    close(CloseStatus.NORMAL);
                }
            };
        }

        private void attachUpstream(WebSocketSession session) {
            synchronized (this) {
                if (!closed) {
                    upstream = session;
                    return;
                }
            }
            closeQuietly(session, CloseStatus.NORMAL);
        }

        private void forward(WebSocketSession destination, BinaryMessage message) {
            if (message.getPayloadLength() > MAX_FRAME_BYTES) {
                close(CloseStatus.TOO_BIG_TO_PROCESS);
                return;
            }
            if (destination == null || !destination.isOpen()) {
                close(CloseStatus.SERVER_ERROR);
                return;
            }
            try {
                destination.sendMessage(message);
            } catch (IOException | RuntimeException e) {
                close(CloseStatus.SERVER_ERROR);
            }
        }

        private void close(CloseStatus status) {
            synchronized (this) {
                if (closed) {
                    return;
                }
                closed = true;
            }
            sessions.detach(grant, revoke);
            closeQuietly(upstream, status);
            closeQuietly(browser, status);
        }
    }
}

package com.nodewebzsz.ociserver.config.socket;

import cn.dev33.satoken.listener.SaTokenListenerForSimple;
import cn.dev33.satoken.stp.StpUtil;
import org.springframework.stereotype.Component;

import javax.annotation.PreDestroy;
import java.security.SecureRandom;
import java.time.Duration;
import java.util.Base64;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.BooleanSupplier;
import java.util.function.LongSupplier;

@Component
public class VncSessions extends SaTokenListenerForSimple {
    private final Map<String, Control> controls = new ConcurrentHashMap<>();
    private final Map<String, Grant> pending = new ConcurrentHashMap<>();
    private final SecureRandom random = new SecureRandom();
    private final LongSupplier nanoTime;
    private final long ticketNanos;

    public VncSessions() {
        this(System::nanoTime, Duration.ofSeconds(30));
    }

    VncSessions(LongSupplier nanoTime, Duration ticketLifetime) {
        this.nanoTime = nanoTime;
        this.ticketNanos = ticketLifetime.toNanos();
    }

    public void open(String id, String token, BooleanSupplier authorized, Runnable closeControl) {
        controls.put(id, new Control(token, authorized, closeControl));
    }

    public boolean setTarget(String id, int port, BooleanSupplier running) {
        Control control = controls.get(id);
        if (control == null) {
            return false;
        }
        synchronized (control) {
            if (control.closed || control.target != null || port < 1 || port > 65535 || !control.authorized.getAsBoolean()) {
                return false;
            }
            control.target = new Target(port, running);
            return true;
        }
    }

    public String issue(String id) {
        Control control = controls.get(id);
        if (control == null) {
            return null;
        }
        synchronized (control) {
            discardTicket(control);
            if (!control.isReady()) {
                return null;
            }
            byte[] bytes = new byte[32];
            random.nextBytes(bytes);
            String ticket = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
            control.ticket = ticket;
            pending.put(ticket, new Grant(control, control.target, ++control.ticketGeneration, nanoTime.getAsLong()));
            return ticket;
        }
    }

    Grant redeem(String ticket) {
        Grant grant = pending.get(ticket);
        if (grant == null) {
            return null;
        }
        Control control = grant.control;
        synchronized (control) {
            if (!pending.remove(ticket, grant)) {
                return null;
            }
            control.ticket = null;
            if (nanoTime.getAsLong() - grant.issuedAt >= ticketNanos || !control.isReady()) {
                return null;
            }
            return grant;
        }
    }

    boolean attach(Grant grant, Runnable closeRelay) {
        Control control = grant.control;
        Runnable previous;
        synchronized (control) {
            if (control.target != grant.target || control.ticketGeneration != grant.generation
                    || nanoTime.getAsLong() - grant.issuedAt >= ticketNanos || !control.isReady()) {
                return false;
            }
            previous = control.closeRelay;
            control.closeRelay = closeRelay;
        }
        run(previous);
        return true;
    }

    void detach(Grant grant, Runnable closeRelay) {
        Control control = grant.control;
        synchronized (control) {
            if (control.closeRelay == closeRelay) {
                control.closeRelay = null;
            }
        }
    }

    public void clearTarget(String id) {
        Control control = controls.get(id);
        if (control != null) {
            clear(control, false);
        }
    }

    public void close(String id) {
        Control control = controls.remove(id);
        if (control != null) {
            clear(control, true);
        }
    }

    private void clear(Control control, boolean closing) {
        Runnable relay;
        synchronized (control) {
            control.closed |= closing;
            control.target = null;
            discardTicket(control);
            relay = control.closeRelay;
            control.closeRelay = null;
        }
        run(relay);
    }

    private void discardTicket(Control control) {
        if (control.ticket != null) {
            pending.remove(control.ticket);
            control.ticket = null;
        }
    }

    private void revokeLogin(String loginType, String token) {
        if (StpUtil.getLoginType().equals(loginType) && token != null) {
            controls.forEach((id, control) -> {
                if (token.equals(control.token) && controls.remove(id, control)) {
                    clear(control, true);
                    run(control.closeControl);
                }
            });
        }
    }

    @Override
    public void doLogout(String loginType, Object loginId, String token) {
        revokeLogin(loginType, token);
    }

    @Override
    public void doKickout(String loginType, Object loginId, String token) {
        revokeLogin(loginType, token);
    }

    @Override
    public void doReplaced(String loginType, Object loginId, String token) {
        revokeLogin(loginType, token);
    }

    @PreDestroy
    void destroy() {
        controls.keySet().forEach(this::close);
    }

    private static void run(Runnable action) {
        if (action != null) {
            action.run();
        }
    }

    static final class Grant {
        private final Control control;
        private final Target target;
        private final long generation;
        private final long issuedAt;

        private Grant(Control control, Target target, long generation, long issuedAt) {
            this.control = control;
            this.target = target;
            this.generation = generation;
            this.issuedAt = issuedAt;
        }

        int port() {
            return target.port;
        }
    }

    private static final class Control {
        private final String token;
        private final BooleanSupplier authorized;
        private final Runnable closeControl;
        private Target target;
        private String ticket;
        private long ticketGeneration;
        private Runnable closeRelay;
        private boolean closed;

        private Control(String token, BooleanSupplier authorized, Runnable closeControl) {
            this.token = token;
            this.authorized = authorized;
            this.closeControl = closeControl;
        }

        private boolean isReady() {
            return !closed && target != null && target.running.getAsBoolean() && authorized.getAsBoolean();
        }
    }

    private static final class Target {
        private final int port;
        private final BooleanSupplier running;

        private Target(int port, BooleanSupplier running) {
            this.port = port;
            this.running = running;
        }
    }
}

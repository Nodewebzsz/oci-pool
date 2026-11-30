package com.nodewebzsz.ociserver.config.socket;

import org.junit.jupiter.api.Test;

import java.time.Duration;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

import static org.junit.jupiter.api.Assertions.*;

class VncSessionsTest {

    private final AtomicLong now = new AtomicLong();
    private final VncSessions sessions = new VncSessions(now::get, Duration.ofSeconds(30));

    @Test
    void ticketsAreSingleUseAndKeepTheOriginalControlTarget() throws Exception {
        open("first", "token1", 12345);
        open("second", "token2", 12346);
        String first = sessions.issue("first");
        String second = sessions.issue("second");

        assertNotEquals(first, second);
        assertNull(sessions.redeem("invalid"));
        ExecutorService workers = Executors.newFixedThreadPool(2);
        try {
            Callable<VncSessions.Grant> redeem = () -> sessions.redeem(first);
            Future<VncSessions.Grant> a = workers.submit(redeem);
            Future<VncSessions.Grant> b = workers.submit(redeem);
            VncSessions.Grant left = a.get();
            VncSessions.Grant right = b.get();
            assertTrue((left == null) ^ (right == null));
            assertEquals(12345, (left == null ? right : left).port());
        } finally {
            workers.shutdownNow();
        }
        assertEquals(12346, sessions.redeem(second).port());
    }

    @Test
    void refreshInvalidatesThePreviousTicketAndTicketsExpire() {
        open("console", "token", 12345);
        String first = sessions.issue("console");
        String refreshed = sessions.issue("console");

        assertNull(sessions.redeem(first));
        now.set(Duration.ofSeconds(30).toNanos());
        assertNull(sessions.redeem(refreshed));
        assertNotNull(sessions.redeem(sessions.issue("console")));
    }

    @Test
    void logoutClosesOnlyTheMatchingControlAndRelayAndRevokesItsTicket() {
        AtomicInteger controlCloses = new AtomicInteger();
        AtomicInteger relayCloses = new AtomicInteger();
        AtomicInteger otherCloses = new AtomicInteger();
        sessions.open("console", "token", () -> true, controlCloses::incrementAndGet);
        sessions.setTarget("console", 12345, () -> true);
        sessions.open("other", "different-token", () -> true, otherCloses::incrementAndGet);
        sessions.setTarget("other", 12346, () -> true);
        VncSessions.Grant grant = sessions.redeem(sessions.issue("console"));
        assertTrue(sessions.attach(grant, relayCloses::incrementAndGet));
        String unused = sessions.issue("console");

        sessions.doLogout("login", "owner", "token");

        assertEquals(1, controlCloses.get());
        assertEquals(1, relayCloses.get());
        assertEquals(0, otherCloses.get());
        assertNull(sessions.redeem(unused));
        assertNotNull(sessions.redeem(sessions.issue("other")));
    }

    @Test
    void closingControlPreventsAttachingAnAlreadyRedeemedTicket() {
        open("console", "token", 12345);
        VncSessions.Grant grant = sessions.redeem(sessions.issue("console"));
        sessions.close("console");
        assertFalse(sessions.attach(grant, () -> fail("must not attach after close")));
        assertNull(sessions.issue("console"));
    }

    @Test
    void slowUpgradeWithAnOldTicketCannotReplaceTheNewerRelay() {
        open("console", "token", 12345);
        VncSessions.Grant old = sessions.redeem(sessions.issue("console"));
        VncSessions.Grant fresh = sessions.redeem(sessions.issue("console"));
        assertTrue(sessions.attach(fresh, () -> fail("older upgrade must not close the active relay")));
        assertFalse(sessions.attach(old, () -> {}));
    }

    @Test
    void anExpiredLoginOrStoppedTargetCannotIssueOrRedeemTickets() {
        AtomicBoolean login = new AtomicBoolean(true);
        AtomicBoolean target = new AtomicBoolean(true);
        sessions.open("console", "token", login::get, () -> {});
        sessions.setTarget("console", 12345, target::get);
        String ticket = sessions.issue("console");
        login.set(false);
        assertNull(sessions.redeem(ticket));
        assertNull(sessions.issue("console"));

        login.set(true);
        ticket = sessions.issue("console");
        target.set(false);
        assertNull(sessions.redeem(ticket));
        assertNull(sessions.issue("console"));
    }

    private void open(String id, String token, int port) {
        sessions.open(id, token, () -> true, () -> {});
        assertTrue(sessions.setTarget(id, port, () -> true));
    }
}

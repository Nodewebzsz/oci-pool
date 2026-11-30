package com.nodewebzsz.ociserver.controller.login;

import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;

class OAuthStateAtomicityTest {

    @Test
    void googleStateIsConsumedAtomicallyOnce() throws Exception {
        GoogleLoginController controller = new GoogleLoginController();
        String state = controller.issueState(true);
        assertNotNull(state);
        assertTrue(state.length() >= 32);

        int threads = 8;
        ExecutorService pool = Executors.newFixedThreadPool(threads);
        CountDownLatch start = new CountDownLatch(1);
        AtomicInteger successCount = new AtomicInteger();
        List<Future<?>> futures = new ArrayList<>();

        for (int i = 0; i < threads; i++) {
            futures.add(pool.submit((Callable<Void>) () -> {
                start.await();
                GoogleLoginController.StateInfo consumed = controller.consumeState(state);
                if (consumed != null) {
                    assertTrue(consumed.rememberMe);
                    successCount.incrementAndGet();
                }
                return null;
            }));
        }
        start.countDown();
        for (Future<?> f : futures) {
            f.get();
        }
        pool.shutdown();

        assertEquals(1, successCount.get(), "并发重放 Google OAuth state 只允许消费一次");
        assertNull(controller.consumeState(state));
    }

    @Test
    void githubStateIsConsumedAtomicallyOnce() {
        GithubLoginController controller = new GithubLoginController();
        String state = controller.issueState(false);
        assertNotNull(state);
        assertTrue(state.length() >= 32);

        GithubLoginController.StateInfo first = controller.consumeState(state);
        assertNotNull(first);
        assertFalse(first.rememberMe);
        assertNull(controller.consumeState(state));
    }
}

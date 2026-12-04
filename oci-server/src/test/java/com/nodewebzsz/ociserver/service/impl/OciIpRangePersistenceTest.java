package com.nodewebzsz.ociserver.service.impl;

import com.nodewebzsz.ociserver.pojo.response.OciIpRange;
import com.nodewebzsz.ociserver.service.SystemKVStoreService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.TransactionSystemException;
import org.springframework.transaction.support.SimpleTransactionStatus;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Collections;
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.argThat;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class OciIpRangePersistenceTest {
    private static final Instant FIRST_FETCH = Instant.parse("2026-12-01T00:00:00Z");
    private static final String OLD_RANGE = "140.238.0.0/16";
    private static final String NEW_RANGE = "141.144.0.0/16";
    private static final String STORE_KEY = "oci.public-ip-ranges.snapshot";
    private final AtomicReference<String> persisted = new AtomicReference<>();
    private final RestTemplate remote = mock(RestTemplate.class);
    private final SystemKVStoreService store = mock(SystemKVStoreService.class);

    @BeforeEach
    void persistSnapshot() {
        when(store.getValue(STORE_KEY)).thenAnswer(invocation -> persisted.get());
        doAnswer(invocation -> {
            persisted.set(invocation.getArgument(1));
            return null;
        }).when(store).saveOrUpdate(eq(STORE_KEY), anyString(), anyString());
    }

    @Test
    void coldStartAndMemoryClearReuseTheFreshDbSnapshot() {
        when(remote.getForObject(anyString(), eq(String.class))).thenReturn(feed(OLD_RANGE));
        OciIpRangeServiceImpl service = serviceAt(FIRST_FETCH);
        OciIpRange exposed = service.getAllIpRanges().get(0);
        exposed.setCidr("broken");
        assertEquals(OLD_RANGE, service.getAllIpRanges().get(0).getCidr());
        service.clearCache();
        assertEquals(OLD_RANGE, service.getAllIpRanges().get(0).getCidr());
        assertEquals(OLD_RANGE, serviceAt(FIRST_FETCH.plus(Duration.ofHours(11))).getAllIpRanges().get(0).getCidr());
        verify(remote, times(1)).getForObject(anyString(), eq(String.class));
    }

    @Test
    void expiredSnapshotRetainsItsOriginalTimeOnRemoteError() {
        when(remote.getForObject(anyString(), eq(String.class))).thenReturn(feed(OLD_RANGE))
                .thenThrow(new RestClientException("unavailable"))
                .thenReturn(feed(NEW_RANGE));
        OciIpRange original = serviceAt(FIRST_FETCH).getAllIpRanges().get(0);
        String originalSnapshot = persisted.get();
        OciIpRangeServiceImpl restarted = serviceAt(FIRST_FETCH.plus(Duration.ofHours(12)));
        assertEquals(original, restarted.getAllIpRanges().get(0));
        assertEquals(originalSnapshot, persisted.get());
        assertEquals(NEW_RANGE, restarted.getAllIpRanges().get(0).getCidr());
    }

    @Test
    void invalidFeedOrFailedDbWritePreservesThePreviousSnapshot() {
        when(remote.getForObject(anyString(), eq(String.class))).thenReturn(feed(OLD_RANGE),
                "{\"regions\":[{\"region\":\"ap-tokyo-1\",\"cidrs\":[{\"cidr\":\"invalid/99\",\"tags\":[\"OCI\"]}]}]}",
                feed(NEW_RANGE));
        OciIpRangeServiceImpl service = serviceAt(FIRST_FETCH);
        assertEquals(OLD_RANGE, service.getAllIpRanges().get(0).getCidr());
        String original = persisted.get();
        assertEquals(OLD_RANGE, service.updateIpRangesFromRemote().get(0).getCidr());
        assertEquals(original, persisted.get());
        doThrow(new IllegalStateException("DB write unavailable")).when(store).saveOrUpdate(eq(STORE_KEY), anyString(), anyString());
        assertEquals(OLD_RANGE, service.updateIpRangesFromRemote().get(0).getCidr());
        assertEquals(original, persisted.get());
        assertEquals(OLD_RANGE, service.getAllIpRanges().get(0).getCidr());
    }

    @Test
    void failedCommitCannotPublishTheNewSnapshotToMemory() {
        PlatformTransactionManager transactions = mock(PlatformTransactionManager.class);
        when(transactions.getTransaction(any())).thenAnswer(invocation -> new SimpleTransactionStatus());
        when(remote.getForObject(anyString(), eq(String.class))).thenReturn(feed(OLD_RANGE), feed(NEW_RANGE));
        OciIpRangeServiceImpl service = new OciIpRangeServiceImpl(remote, store, transactions);
        assertEquals(OLD_RANGE, service.getAllIpRanges().get(0).getCidr());

        doThrow(new TransactionSystemException("commit failed")).when(transactions).commit(any());
        assertEquals(OLD_RANGE, service.updateIpRangesFromRemote().get(0).getCidr());
        assertEquals(OLD_RANGE, service.getAllIpRanges().get(0).getCidr());
        verify(transactions, times(2)).getTransaction(argThat(definition ->
                definition.getPropagationBehavior() == TransactionDefinition.PROPAGATION_REQUIRES_NEW));
    }

    @Test
    void initialUnavailableOrNonOciFeedDoesNotCreateASnapshot() {
        when(remote.getForObject(anyString(), eq(String.class)))
                .thenReturn(feed(OLD_RANGE).replace("\"OCI\"", "\"NOT_OCI\""))
                .thenThrow(new RestClientException("unavailable"));
        OciIpRangeServiceImpl service = serviceAt(FIRST_FETCH);
        assertEquals(Collections.emptyList(), service.getAllIpRanges());
        assertTrue(service.getAllIpRanges().isEmpty());
        verify(store, never()).saveOrUpdate(anyString(), anyString(), anyString());
    }

    private OciIpRangeServiceImpl serviceAt(Instant instant) {
        return new OciIpRangeServiceImpl(remote, store, Clock.fixed(instant, ZoneOffset.UTC));
    }

    private static String feed(String cidr) {
        return "{\"regions\":[{\"region\":\"ap-tokyo-1\",\"cidrs\":[{\"cidr\":\"" + cidr
                + "\",\"tags\":[\"OCI\"]}]}]}";
    }
}

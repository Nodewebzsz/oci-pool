package com.nodewebzsz.ociserver.service.quota;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ociserver.controller.QuotaCacheController;
import com.nodewebzsz.ociserver.service.permissions.OciPermissionDeniedException;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.oracle.bmc.limits.model.ResourceAvailability;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.jdbc.datasource.DriverManagerDataSource;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.nio.file.Path;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class QuotaServiceTest {
    private static final String CORE = "standard-a1-core-count";
    private final Tenant tenant = new Tenant();
    private final TenantRepository tenants = mock(TenantRepository.class);
    private final AtomicLong now = new AtomicLong(1700000000000L);
    private final AtomicInteger requests = new AtomicInteger();
    private DriverManagerDataSource database;
    private QuotaStore store;
    private QuotaService quotas;
    private String failure;
    private Runnable onRead = () -> {};

    @BeforeEach
    void setup(@TempDir Path folder) {
        tenant.setId(11L);
        tenant.setTenancy("tenant-one");
        tenant.setRegionEn("us-phoenix-1");
        tenant.setTenantId("user-one");
        tenant.setFingerprint("key-one");
        when(tenants.findById(11L)).thenReturn(Optional.of(tenant));
        database = new DriverManagerDataSource("jdbc:h2:file:" + folder.resolve("db") + ";MODE=MySQL", "sa", "");
        restart();
    }

    private void restart() {
        if (quotas != null) quotas.close();
        store = new QuotaStore(database, new DataSourceTransactionManager(database));
        quotas = new QuotaService(store, tenants, now::get, Fixture::new);
    }

    @AfterEach
    void close() {
        quotas.close();
    }

    class Fixture extends QuotaSource {
        final String service;

        Fixture(Tenant tenant, String service) {
            super(tenant, service);
            this.service = service;
        }

        @Override
        void catalog(QuotaSnapshot snapshot) {
            requests.incrementAndGet();
            calls++;
            if ("catalog".equals(failure)) throw new IllegalStateException();
            snapshot.definitions = new LinkedHashMap<>();
            List<String> names = "compute".equals(service) ? Arrays.asList(CORE, "standard-a1-memory-count", "standard-e2-core-count")
                    : Arrays.asList("total-storage-bytes");
            for (String name : names) {
                QuotaSnapshot.Definition def = new QuotaSnapshot.Definition();
                def.perDomain = CORE.equals(name);
                def.positive = true;
                snapshot.definitions.put(name, def);
            }
        }

        @Override
        void domains(QuotaSnapshot snapshot) {
            requests.incrementAndGet();
            calls++;
            if ("domains".equals(failure)) throw new IllegalStateException();
            snapshot.domains = Arrays.asList("AD1", "AD2");
        }

        @Override
        ResourceAvailability availability(String name, String domain) {
            requests.incrementAndGet();
            calls++;
            onRead.run();
            if (CORE.equals(name) && domain.isEmpty()) throw new IllegalArgumentException("AD required");
            if ("AD2".equals(domain)) {
                if ("exception".equals(failure)) throw new IllegalStateException();
                if ("null".equals(failure)) return null;
                if ("missing-field".equals(failure)) return ResourceAvailability.builder().used(2L).build();
            }
            long unit = name.endsWith("-bytes") ? 1073741824L : 1L;
            long used = "AD1".equals(domain) ? 10L : 20L;
            return ResourceAvailability.builder().used(used * unit).available((50 - used) * unit).build();
        }
    }

    private Map<String, Object> page(int size, boolean force) {
        return quotas.page(tenant, "compute", 0, size, force);
    }

    @SuppressWarnings("unchecked")
    private Map<String, Object> first(Map<String, Object> response) {
        return ((List<Map<String, Object>>) response.get("items")).get(0);
    }

    @Test
    void settingsAndScopedClearWorkWithDefaultH2AndRequireExplicitScope(@TempDir Path folder) throws Exception {
        database = new DriverManagerDataSource("jdbc:h2:file:" + folder.resolve("vps_db"), "sa", "");
        restart();
        MockMvc mvc = MockMvcBuilders.standaloneSetup(new QuotaCacheController(store, tenants)).build();
        String path = "/api/system/quota-cache";
        mvc.perform(get(path)).andExpect(jsonPath("$.settings.mode").value("economical"));
        mvc.perform(post(path).contentType(MediaType.APPLICATION_JSON)
                .content("{\"mode\":\"smart\",\"catalogDays\":3,\"usageMinutes\":60}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.settings.usageMinutes").value(60));
        page(1, false);
        tenant.setTenancy("tenant-two");
        page(1, false);
        mvc.perform(post(path + "/clear").contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isBadRequest());
        mvc.perform(post(path + "/clear").contentType(MediaType.APPLICATION_JSON).content("{\"tenantId\":\"11\"}"))
                .andExpect(jsonPath("$.snapshots").value(1));
        tenant.setTenancy("tenant-one");
        assertEquals(0, page(1, false).get("ociCalls"));
        mvc.perform(post(path + "/clear").contentType(MediaType.APPLICATION_JSON).content("{\"all\":true}"))
                .andExpect(jsonPath("$.snapshots").value(0));
        restart();
        assertEquals("smart", store.settings().mode);
    }

    @Test
    void permissionRevocationBlocksBothCachedAndForcedReads() {
        tenant.setPermissionMode(OciPermissions.MODE);
        tenant.setPermissionsJson("[\"BASIC_READ\"]");
        page(3, false);
        quotas.summary(tenant, false);
        tenant.setPermissionsJson("[]");
        for (boolean force : new boolean[]{false, true}) {
            assertThrows(OciPermissionDeniedException.class, () -> page(3, force));
            assertThrows(OciPermissionDeniedException.class, () -> quotas.summary(tenant, force));
        }
        assertEquals(8, requests.get());
    }

    @Test
    void persistedDataSurvivesRestartAndIsSharedAcrossPagesAndSummary() {
        assertEquals(6, page(3, false).get("ociCalls"));
        assertEquals(2, quotas.summary(tenant, false).get("ociCalls"));
        now.addAndGet(TimeUnit.DAYS.toMillis(31));
        restart();
        assertEquals(true, page(2, false).get("stale"));
        assertEquals(0, quotas.page(tenant, "compute", 1, 1, false).get("ociCalls"));
        Map<String, Object> summary = quotas.summary(tenant, false);
        assertEquals("ok", summary.get("status"));
        Map<?, ?> core = (Map<?, ?>) summary.get("armCore");
        assertEquals(30L, core.get("used"));
        assertEquals(70L, core.get("available"));
        assertEquals(100L, core.get("total"));
        core.clear();
        assertEquals(30L, ((Map<?, ?>) quotas.summary(tenant, false).get("armCore")).get("used"));
        assertEquals(20L, ((Map<?, ?>) summary.get("blockStorage")).get("used"));
        assertEquals(8, requests.get());
        assertEquals(8L, store.stats().get("ociCalls"));
        assertEquals(2L, store.stats().get("snapshots"));
    }

    @Test
    void incompleteDomainsAreUnknownAndOnlyMissingItemsRetryAfterBackoff() {
        for (String reason : Arrays.asList("null", "exception", "missing-field")) {
            store.clear(null);
            failure = reason;
            Map<String, Object> response = page(3, false);
            assertEquals(true, response.get("partial"));
            assertEquals(false, first(response).get("found"));
            assertFalse(first(response).containsKey("used"));
            assertEquals("partial", quotas.summary(tenant, false).get("status"));
            failure = null;
            assertEquals(0, page(3, false).get("ociCalls"));
            now.addAndGet(300_000L);
            assertEquals(1, page(3, false).get("ociCalls"));
            assertEquals("ok", quotas.summary(tenant, false).get("status"));
        }
    }

    @Test
    void manualFailurePreservesPreviousSuccessAndCooldownSurvivesRestart() {
        long firstSuccess = now.get();
        page(3, false);
        now.addAndGet(1000);
        failure = "exception";
        assertEquals(6, page(3, true).get("ociCalls"));
        restart();
        Map<String, Object> fallback = page(3, true);
        assertEquals(0, fallback.get("ociCalls"));
        assertEquals(true, fallback.get("stale"));
        assertEquals(firstSuccess, fallback.get("cachedAt"));
        assertEquals(30L, first(fallback).get("used"));
        now.addAndGet(10_000);
        failure = "catalog";
        assertEquals(true, page(3, true).get("partial"));
        assertEquals(30L, first(page(3, false)).get("used"));
    }

    @Test
    void isolationChangesAndClearingFenceLateWrites() {
        page(3, false);
        tenant.setFingerprint("key-two");
        assertEquals(6, page(3, false).get("ociCalls"));
        tenant.setRegionEn("ap-tokyo-1");
        assertEquals(6, page(3, false).get("ociCalls"));
        Runnable resume = store.suspend(tenant.getTenancy(), "us-phoenix-1", "VM.Standard.A1.Flex", "compute");
        assertEquals(0, page(3, false).get("ociCalls"));
        tenant.setRegionEn("us-phoenix-1");
        assertEquals(0, page(3, true).get("ociCalls"));
        resume.run();
        assertEquals(3, page(3, false).get("ociCalls"));
        onRead = () -> store.clear(tenant.getTenancy());
        page(3, true);
        assertEquals(0L, store.stats().get("snapshots"));
    }

    @Test
    void concurrentReadersShareOneLoad() throws Exception {
        CompletableFuture<Map<String, Object>> first = CompletableFuture.supplyAsync(() -> page(3, false));
        CompletableFuture<Map<String, Object>> second = CompletableFuture.supplyAsync(() -> page(3, false));
        CompletableFuture.allOf(first, second).get(10, TimeUnit.SECONDS);
        assertEquals(6, requests.get());
    }

    @Test
    void domainFailurePreservesRegionalValuesAndCatalogFailureAllowsNamedMetrics() {
        failure = "domains";
        assertEquals(4, page(3, false).get("ociCalls"));
        assertEquals(0, page(3, false).get("ociCalls"));
        assertEquals(20L, first(quotas.page(tenant, "compute", 1, 1, false)).get("used"));
        store.clear(null);
        failure = "catalog";
        Map<String, Object> summary = quotas.summary(tenant, false);
        assertEquals(30L, ((Map<?, ?>) summary.get("armCore")).get("used"));
        assertEquals(0, quotas.summary(tenant, false).get("ociCalls"));
    }

    @Test
    void smartReturnsHistoryAndRealtimeLoadsExpiredUsageOnly() throws Exception {
        QuotaStore.Settings settings = new QuotaStore.Settings();
        settings.mode = "smart";
        store.configure(settings);
        page(3, false);
        now.addAndGet(TimeUnit.DAYS.toMillis(2));
        CountDownLatch refreshed = new CountDownLatch(4);
        onRead = refreshed::countDown;
        Map<String, Object> old = page(3, false);
        assertEquals(true, old.get("refreshing"));
        assertEquals(0, old.get("ociCalls"));
        assertTrue(refreshed.await(5, TimeUnit.SECONDS));
        assertEquals(false, page(3, false).get("stale"));
        settings.mode = "realtime";
        settings.usageMinutes = 30;
        store.configure(settings);
        now.addAndGet(TimeUnit.MINUTES.toMillis(30));
        assertEquals(4, page(3, false).get("ociCalls"));
    }
}

package com.nodewebzsz.ociserver.controller;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.nodewebzsz.dao.entity.InstanceDetails;
import com.nodewebzsz.dao.entity.ResourceProbeCredential;
import com.nodewebzsz.dao.entity.ServerMetrics;
import com.nodewebzsz.dao.repository.OracleInstanceDetailRepository;
import com.nodewebzsz.dao.repository.ResourceProbeCredentialRepository;
import com.nodewebzsz.dao.repository.ServerMetricsRepository;
import com.nodewebzsz.ocicommon.param.monitor.MonitorReportDTO;
import com.nodewebzsz.ocicommon.utils.AesUtils;
import com.nodewebzsz.ocimonitor.service.MonitorCoreService;
import com.nodewebzsz.ocimonitor.service.ResourceProbeAuthorizationException;
import com.nodewebzsz.ocimonitor.service.ResourceProbeService;
import com.nodewebzsz.ociserver.config.socker.MonitorWebSocketHandler;
import com.nodewebzsz.ociserver.service.AlertService;
import com.nodewebzsz.ociserver.service.MetricsService;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.service.impl.MetricsServiceImpl;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.ComponentScan;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.FilterType;
import org.springframework.context.annotation.Import;
import org.springframework.data.jpa.repository.config.EnableJpaRepositories;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.embedded.EmbeddedDatabaseBuilder;
import org.springframework.jdbc.datasource.embedded.EmbeddedDatabaseType;
import org.springframework.orm.jpa.JpaTransactionManager;
import org.springframework.orm.jpa.LocalContainerEntityManagerFactoryBean;
import org.springframework.orm.jpa.vendor.HibernateJpaVendorAdapter;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.context.junit.jupiter.SpringExtension;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.transaction.annotation.EnableTransactionManagement;

import javax.persistence.EntityManagerFactory;
import javax.sql.DataSource;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@ExtendWith(SpringExtension.class)
@TestPropertySource(properties = "oci.monitor.public-url=https://panel.example.com")
class ResourceProbeIntegrationTest {
    private static final String INSTANCE_A = "ocid1.instance.test.a";
    private static final String INSTANCE_B = "ocid1.instance.test.b";
    private static final String PREEXISTING = "ocid1.instance.preexisting";
    private static final String UNRELATED_TOKEN = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";
    private final ObjectMapper mapper = new ObjectMapper();
    private final MonitorWebSocketHandler websocket = mock(MonitorWebSocketHandler.class);
    private final AlertService alerts = mock(AlertService.class);

    @Autowired private ResourceProbeService service;
    @Autowired private ResourceProbeCredentialRepository credentials;
    @Autowired private OracleInstanceDetailRepository instances;
    @Autowired private ServerMetricsRepository metrics;
    @Autowired private MetricsService metricsService;
    @Autowired private MonitorCoreService monitorCore;
    @Autowired private DataSource dataSource;

    private MockMvc mvc;
    private Long instanceA;
    private Long instanceB;

    @BeforeEach
    void setup() {
        credentials.deleteAll();
        new JdbcTemplate(dataSource).update("DELETE FROM instance_detail WHERE instance_id <> ?", PREEXISTING);
        metrics.deleteAll();
        instanceA = createInstance(INSTANCE_A, true);
        instanceB = createInstance(INSTANCE_B, false);

        MonitorApiController monitor = new MonitorApiController();
        ReflectionTestUtils.setField(monitor, "resourceProbeService", service);
        ReflectionTestUtils.setField(monitor, "monitorCoreService", monitorCore);
        ReflectionTestUtils.setField(monitor, "monitorWebSocketHandler", websocket);
        ReflectionTestUtils.setField(monitor, "alertService", alerts);
        SystemConfigService branding = mock(SystemConfigService.class);
        when(branding.getSiteLogoName()).thenReturn("OCI Pool");
        ReflectionTestUtils.setField(monitor, "systemConfigService", branding);
        ApiController legacy = new ApiController();
        ReflectionTestUtils.setField(legacy, "resourceProbeService", service);
        ReflectionTestUtils.setField(legacy, "metricsService", metricsService);
        ReflectionTestUtils.setField(legacy, BaseController.class, "systemConfigService", branding, SystemConfigService.class);
        ReflectionTestUtils.setField(legacy, "systemConfigService", branding);
        mvc = MockMvcBuilders.standaloneSetup(monitor, legacy).build();
    }

    @Test
    void schemaUpdatesAResourceDatabaseWithLegacyRows() {
        JdbcTemplate jdbc = new JdbcTemplate(dataSource);
        assertEquals(1, jdbc.queryForObject(
                "SELECT count(*) FROM information_schema.tables WHERE table_name = 'RESOURCE_PROBE_CREDENTIAL'",
                Integer.class));
        assertEquals("upgrade_required", service.statusFor(instanceA).getState());
        assertNull(service.statusFor(instanceA).getLastAuthenticatedReportAt());
        assertEquals("not_installed", service.statusFor(instanceB).getState());
        InstanceDetails old = instances.findByInstanceId(PREEXISTING);
        assertEquals("upgrade_required", service.statusFor(old.getId()).getState());
        assertNull(service.statusFor(old.getId()).getLastAuthenticatedReportAt());
    }

    @Test
    void modernReportsRejectAnonymousWrongReboundAndRevokedCredentialsBeforePublishing() throws Exception {
        String token = service.issueAgentCredential(instanceA);
        assertEquals("awaiting_report", service.statusFor(instanceA).getState());

        modernReport(null, INSTANCE_A, true).andExpect(status().isUnauthorized());
        modernReport(UNRELATED_TOKEN, INSTANCE_A, true).andExpect(status().isUnauthorized());
        modernReport(token, INSTANCE_B, true).andExpect(status().isUnauthorized());
        modernReport(token, INSTANCE_A, false).andExpect(status().isBadRequest());
        verifyNoInteractions(websocket, alerts);
        assertEquals("awaiting_report", service.statusFor(instanceA).getState());
        assertNull(service.statusFor(instanceA).getLastAuthenticatedReportAt());

        modernReport(token, INSTANCE_A, true).andExpect(status().isOk());
        verify(websocket).broadcast(argThat(report -> "verified".equals(report.getResourceProbeState())
                && report.getLastAuthenticatedReportAt() != null && INSTANCE_A.equals(report.getToken())));
        verify(alerts).sendAlertAsync(any(MonitorReportDTO.class));
        assertEquals("verified", service.statusFor(instanceA).getState());
        assertEquals(AesUtils.sha256Hex(token), credentials.findById(instanceA).orElseThrow(AssertionError::new).getActiveHash());
        clearInvocations(websocket, alerts);

        service.revoke(instanceA);
        modernReport(token, INSTANCE_A, true).andExpect(status().isUnauthorized());
        verifyNoInteractions(websocket, alerts);
        assertEquals("not_installed", service.statusFor(instanceA).getState());
        assertNull(instances.findById(instanceA).orElseThrow(AssertionError::new).getLastHeartbeat());
    }

    @Test
    void reinstallationRetiresTheOldCredentialOnlyAfterTheReplacementReports() throws Exception {
        String oldToken = service.issueAgentCredential(instanceA);
        modernReport(oldToken, INSTANCE_A, true).andExpect(status().isOk());

        String interrupted = service.issueAgentCredential(instanceA);
        service.abandonAgentCredential(instanceA, interrupted);
        modernReport(interrupted, INSTANCE_A, true).andExpect(status().isUnauthorized());
        modernReport(oldToken, INSTANCE_A, true).andExpect(status().isOk());
        assertEquals("verified", service.statusFor(instanceA).getState());

        String replacement = service.issueAgentCredential(instanceA);
        modernReport(oldToken, INSTANCE_A, true).andExpect(status().isOk());
        assertEquals("awaiting_report", service.statusFor(instanceA).getState());
        modernReport(replacement, INSTANCE_A, true).andExpect(status().isOk());
        service.abandonAgentCredential(instanceA, replacement);
        modernReport(oldToken, INSTANCE_A, true).andExpect(status().isUnauthorized());
        modernReport(replacement, INSTANCE_A, true).andExpect(status().isOk());
    }

    @Test
    void anExpiredPendingCredentialAndAnInstanceRebindingAreRejected() throws Exception {
        String expired = service.issueAgentCredential(instanceA);
        ResourceProbeCredential row = credentials.findById(instanceA).orElseThrow(AssertionError::new);
        row.setPendingExpiresAt(1L);
        credentials.saveAndFlush(row);
        modernReport(expired, INSTANCE_A, true).andExpect(status().isUnauthorized());

        String token = service.issueAgentCredential(instanceA);
        InstanceDetails rebound = instances.findById(instanceA).orElseThrow(AssertionError::new);
        rebound.setInstanceId("ocid1.instance.replacement");
        instances.saveAndFlush(rebound);
        modernReport(token, rebound.getInstanceId(), true).andExpect(status().isUnauthorized());
        assertEquals("upgrade_required", service.statusFor(instanceA).getState());
        verifyNoInteractions(websocket, alerts);
    }

    @Test
    void manualTicketIsOneTimeAndLegacyReportCannotOverwriteAnUnrelatedRow() throws Exception {
        ServerMetrics existing = new ServerMetrics();
        existing.setServerId(INSTANCE_B);
        existing.setCpuUsage(7d);
        Long unrelatedId = metrics.saveAndFlush(existing).getId();

        String ticket = issueInstallTicket("legacy");
        modernReport(ticket, INSTANCE_A, true).andExpect(status().isUnauthorized());
        String json = mvc.perform(post("/api/monitor/download").header(HttpHeaders.AUTHORIZATION, bearer(ticket)))
                .andExpect(status().isOk()).andExpect(header().string(HttpHeaders.CACHE_CONTROL, "no-store"))
                .andExpect(jsonPath("$.serverId").value(INSTANCE_A))
                .andExpect(jsonPath("$.reportUrl").value("https://panel.example.com/api/metrics/reportMetrics"))
                .andReturn().getResponse().getContentAsString();
        String token = mapper.readTree(json).get("credential").asText();
        assertNotEquals(ticket, token);
        mvc.perform(post("/api/monitor/download").header(HttpHeaders.AUTHORIZATION, bearer(ticket)))
                .andExpect(status().isUnauthorized());
        mvc.perform(get("/api/monitor/download").param("token", INSTANCE_A))
                .andExpect(status().isMethodNotAllowed());

        legacyReport(null, INSTANCE_A, unrelatedId).andExpect(status().isUnauthorized());
        legacyReport(UNRELATED_TOKEN, INSTANCE_A, unrelatedId).andExpect(status().isUnauthorized());
        legacyReport(token, INSTANCE_B, unrelatedId).andExpect(status().isUnauthorized());
        modernReport(token, INSTANCE_A, true).andExpect(status().isUnauthorized());
        assertTrue(metrics.findAllByServerId(INSTANCE_A).isEmpty());
        legacyReport(token, INSTANCE_A, unrelatedId).andExpect(status().isOk());
        assertEquals(7d, metrics.findById(unrelatedId).orElseThrow(AssertionError::new).getCpuUsage());
        assertEquals(30d, metrics.findAllByServerId(INSTANCE_A).get(0).getCpuUsage());
        assertEquals("verified", service.statusFor(instanceA).getState());

        service.revoke(instanceA);
        legacyReport(token, INSTANCE_A, unrelatedId).andExpect(status().isUnauthorized());
        verifyNoInteractions(websocket, alerts);
    }

    @Test
    void concurrentDownloadsConsumeTheTicketAtomicallyAndRejectExpiredTickets() throws Exception {
        String expired = issueInstallTicket("agent");
        ResourceProbeCredential row = credentials.findById(instanceA).orElseThrow(AssertionError::new);
        row.setInstallExpiresAt(1L);
        credentials.saveAndFlush(row);
        mvc.perform(post("/api/monitor/download").header(HttpHeaders.AUTHORIZATION, bearer(expired)))
                .andExpect(status().isUnauthorized());

        String authorization = bearer(issueInstallTicket("agent"));
        ExecutorService tasks = Executors.newFixedThreadPool(2);
        CountDownLatch ready = new CountDownLatch(2);
        try {
            Callable<Boolean> attempt = () -> {
                ready.countDown();
                assertTrue(ready.await(5, TimeUnit.SECONDS));
                try {
                    String result = service.redeemInstallTicket(authorization, (format, instance, token) -> token);
                    assertNotNull(result);
                    return true;
                } catch (ResourceProbeAuthorizationException rejected) {
                    return false;
                }
            };
            Future<Boolean> first = tasks.submit(attempt);
            Future<Boolean> second = tasks.submit(attempt);
            assertNotEquals(first.get(10, TimeUnit.SECONDS), second.get(10, TimeUnit.SECONDS));
        } finally {
            tasks.shutdownNow();
        }
    }

    private String issueInstallTicket(String format) throws Exception {
        String json = mvc.perform(post("/api/monitor/install-token").param("vpsId", instanceA.toString())
                        .param("format", format))
                .andExpect(status().isOk()).andExpect(header().string(HttpHeaders.CACHE_CONTROL, "no-store"))
                .andReturn().getResponse().getContentAsString();
        JsonNode data = mapper.readTree(json).get("data");
        assertTrue(data.get("expiresAt").asLong() > System.currentTimeMillis());
        return data.get("token").asText();
    }

    private ResultActions modernReport(String token, String instance, boolean complete) throws Exception {
        String payload = "{\"token\":\"" + instance + "\"" + (complete
                ? ",\"host\":{\"name\":\"test\"},\"cpu\":{\"usage\":30},\"memory\":{\"total\":500,\"used\":100}"
                : "") + "}";
        return report("/api/monitor/report", token, payload);
    }

    private ResultActions legacyReport(String token, String instance, Long id) throws Exception {
        return report("/api/metrics/reportMetrics", token, "{\"serverId\":\"" + instance
                + "\",\"id\":" + id + ",\"cpuUsage\":30,\"memoryUsage\":20,\"diskUsage\":10}");
    }

    private ResultActions report(String path, String token, String payload) throws Exception {
        MockHttpServletRequestBuilder request = post(path).contentType(MediaType.APPLICATION_JSON).content(payload);
        if (token != null) request.header(HttpHeaders.AUTHORIZATION, bearer(token));
        return mvc.perform(request);
    }

    private Long createInstance(String cloudId, boolean installed) {
        InstanceDetails instance = new InstanceDetails();
        instance.setInstanceId(cloudId);
        instance.setMonitorInstalled(installed);
        return instances.saveAndFlush(instance).getId();
    }

    private static String bearer(String token) {
        return "Bearer " + token;
    }

    @Configuration
    @EnableTransactionManagement
    @EnableJpaRepositories(basePackageClasses = ResourceProbeCredentialRepository.class,
            includeFilters = @ComponentScan.Filter(type = FilterType.ASSIGNABLE_TYPE, classes = {
                    ResourceProbeCredentialRepository.class, OracleInstanceDetailRepository.class, ServerMetricsRepository.class
            }))
    @Import({ResourceProbeService.class, MonitorCoreService.class, MetricsServiceImpl.class})
    static class Config {
        @Bean
        DataSource dataSource() {
            DataSource dataSource = new EmbeddedDatabaseBuilder().generateUniqueName(true)
                    .setType(EmbeddedDatabaseType.H2).build();
            JdbcTemplate jdbc = new JdbcTemplate(dataSource);
            jdbc.execute("CREATE TABLE instance_detail ("
                    + "id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY, "
                    + "instance_id VARCHAR(255), monitor_installed BOOLEAN, last_heartbeat TIMESTAMP, "
                    + "tenant_id BIGINT NOT NULL DEFAULT 0, cloud_type INTEGER NOT NULL DEFAULT 1, "
                    + "sys_image_backup INTEGER NOT NULL DEFAULT 0)");
            jdbc.update("INSERT INTO instance_detail (instance_id, monitor_installed, last_heartbeat) "
                    + "VALUES (?, true, CURRENT_TIMESTAMP)", PREEXISTING);
            return dataSource;
        }

        @Bean
        LocalContainerEntityManagerFactoryBean entityManagerFactory(DataSource dataSource) {
            LocalContainerEntityManagerFactoryBean factory = new LocalContainerEntityManagerFactoryBean();
            factory.setDataSource(dataSource);
            factory.setPackagesToScan(InstanceDetails.class.getPackage().getName());
            factory.setJpaVendorAdapter(new HibernateJpaVendorAdapter());
            Map<String, Object> properties = new LinkedHashMap<>();
            properties.put("hibernate.hbm2ddl.auto", "update");
            properties.put("hibernate.physical_naming_strategy",
                    "org.springframework.boot.orm.jpa.hibernate.SpringPhysicalNamingStrategy");
            factory.setJpaPropertyMap(properties);
            return factory;
        }

        @Bean
        JpaTransactionManager transactionManager(EntityManagerFactory factory) {
            return new JpaTransactionManager(factory);
        }
    }
}

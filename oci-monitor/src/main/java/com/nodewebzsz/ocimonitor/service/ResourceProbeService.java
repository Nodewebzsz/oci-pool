package com.nodewebzsz.ocimonitor.service;

import com.nodewebzsz.dao.entity.InstanceDetails;
import com.nodewebzsz.dao.entity.ResourceProbeCredential;
import com.nodewebzsz.dao.repository.OracleInstanceDetailRepository;
import com.nodewebzsz.dao.repository.ResourceProbeCredentialRepository;
import com.nodewebzsz.ocicommon.utils.AesUtils;
import lombok.Getter;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.security.SecureRandom;
import java.util.Base64;
import java.util.Date;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.TimeUnit;
import java.util.function.Supplier;
import java.util.regex.Pattern;

@Service
@RequiredArgsConstructor
public class ResourceProbeService {
    public static final String AGENT = "agent";
    public static final String LEGACY = "legacy";

    private static final long INSTALL_LIFETIME_MS = TimeUnit.MINUTES.toMillis(10);
    private static final long PENDING_LIFETIME_MS = TimeUnit.HOURS.toMillis(24);
    private static final Pattern BEARER = Pattern.compile("Bearer [A-Za-z0-9_-]{43}", Pattern.CASE_INSENSITIVE);

    private final ResourceProbeCredentialRepository credentials;
    private final OracleInstanceDetailRepository instances;
    private final SecureRandom random = new SecureRandom();

    @Transactional
    public InstallTicket issueInstallTicket(Long id, String format) {
        if (!AGENT.equals(format) && !LEGACY.equals(format)) {
            throw new IllegalArgumentException("Unknown probe script format");
        }
        ResourceProbeCredential credential = findOrCreate(lockInstanceForInstallation(id));
        String ticket = newToken();
        long expiresAt = System.currentTimeMillis() + INSTALL_LIFETIME_MS;
        credential.setInstallHash(AesUtils.sha256Hex(ticket));
        credential.setInstallFormat(format);
        credential.setInstallExpiresAt(expiresAt);
        credentials.save(credential);
        return new InstallTicket(ticket, expiresAt);
    }

    @Transactional
    public <T> T redeemInstallTicket(String authorization, DownloadGenerator<T> generator) {
        String hash = bearerHash(authorization);
        InstanceDetails instance = lockInstance(credentials.findInstanceForInstall(hash));
        ResourceProbeCredential credential = requireBoundCredential(instance);
        long now = System.currentTimeMillis();
        if (!hash.equals(credential.getInstallHash()) || credential.getInstallExpiresAt() == null
                || credential.getInstallExpiresAt() <= now) {
            throw new ResourceProbeAuthorizationException();
        }
        String format = credential.getInstallFormat();
        String token = setPending(credential, format);
        clearInstallTicket(credential);
        return generator.generate(format, instance.getInstanceId(), token);
    }

    @Transactional
    public String issueAgentCredential(Long id) {
        ResourceProbeCredential credential = findOrCreate(lockInstanceForInstallation(id));
        String token = setPending(credential, AGENT);
        clearInstallTicket(credential);
        credentials.save(credential);
        return token;
    }

    @Transactional
    public void abandonAgentCredential(Long id, String token) {
        instances.lockById(id).ifPresent(instance -> credentials.findById(id).ifPresent(credential -> {
            // Keep an already confirmed installation if the SSH response was lost after reporting.
            if (AesUtils.sha256Hex(token).equals(credential.getPendingHash())) {
                clearPending(credential);
            }
        }));
    }

    @Transactional
    public void revoke(Long id) {
        instances.lockById(id).ifPresent(instance -> {
            credentials.findById(id).ifPresent(credentials::delete);
            instances.updateProbeState(id, false, null);
        });
    }

    @Transactional
    public void markAgentInstalled(Long id, String token) {
        InstanceDetails instance = lockInstanceForInstallation(id);
        ResourceProbeCredential credential = requireBoundCredential(instance);
        String hash = AesUtils.sha256Hex(token);
        if (hash.equals(credential.getActiveHash()) || hash.equals(credential.getPendingHash())) {
            instances.updateProbeState(id, true, instance.getLastHeartbeat());
        }
    }

    @Transactional
    public <T> AcceptedReport<T> acceptReport(String authorization, String cloudInstanceId,
                                             String format, Supplier<T> saveReport) {
        String hash = bearerHash(authorization);
        InstanceDetails instance = lockInstance(credentials.findInstanceForReport(hash));
        ResourceProbeCredential credential = requireBoundCredential(instance);
        long now = System.currentTimeMillis();
        if (!instance.getInstanceId().equals(cloudInstanceId)) {
            throw new ResourceProbeAuthorizationException();
        }
        if (hash.equals(credential.getPendingHash())) {
            if (!format.equals(credential.getPendingFormat()) || credential.getPendingExpiresAt() == null
                    || credential.getPendingExpiresAt() <= now) {
                throw new ResourceProbeAuthorizationException();
            }
            credential.setActiveHash(hash);
            credential.setActiveFormat(format);
            clearPending(credential);
        } else if (!hash.equals(credential.getActiveHash()) || !format.equals(credential.getActiveFormat())) {
            throw new ResourceProbeAuthorizationException();
        }
        T result = saveReport.get();
        Long previousReport = credential.getLastAuthenticatedReportAt();
        long reportTime = previousReport == null ? now : Math.max(now, previousReport + 1);
        credential.setLastAuthenticatedReportAt(reportTime);
        instances.updateProbeState(instance.getId(), true, new Date(reportTime));
        return new AcceptedReport<>(result, status(true, credential, now));
    }

    @Transactional(readOnly = true)
    public Map<Long, ResourceProbeCredential> credentialsFor(List<Long> ids) {
        Map<Long, ResourceProbeCredential> byId = new HashMap<>();
        credentials.findAllById(ids).forEach(value -> byId.put(value.getInstanceId(), value));
        return byId;
    }

    @Transactional(readOnly = true)
    public ProbeStatus statusFor(Long id) {
        InstanceDetails instance = instances.findById(id)
                .orElseThrow(() -> new IllegalArgumentException("VPS instance not found"));
        return status(instance.getMonitorInstalled(), instance.getInstanceId(), credentials.findById(id).orElse(null));
    }

    public static ProbeStatus status(Boolean installed, String cloudInstanceId, ResourceProbeCredential credential) {
        if (credential != null && !credential.getCloudInstanceId().equals(cloudInstanceId)) {
            credential = null;
        }
        return status(installed, credential, System.currentTimeMillis());
    }

    private static ProbeStatus status(Boolean installed, ResourceProbeCredential credential, long now) {
        if (credential != null) {
            Long lastReport = credential.getLastAuthenticatedReportAt();
            if (credential.getPendingHash() != null && credential.getPendingExpiresAt() != null
                    && credential.getPendingExpiresAt() > now) {
                return new ProbeStatus("awaiting_report", lastReport);
            }
            if (credential.getActiveHash() != null && lastReport != null) {
                return new ProbeStatus("verified", lastReport);
            }
        }
        return new ProbeStatus(Boolean.TRUE.equals(installed) ? "upgrade_required" : "not_installed", null);
    }

    private InstanceDetails lockInstance(Optional<Long> id) {
        return id.flatMap(instances::lockById).orElseThrow(ResourceProbeAuthorizationException::new);
    }

    private InstanceDetails lockInstanceForInstallation(Long id) {
        return instances.lockById(id)
                .filter(instance -> instance.getInstanceId() != null && !instance.getInstanceId().trim().isEmpty())
                .orElseThrow(() -> new IllegalArgumentException("VPS instance not found"));
    }

    private ResourceProbeCredential findOrCreate(InstanceDetails instance) {
        ResourceProbeCredential credential =
                credentials.findById(instance.getId()).orElseGet(ResourceProbeCredential::new);
        if (!instance.getInstanceId().equals(credential.getCloudInstanceId())) {
            credential.setInstanceId(instance.getId());
            credential.setCloudInstanceId(instance.getInstanceId());
            credential.setActiveHash(null);
            credential.setActiveFormat(null);
            credential.setLastAuthenticatedReportAt(null);
            clearPending(credential);
            clearInstallTicket(credential);
        }
        return credential;
    }

    private ResourceProbeCredential requireBoundCredential(InstanceDetails instance) {
        return credentials.findById(instance.getId())
                .filter(credential -> credential.getCloudInstanceId().equals(instance.getInstanceId()))
                .orElseThrow(ResourceProbeAuthorizationException::new);
    }

    private String setPending(ResourceProbeCredential credential, String format) {
        String token = newToken();
        credential.setPendingHash(AesUtils.sha256Hex(token));
        credential.setPendingFormat(format);
        credential.setPendingExpiresAt(System.currentTimeMillis() + PENDING_LIFETIME_MS);
        return token;
    }

    private static void clearPending(ResourceProbeCredential credential) {
        credential.setPendingHash(null);
        credential.setPendingFormat(null);
        credential.setPendingExpiresAt(null);
    }

    private static void clearInstallTicket(ResourceProbeCredential credential) {
        credential.setInstallHash(null);
        credential.setInstallFormat(null);
        credential.setInstallExpiresAt(null);
    }

    private String newToken() {
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    private static String bearerHash(String authorization) {
        if (authorization == null || !BEARER.matcher(authorization).matches()) {
            throw new ResourceProbeAuthorizationException();
        }
        return AesUtils.sha256Hex(authorization.substring(7));
    }

    @FunctionalInterface
    public interface DownloadGenerator<T> {
        T generate(String format, String instanceId, String token);
    }

    @Getter
    @RequiredArgsConstructor
    public static final class InstallTicket {
        private final String token;
        private final long expiresAt;
    }

    @Getter
    @RequiredArgsConstructor
    public static final class AcceptedReport<T> {
        private final T result;
        private final ProbeStatus status;
    }

    @Getter
    @RequiredArgsConstructor
    public static final class ProbeStatus {
        private final String state;
        private final Long lastAuthenticatedReportAt;
    }
}

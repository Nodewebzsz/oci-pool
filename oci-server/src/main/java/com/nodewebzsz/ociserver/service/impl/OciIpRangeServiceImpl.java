package com.nodewebzsz.ociserver.service.impl;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.github.benmanes.caffeine.cache.Cache;
import com.github.benmanes.caffeine.cache.Caffeine;
import com.google.common.net.InetAddresses;
import com.nodewebzsz.ociserver.pojo.response.OciIpRange;
import com.nodewebzsz.ociserver.service.OciIpRangeService;
import com.nodewebzsz.ociserver.service.SystemKVStoreService;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionOperations;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.client.RestTemplate;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.stream.Collectors;

import static com.nodewebzsz.ocicommon.cache.CacheConstants.ALL_IP_RANGES_KEY;

@Service
@Slf4j
public class OciIpRangeServiceImpl implements OciIpRangeService {
    private static final String OCI_IP_URL = "https://docs.oracle.com/en-us/iaas/tools/public_ip_ranges.json";
    private static final String STORE_KEY = "oci.public-ip-ranges.snapshot";
    private static final Duration TTL = Duration.ofHours(12);

    private final RestTemplate restTemplate;
    private final SystemKVStoreService store;
    private final Clock clock;
    private final TransactionOperations writeTransaction;
    private final ObjectMapper json = new ObjectMapper();
    private final Cache<String, Snapshot> memory = Caffeine.newBuilder().maximumSize(1).expireAfterWrite(TTL).build();

    @Autowired
    public OciIpRangeServiceImpl(RestTemplate restTemplate, SystemKVStoreService store,
                                 PlatformTransactionManager transactions) {
        this(restTemplate, store, Clock.systemUTC(), independentWrite(transactions));
    }

    OciIpRangeServiceImpl(RestTemplate restTemplate, SystemKVStoreService store, Clock clock) {
        this(restTemplate, store, clock, TransactionOperations.withoutTransaction());
    }

    private OciIpRangeServiceImpl(RestTemplate restTemplate, SystemKVStoreService store, Clock clock,
                                  TransactionOperations writeTransaction) {
        this.restTemplate = restTemplate;
        this.store = store;
        this.clock = clock;
        this.writeTransaction = writeTransaction;
    }

    private static TransactionTemplate independentWrite(PlatformTransactionManager transactions) {
        TransactionTemplate template = new TransactionTemplate(transactions);
        template.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return template;
    }

    @Override
    public List<OciIpRange> getAllIpRanges() {
        Snapshot cached = memory.getIfPresent(ALL_IP_RANGES_KEY);
        if (isFresh(cached)) {
            return copyRanges(cached);
        }
        synchronized (this) {
            cached = memory.getIfPresent(ALL_IP_RANGES_KEY);
            if (isFresh(cached)) {
                return copyRanges(cached);
            }
            Snapshot stored = readSnapshot();
            if (isFresh(stored)) {
                memory.put(ALL_IP_RANGES_KEY, stored);
                return copyRanges(stored);
            }
            return refresh(stored != null ? stored : cached);
        }
    }

    @Override
    public synchronized List<OciIpRange> updateIpRangesFromRemote() {
        Snapshot cached = memory.getIfPresent(ALL_IP_RANGES_KEY);
        return refresh(cached != null ? cached : readSnapshot());
    }

    private List<OciIpRange> refresh(Snapshot fallback) {
        try {
            JsonNode feed = json.readTree(restTemplate.getForObject(OCI_IP_URL, String.class));
            Instant fetchedAt = clock.instant();
            JsonNode regions = feed == null ? null : feed.get("regions");
            Snapshot candidate = snapshot(regions, fetchedAt);
            ObjectNode record = json.createObjectNode();
            record.put("fetchedAt", fetchedAt.toString());
            record.set("regions", regions);
            // Persist the payload and fetch time together. Publish to memory after the DB write returns.
            writeTransaction.executeWithoutResult(transaction ->
                    store.saveOrUpdate(STORE_KEY, record.toString(), "Oracle public OCI IP ranges"));
            memory.put(ALL_IP_RANGES_KEY, candidate);
            return copyRanges(candidate);
        } catch (RuntimeException | JsonProcessingException error) {
            log.warn("刷新 OCI 公网 IP 段失败，保留上次成功快照", error);
            return copyRanges(fallback);
        }
    }

    private Snapshot readSnapshot() {
        try {
            String stored = store.getValue(STORE_KEY);
            if (stored == null) {
                return null;
            }
            JsonNode record = json.readTree(stored);
            return snapshot(record.get("regions"), Instant.parse(record.path("fetchedAt").asText()));
        } catch (RuntimeException | JsonProcessingException error) {
            log.warn("读取 OCI 公网 IP 段快照失败", error);
            return null;
        }
    }

    private Snapshot snapshot(JsonNode regions, Instant fetchedAt) {
        if (regions == null || !regions.isArray()) {
            throw new IllegalArgumentException("OCI 公网 IP 段缺少 regions");
        }
        List<OciIpRange> ranges = new ArrayList<>();
        LocalDateTime lastUpdated = LocalDateTime.ofInstant(fetchedAt, ZoneOffset.UTC);
        for (JsonNode region : regions) {
            String name = region.path("region").asText().trim().toLowerCase(Locale.ROOT);
            JsonNode cidrs = region.path("cidrs");
            if (name.isEmpty() || !cidrs.isArray()) {
                throw new IllegalArgumentException("OCI 公网 IP 段包含无效的区域");
            }
            for (JsonNode entry : cidrs) {
                JsonNode tags = entry.path("tags");
                if (!tags.isArray()) {
                    throw new IllegalArgumentException("OCI 公网 IP 段缺少 tags");
                }
                boolean isOci = false;
                for (JsonNode tag : tags) {
                    isOci |= "OCI".equals(tag.asText());
                }
                if (isOci) {
                    String cidr = entry.path("cidr").asText();
                    validateCidr(cidr);
                    OciIpRange range = new OciIpRange();
                    range.setRegion(name);
                    range.setCidr(cidr);
                    range.setLastUpdated(lastUpdated);
                    ranges.add(range);
                }
            }
        }
        if (ranges.isEmpty()) {
            throw new IllegalArgumentException("OCI 公网 IP 段为空");
        }
        return new Snapshot(fetchedAt, ranges);
    }

    private static void validateCidr(String cidr) {
        int separator = cidr.indexOf('/');
        if (separator < 1) {
            throw new IllegalArgumentException("无效的 OCI 公网 IP 段");
        }
        int prefixLength = Integer.parseInt(cidr.substring(separator + 1));
        int addressBits = InetAddresses.forString(cidr.substring(0, separator)).getAddress().length * Byte.SIZE;
        if (prefixLength < 0 || prefixLength > addressBits) {
            throw new IllegalArgumentException("无效的 OCI 公网 IP 段掩码");
        }
    }

    private boolean isFresh(Snapshot snapshot) {
        return snapshot != null && clock.instant().isBefore(snapshot.fetchedAt.plus(TTL));
    }

    private static List<OciIpRange> copyRanges(Snapshot snapshot) {
        if (snapshot == null) {
            return new ArrayList<>();
        }
        return snapshot.ranges.stream().map(range -> {
            OciIpRange copy = new OciIpRange();
            copy.setRegion(range.getRegion());
            copy.setCidr(range.getCidr());
            copy.setLastUpdated(range.getLastUpdated());
            return copy;
        }).collect(Collectors.toList());
    }

    @Override
    public synchronized void clearCache() {
        memory.invalidateAll();
    }

    @Override
    public List<String> findCidrsByRegionAndCidrIn(String region, List<String> cidrList) {
        if (region == null || cidrList == null || cidrList.isEmpty()) {
            return Collections.emptyList();
        }
        return getAllIpRanges().stream()
                .filter(range -> region.equals(range.getRegion()))
                .map(OciIpRange::getCidr)
                .filter(cidrList::contains)
                .collect(Collectors.toList());
    }

    private static final class Snapshot {
        private final Instant fetchedAt;
        private final List<OciIpRange> ranges;

        private Snapshot(Instant fetchedAt, List<OciIpRange> ranges) {
            this.fetchedAt = fetchedAt;
            this.ranges = ranges;
        }
    }
}

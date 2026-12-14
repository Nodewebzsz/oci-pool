package com.nodewebzsz.ociserver.service.quota;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ociserver.config.ProxyContext;
import com.nodewebzsz.ociserver.utils.oracle.OciLimitsUtils;
import com.nodewebzsz.ociserver.utils.oracle.OciUtils;
import com.oracle.bmc.auth.SimpleAuthenticationDetailsProvider;
import com.oracle.bmc.identity.IdentityClient;
import com.oracle.bmc.identity.model.AvailabilityDomain;
import com.oracle.bmc.limits.LimitsClient;
import com.oracle.bmc.limits.model.LimitValueSummary;
import com.oracle.bmc.limits.model.ResourceAvailability;
import com.oracle.bmc.limits.requests.GetResourceAvailabilityRequest;
import com.oracle.bmc.limits.requests.ListLimitValuesRequest;
import com.oracle.bmc.limits.responses.ListLimitValuesResponse;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Open SDK clients lazily so a database hit needs neither a private key nor a proxy probe. */
class QuotaSource implements AutoCloseable {
    private final Tenant tenant;
    private final String service;
    private LimitsClient limits;
    private SimpleAuthenticationDetailsProvider provider;
    int calls;

    QuotaSource(Tenant tenant, String service) {
        this.tenant = tenant;
        this.service = service;
    }

    private SimpleAuthenticationDetailsProvider provider() {
        if (provider == null) provider = OciUtils.getProvider(tenant);
        return provider;
    }

    private LimitsClient client() {
        if (limits == null) {
            SimpleAuthenticationDetailsProvider credentials = provider();
            limits = LimitsClient.builder().clientConfigurator(ProxyContext.get()).build(credentials);
        }
        return limits;
    }

    void catalog(QuotaSnapshot snapshot) {
        Map<String, QuotaSnapshot.Definition> names = new LinkedHashMap<>();
        Set<String> cursors = new HashSet<>();
        String page = null;
        do {
            ListLimitValuesRequest request = ListLimitValuesRequest.builder().compartmentId(tenant.getTenancy())
                    .serviceName(service).page(page).build();
            LimitsClient client = client();
            calls++;
            ListLimitValuesResponse response = client.listLimitValues(request);
            for (LimitValueSummary item : response.getItems()) {
                QuotaSnapshot.Definition definition = names.computeIfAbsent(item.getName(), key -> new QuotaSnapshot.Definition());
                definition.perDomain |= item.getAvailabilityDomain() != null;
                definition.positive |= item.getValue() != null && item.getValue() > 0;
            }
            page = response.getOpcNextPage();
            if (page != null && !cursors.add(page)) throw new IllegalStateException("Repeated OCI quota page");
        } while (page != null);

        // Publish only complete catalogs. Failed pagination must not erase earlier good data.
        snapshot.definitions = names;
    }

    void domains(QuotaSnapshot snapshot) {
        List<String> domains = new ArrayList<>();
        SimpleAuthenticationDetailsProvider credentials = provider();
        try (IdentityClient identity = IdentityClient.builder().clientConfigurator(ProxyContext.get()).build(credentials)) {
            calls++;
            for (AvailabilityDomain ad : OciLimitsUtils.listAvailabilityDomains(identity, tenant.getTenancy())) {
                domains.add(ad.getName());
            }
            if (domains.isEmpty()) throw new IllegalStateException("Missing OCI availability domains");
        }
        snapshot.domains = domains;
    }

    ResourceAvailability availability(String name, String domain) {
        GetResourceAvailabilityRequest request = GetResourceAvailabilityRequest.builder()
                .compartmentId(tenant.getTenancy()).serviceName(service).limitName(name)
                .availabilityDomain(domain.isEmpty() ? null : domain).build();
        LimitsClient client = client();
        calls++;
        return client.getResourceAvailability(request).getResourceAvailability();
    }

    @Override
    public void close() {
        if (limits != null) limits.close();
    }
}

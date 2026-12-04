package com.nodewebzsz.ociserver.utils.oracle;

import com.nodewebzsz.dao.entity.Tenant;
import com.oracle.bmc.identity.model.AvailabilityDomain;
import com.oracle.bmc.limits.LimitsClient;
import com.oracle.bmc.limits.model.ResourceAvailability;
import com.oracle.bmc.limits.requests.GetResourceAvailabilityRequest;
import com.oracle.bmc.limits.responses.GetResourceAvailabilityResponse;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Method;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.atomic.AtomicBoolean;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

class OciLimitsUtilsTest {
    @Test
    void partialAdSummaryRetriesUntilCompleteAndDetachesNestedResults() {
        Tenant tenant = new Tenant();
        tenant.setTenancy("partial-summary-test");
        tenant.setRegionEn("us-phoenix-1");
        LimitsClient client = mock(LimitsClient.class);
        List<AvailabilityDomain> ads = Arrays.asList(
                AvailabilityDomain.builder().name("AD1").build(), AvailabilityDomain.builder().name("AD2").build());
        AtomicBoolean failSecond = new AtomicBoolean(true);
        when(client.getResourceAvailability(any())).thenAnswer(call -> {
            GetResourceAvailabilityRequest req = call.getArgument(0);
            if (req.getAvailabilityDomain() == null) throw new IllegalStateException("requires AD");
            if (failSecond.get() && "AD2".equals(req.getAvailabilityDomain())) throw new IllegalStateException("timeout");
            return GetResourceAvailabilityResponse.builder()
                    .resourceAvailability(ResourceAvailability.builder().used(2L).available(4L).build()).build();
        });
        Callable<Map<String, Object>> load = () ->
                OciLimitsUtils.summarizeAlwaysFree(tenant, client, tenant.getTenancy(), ads);
        Map<String, Object> partial = OciLimitsUtils.getAlwaysFreeSummary(tenant, true, load);
        assertEquals("partial", partial.get("status"));
        assertEquals(false, partial.get("cached"));
        failSecond.set(false);
        Map<String, Object> complete = OciLimitsUtils.getAlwaysFreeSummary(tenant, false, load);
        assertEquals("ok", complete.get("status"));
        assertEquals(false, complete.get("cached"));
        ((Map<?, ?>) complete.get("armCore")).clear();
        Map<String, Object> hit = OciLimitsUtils.getAlwaysFreeSummary(tenant, false, load);
        assertEquals(true, hit.get("cached"));
        assertEquals(4L, ((Map<?, ?>) hit.get("armCore")).get("used"));
    }

    @Test
    void incompleteAdAggregationIsNotReportedAsFound() throws Exception {
        for (String failure : Arrays.asList("exception", "null-resource", "empty-resource")) {
            Map<String, Object> result = summary(failure);
            assertEquals(false, result.get("found"), failure);
            assertEquals(0L, result.get("used"), failure);
            assertEquals(0L, result.get("total"), failure);
            assertNotNull(result.get("error"), failure);
        }
    }

    @Test
    void completeAdAggregationRetainsAllUsageAndCapacity() throws Exception {
        Map<String, Object> result = summary("success");
        assertEquals(true, result.get("found"));
        assertEquals(30L, result.get("used"));
        assertEquals(70L, result.get("available"));
        assertEquals(100L, result.get("total"));
    }

    @SuppressWarnings("unchecked")
    private Map<String, Object> summary(String secondAd) throws Exception {
        LimitsClient client = mock(LimitsClient.class);
        when(client.getResourceAvailability(any(GetResourceAvailabilityRequest.class))).thenAnswer(call -> {
            GetResourceAvailabilityRequest request = call.getArgument(0);
            if (request.getAvailabilityDomain() == null) {
                throw new IllegalArgumentException("AD required");
            }
            ResourceAvailability resource;
            if ("AD1".equals(request.getAvailabilityDomain())) {
                resource = ResourceAvailability.builder().used(10L).available(40L).build();
            } else if ("exception".equals(secondAd)) {
                throw new IllegalStateException("AD2 timed out");
            } else if ("null-resource".equals(secondAd)) {
                resource = null;
            } else if ("empty-resource".equals(secondAd)) {
                resource = ResourceAvailability.builder().build();
            } else {
                resource = ResourceAvailability.builder().used(20L).available(30L).build();
            }
            return GetResourceAvailabilityResponse.builder().resourceAvailability(resource).build();
        });
        List<AvailabilityDomain> ads = Arrays.asList(
                AvailabilityDomain.builder().name("AD1").build(),
                AvailabilityDomain.builder().name("AD2").build());
        Method method = OciLimitsUtils.class.getDeclaredMethod("querySummaryMetric", LimitsClient.class,
                String.class, List.class, String.class, String[].class, long.class, boolean.class);
        method.setAccessible(true);
        return (Map<String, Object>) method.invoke(null, client, "tenancy", ads, "block-storage",
                new String[]{"total-storage-gb"}, 200L, true);
    }
}

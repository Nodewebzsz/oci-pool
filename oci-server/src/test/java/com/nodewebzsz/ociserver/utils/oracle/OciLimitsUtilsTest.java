package com.nodewebzsz.ociserver.utils.oracle;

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

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

class OciLimitsUtilsTest {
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

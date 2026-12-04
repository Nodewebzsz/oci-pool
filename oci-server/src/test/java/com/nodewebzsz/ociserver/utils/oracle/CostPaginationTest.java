package com.nodewebzsz.ociserver.utils.oracle;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.mock.MockDataService;
import com.nodewebzsz.ociserver.pojo.request.CostQueryRequest;
import com.nodewebzsz.ociserver.pojo.response.CloudCostItem;
import com.nodewebzsz.ociserver.service.CostService;
import com.nodewebzsz.ociserver.service.factory.CloudCostServiceFactory;
import com.nodewebzsz.ociserver.service.impl.CloudBusinessServiceImpl;
import com.oracle.bmc.usageapi.Usageapi;
import com.oracle.bmc.usageapi.model.UsageAggregation;
import com.oracle.bmc.usageapi.model.UsageSummary;
import com.oracle.bmc.usageapi.responses.RequestSummarizedUsagesResponse;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class CostPaginationTest {
    @Test
    void failedSecondPageCannotBecomeAZeroBillAndRecoveryReadsBothPages() {
        Usageapi client = mock(Usageapi.class);
        UsageSummary first = UsageSummary.builder().timeUsageStarted(new Date(1000)).skuName("one").build();
        UsageSummary second = UsageSummary.builder().timeUsageStarted(new Date(1000)).skuName("two").build();
        when(client.requestSummarizedUsages(argThat(r -> r != null && r.getPage() == null)))
                .thenReturn(page(first, "next"));
        when(client.requestSummarizedUsages(argThat(r -> r != null && "next".equals(r.getPage()))))
                .thenThrow(new IllegalStateException("429")).thenReturn(page(second, null));
        CloudBusinessServiceImpl service = service(client, "test-bill-pages");
        CostQueryRequest request = request();
        assertFalse(service.queryDailyCost(request).isSuccess());
        List<?> recovered = (List<?>) service.queryDailyCost(request).getData();
        assertEquals(2, recovered.size());
        ((CloudCostItem) recovered.get(0)).setSkuName("changed");
        List<?> cached = (List<?>) service.queryDailyCost(request).getData();
        assertEquals("one", ((CloudCostItem) cached.get(0)).getSkuName());
        assertEquals("two", ((CloudCostItem) cached.get(1)).getSkuName());
        verify(client, times(4)).requestSummarizedUsages(any());
    }

    @Test
    void genuineEmptyFinalPageIsCached() {
        Usageapi client = mock(Usageapi.class);
        when(client.requestSummarizedUsages(any())).thenReturn(RequestSummarizedUsagesResponse.builder()
                .usageAggregation(UsageAggregation.builder().items(Collections.emptyList()).build()).build());
        CloudBusinessServiceImpl service = service(client, "test-bill-zero");
        for (int i = 0; i < 2; i++) {
            ApiResponse bill = service.queryDailyCost(request());
            assertTrue(bill.isSuccess());
            assertEquals(Collections.emptyList(), bill.getData());
        }
        verify(client).requestSummarizedUsages(any());
    }

    private CostQueryRequest request() {
        CostQueryRequest request = new CostQueryRequest();
        request.setTenantId("884");
        request.setStartDate("2026-01-01");
        request.setEndDate("2026-01-31");
        return request;
    }

    private CloudBusinessServiceImpl service(Usageapi client, String tenancy) {
        Tenant tenant = new Tenant();
        tenant.setId(884L);
        tenant.setTenancy(tenancy);
        tenant.setCloudType(1);
        TenantRepository repo = mock(TenantRepository.class);
        when(repo.findById(884L)).thenReturn(Optional.of(tenant));
        CostService costs = mock(CostService.class);
        when(costs.queryCustomCost(any(), anyString(), anyString())).thenAnswer(call -> CostUtils.queryPages(client, null));
        CloudCostServiceFactory factory = mock(CloudCostServiceFactory.class);
        when(factory.get(any())).thenReturn(costs);
        CloudBusinessServiceImpl service = new CloudBusinessServiceImpl();
        ReflectionTestUtils.setField(service, "tenantRepository", repo);
        ReflectionTestUtils.setField(service, "cloudCostServiceFactory", factory);
        ReflectionTestUtils.setField(service, "mockDataService", mock(MockDataService.class));
        return service;
    }

    private RequestSummarizedUsagesResponse page(UsageSummary item, String cursor) {
        return RequestSummarizedUsagesResponse.builder().opcNextPage(cursor)
                .usageAggregation(UsageAggregation.builder().items(Collections.singletonList(item)).build()).build();
    }
}

package com.nodewebzsz.ociai.utils;

import com.nodewebzsz.dao.entity.Tenant;
import com.oracle.bmc.generativeai.GenerativeAi;
import com.oracle.bmc.generativeai.model.ModelCapability;
import com.oracle.bmc.generativeai.model.ModelCollection;
import com.oracle.bmc.generativeai.model.ModelSummary;
import com.oracle.bmc.generativeai.responses.ListModelsResponse;
import org.junit.jupiter.api.Test;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class ModelPaginationTest {
    @Test
    void secondPageFailureClosesClientAndNextReadRecoversBothPages() throws Exception {
        GenerativeAi client = mock(GenerativeAi.class);
        OciAiChatUtils utils = new OciAiChatUtils() {
            @Override protected GenerativeAi openModelClient(Tenant tenant) { return client; }
        };
        Tenant tenant = new Tenant();
        tenant.setTenancy("model-pagination-test");
        tenant.setRegionEn("us-chicago-1");
        when(client.listModels(argThat(r -> r != null && r.getPage() == null))).thenReturn(page("one", "next"));
        when(client.listModels(argThat(r -> r != null && "next".equals(r.getPage()))))
                .thenThrow(new IllegalStateException("429")).thenReturn(page("two", null));
        assertThrows(IllegalStateException.class, () -> utils.getAllAvailableModels(tenant, true));
        verify(client).close();
        List<ModelSummary> models = utils.getAllAvailableModels(tenant);
        assertEquals(Arrays.asList("one", "two"), Arrays.asList(models.get(0).getId(), models.get(1).getId()));
        models.get(0).getTimeCreated().setTime(0);
        assertEquals(1234, utils.getAllAvailableModels(tenant).get(0).getTimeCreated().getTime());
        verify(client, times(2)).close();
    }

    @Test
    void malformedSecondPageIsRejectedAndOptionalModelMetadataIsSafe() {
        GenerativeAi client = mock(GenerativeAi.class);
        ListModelsResponse malformed = ListModelsResponse.builder().build();
        ModelSummary unknownCapabilities = ModelSummary.builder().id("unknown").build();
        ModelSummary chat = ModelSummary.builder().id("chat").capabilities(Collections.singletonList(ModelCapability.Chat)).build();
        ListModelsResponse recovered = ListModelsResponse.builder().modelCollection(ModelCollection.builder()
                .items(Arrays.asList(null, unknownCapabilities, chat)).build()).build();
        when(client.listModels(argThat(r -> r != null && r.getPage() == null))).thenReturn(page("first", "next"));
        when(client.listModels(argThat(r -> r != null && "next".equals(r.getPage()))))
                .thenReturn(malformed, recovered);
        assertThrows(NullPointerException.class, () -> OciAiChatUtils.queryActiveModelsWithClient(client, "compartment"));
        List<ModelSummary> models = OciAiChatUtils.queryActiveModelsWithClient(client, "compartment");
        assertEquals(2, models.size());
        assertEquals("chat", models.get(1).getId());
    }

    private ListModelsResponse page(String id, String cursor) {
        ModelSummary model = ModelSummary.builder().id(id).timeCreated(new java.util.Date(1234))
                .capabilities(Collections.singletonList(ModelCapability.Chat)).build();
        return ListModelsResponse.builder().opcNextPage(cursor)
                .modelCollection(ModelCollection.builder().items(Collections.singletonList(model)).build()).build();
    }
}

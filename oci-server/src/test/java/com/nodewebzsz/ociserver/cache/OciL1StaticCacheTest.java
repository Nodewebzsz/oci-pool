package com.nodewebzsz.ociserver.cache;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ociai.utils.OciAiChatUtils;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.oracle.bmc.generativeai.model.ModelCapability;
import com.oracle.bmc.generativeai.model.ModelSummary;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.Collections;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;

/**
 * 阶段 2（L1 静态字典缓存与遗留问题修复）单元测试
 */
class OciL1StaticCacheTest {

    @BeforeEach
    void setUp() {
        OciApiCacheManager.setGlobal(new OciApiCacheManager(0L, System::currentTimeMillis));
    }

    @AfterEach
    void tearDown() {
        OciApiCacheManager.global().clearAll();
        OciApiCacheManager.setGlobal(new OciApiCacheManager());
    }

    @Test
    void genAiModelsCacheHitsAndSupportsForceRefresh() {
        AtomicInteger upstreamCalls = new AtomicInteger(0);
        OciAiChatUtils utils = new OciAiChatUtils() {
            @Override
            protected List<ModelSummary> fetchAvailableModelsFromOci(Tenant tenant) {
                int c = upstreamCalls.incrementAndGet();
                ModelSummary m = ModelSummary.builder()
                        .id("model-" + c)
                        .displayName("Llama-" + c)
                        .capabilities(Collections.singletonList(ModelCapability.Chat))
                        .build();
                return Collections.singletonList(m);
            }
        };

        Tenant tenant = new Tenant();
        tenant.setId(101L);
        tenant.setTenancy("ocid1.tenancy.ai");
        tenant.setRegionEn("us-chicago-1");

        List<ModelSummary> first = utils.getAllAvailableModels(tenant, false);
        List<ModelSummary> second = utils.getAllAvailableModels(tenant, false);
        assertEquals(1, upstreamCalls.get());
        assertEquals("model-1", first.get(0).getId());
        assertEquals("model-1", second.get(0).getId());

        // 强制刷新
        List<ModelSummary> refreshed = utils.getAllAvailableModels(tenant, true);
        assertEquals(2, upstreamCalls.get());
        assertEquals("model-2", refreshed.get(0).getId());

        // 驱逐后重拉
        OciApiCacheManager.global().evictByTenancy("ocid1.tenancy.ai", OciCacheDomain.GENAI_MODELS);
        List<ModelSummary> afterEvict = utils.getAllAvailableModels(tenant, false);
        assertEquals(3, upstreamCalls.get());
        assertEquals("model-3", afterEvict.get(0).getId());
    }
}

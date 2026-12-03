package com.nodewebzsz.ociserver.controller;

import com.nodewebzsz.ociserver.pojo.request.DDRequest;
import com.nodewebzsz.ociserver.service.QuickDdService;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.http.MediaType;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class OciQuickDdSseControllerTest {
    private MockMvc mvc;
    private QuickDdService service;
    private SseEmitter emitter;

    @BeforeEach
    void setUp() throws Exception {
        OciController controller = new OciController();
        service = mock(QuickDdService.class);
        ReflectionTestUtils.setField(controller, "quickDdService", service);
        ReflectionTestUtils.setField(controller, "systemConfigService", mock(SystemConfigService.class));
        emitter = new SseEmitter();
        emitter.send(SseEmitter.event().name("log").data("started"));
        when(service.quickDdSse(any(DDRequest.class))).thenReturn(emitter);
        mvc = MockMvcBuilders.standaloneSetup(controller).build();
    }

    @Test
    void postAcceptsPasswordOnlyFromJsonAndStreamsWithProxyHeaders() throws Exception {
        MvcResult result = mvc.perform(post("/oci/instance/quickDD")
                        .contentType(MediaType.APPLICATION_JSON)
                        .accept(MediaType.TEXT_EVENT_STREAM)
                        .content("{\"instanceId\":\"42\",\"osType\":\"debian\",\"osVersion\":\"12\",\"ddPassword\":\"fake&password?秘密\"}"))
                .andExpect(status().isOk())
                .andExpect(request().asyncStarted())
                .andExpect(header().string("X-Accel-Buffering", "no"))
                .andExpect(header().string("Cache-Control", "no-cache"))
                .andExpect(content().contentTypeCompatibleWith(MediaType.TEXT_EVENT_STREAM))
                .andReturn();
        assertNull(result.getRequest().getQueryString());
        ArgumentCaptor<DDRequest> captured = ArgumentCaptor.forClass(DDRequest.class);
        verify(service).quickDdSse(captured.capture());
        assertEquals("42", captured.getValue().getInstanceId());
        assertEquals("debian", captured.getValue().getOsType());
        assertEquals("12", captured.getValue().getOsVersion());
        assertEquals("fake&password?秘密", captured.getValue().getDdPassword());
        emitter.complete();
        mvc.perform(asyncDispatch(result)).andExpect(status().isOk());
    }

    @Test
    void getRemainsCompatibleWithExistingClients() throws Exception {
        MvcResult result = mvc.perform(get("/oci/instance/quickDD")
                        .param("instanceId", "42").param("osType", "debian")
                        .param("osVersion", "12").param("ddPassword", "fake-legacy-password")
                        .accept(MediaType.TEXT_EVENT_STREAM))
                .andExpect(status().isOk())
                .andExpect(request().asyncStarted())
                .andExpect(header().string("X-Accel-Buffering", "no"))
                .andExpect(header().string("Cache-Control", "no-cache"))
                .andReturn();
        ArgumentCaptor<DDRequest> captured = ArgumentCaptor.forClass(DDRequest.class);
        verify(service).quickDdSse(captured.capture());
        assertEquals("fake-legacy-password", captured.getValue().getDdPassword());
        emitter.complete();
        mvc.perform(asyncDispatch(result)).andExpect(status().isOk());
    }
}

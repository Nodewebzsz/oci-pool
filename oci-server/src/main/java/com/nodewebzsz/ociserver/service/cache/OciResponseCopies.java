package com.nodewebzsz.ociserver.service.cache;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.util.Map;

/** Detach the nested maps and lists in a cached resource response before exposing it to callers. */
public final class OciResponseCopies {
    private static final ObjectMapper MAPPER = new ObjectMapper();
    private static final TypeReference<Map<String, Object>> MAP = new TypeReference<Map<String, Object>>() {};

    private OciResponseCopies() {}

    public static Map<String, Object> map(Map<String, Object> value) {
        return MAPPER.convertValue(value, MAP);
    }
}

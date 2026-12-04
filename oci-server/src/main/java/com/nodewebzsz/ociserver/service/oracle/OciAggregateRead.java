package com.nodewebzsz.ociserver.service.oracle;

import lombok.extern.slf4j.Slf4j;

import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.function.Supplier;

/** Completeness of the subqueries contributing to one resource response. */
@Slf4j
final class OciAggregateRead {
    private boolean partial;

    <T> List<T> list(String operation, Supplier<List<T>> load) {
        try {
            return Objects.requireNonNull(load.get(), "Missing OCI items");
        } catch (RuntimeException e) {
            failed(operation, e);
            return Collections.emptyList();
        }
    }

    void failed(String operation, Exception error) {
        partial = true;
        log.debug("Incomplete OCI aggregate at {}: {}", operation, error.getMessage());
    }

    void annotate(Map<String, Object> result) {
        if (partial) result.put("partial", true);
    }
}

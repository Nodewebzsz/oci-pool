package com.nodewebzsz.ocicommon.utils;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import java.util.function.Function;

/** Collect an OCI listing only after its final response page has been validated. */
public final class OciPages {
    private OciPages() {}

    public static <R, T> List<T> all(Function<String, R> fetch, Function<R, List<T>> items,
                                     Function<R, String> nextPage) {
        List<T> result = new ArrayList<>();
        Set<String> seen = new HashSet<>();
        String page = null;
        do {
            R response = Objects.requireNonNull(fetch.apply(page), "Missing OCI page");
            result.addAll(Objects.requireNonNull(items.apply(response), "Missing OCI items"));
            page = nextPage.apply(response);
            if (page != null && !seen.add(page)) {
                throw new IllegalStateException("OCI returned a repeated page token");
            }
        } while (page != null);
        return result;
    }
}

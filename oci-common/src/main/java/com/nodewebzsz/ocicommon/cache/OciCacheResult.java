package com.nodewebzsz.ocicommon.cache;

/**
 * OCI API 缓存读取结果包装，附带是否命中缓存与缓存写入时间戳
 */
public final class OciCacheResult<T> {

    private final T value;
    private final boolean cached;
    private final long cachedAtMs;

    public OciCacheResult(T value, boolean cached, long cachedAtMs) {
        this.value = value;
        this.cached = cached;
        this.cachedAtMs = cachedAtMs;
    }

    public T getValue() {
        return value;
    }

    public boolean isCached() {
        return cached;
    }

    public long getCachedAtMs() {
        return cachedAtMs;
    }
}

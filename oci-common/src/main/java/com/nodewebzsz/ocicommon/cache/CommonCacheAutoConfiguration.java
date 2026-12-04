package com.nodewebzsz.ocicommon.cache;

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.cache.CacheManager;
import org.springframework.cache.annotation.EnableCaching;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Primary;

/**
* 缓存bean初始化
*/
@Configuration
@ConditionalOnProperty(name = "spring.cache.type", havingValue = "caffeine")
@EnableCaching
public class CommonCacheAutoConfiguration {

    @Bean
    @Primary
    public CacheManager cacheManager() {
        return CacheManagerFactory.createDefault(CacheConstants.CACHE_NAMES);
    }


    @Bean("cacheManagerNetwork")
    public CacheManager cacheManagerNetwork() {
        return CacheManagerFactory.createLongTerm(CacheConstants.OCI_NET_WORK_KEY);
    }

    @Bean
    public CacheService cacheService(CacheManager cacheManager) {
        return new CacheService(cacheManager);
    }

    /**
     * 注册 OCI API 分级缓存管理器并同步绑定到静态桥接入口，供 Service 与 Oci*Utils 共享同一实例
     */
    @Bean
    public OciApiCacheManager ociApiCacheManager() {
        OciApiCacheManager manager = new OciApiCacheManager();
        OciApiCacheManager.setGlobal(manager);
        return manager;
    }
}

package com.nodewebzsz.ociserver.controller;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.nodewebzsz.ociserver.service.quota.QuotaStore;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import java.util.Map;

@RestController
@RequestMapping("/api/system/quota-cache")
public class QuotaCacheController {
    private final QuotaStore store;
    private final TenantRepository tenants;

    public QuotaCacheController(QuotaStore store, TenantRepository tenants) {
        this.store = store;
        this.tenants = tenants;
    }

    @GetMapping
    public Map<String, Object> stats() {
        return store.stats();
    }

    @PostMapping
    public Map<String, Object> configure(@RequestBody QuotaStore.Settings settings) {
        try {
            store.configure(settings);
        } catch (IllegalArgumentException invalid) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, invalid.getMessage());
        }
        return store.stats();
    }

    public static class ClearRequest {
        public Long tenantId;
        public boolean all;
    }

    @PostMapping("/clear")
    public Map<String, Object> clear(@RequestBody ClearRequest request) {
        if (request.all == (request.tenantId != null)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "请选择清理范围");
        }
        if (request.all) {
            store.clear(null);
        } else {
            Tenant tenant = tenants.findById(request.tenantId)
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "租户不存在"));
            OciPermissions.require(tenant, "BASIC_READ");
            store.clear(OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId()));
        }
        return store.stats();
    }
}

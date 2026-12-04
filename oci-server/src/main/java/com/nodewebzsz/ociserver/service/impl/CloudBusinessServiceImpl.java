package com.nodewebzsz.ociserver.service.impl;

import com.nodewebzsz.dao.cache.OciCredentialScope;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ocicommon.cache.OciCacheResult;
import com.nodewebzsz.ocicommon.enums.CloudTypeEnum;
import com.nodewebzsz.ociserver.pojo.request.CostQueryRequest;
import com.nodewebzsz.ociserver.pojo.response.CloudCostItem;
import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.service.CloudBusinessService;
import com.nodewebzsz.ociserver.service.CostService;
import com.nodewebzsz.ociserver.service.factory.CloudCostServiceFactory;
import com.oracle.bmc.usageapi.model.UsageSummary;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import javax.annotation.Resource;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * @version 1.0.0
 * @ClassName CloudBusinessServiceImpl
 * @Description TODO
 * @Author nodewebzsz
 * @Date 2025-11-30 09:52
 */
@Service
@Slf4j
public class CloudBusinessServiceImpl implements CloudBusinessService {

    @Resource
    private CloudCostServiceFactory cloudCostServiceFactory;

    @Resource
    private com.nodewebzsz.ociserver.mock.MockDataService mockDataService;

    @Resource
    private TenantRepository tenantRepository;

    @Override
    public ApiResponse queryDailyCost(CostQueryRequest costQueryRequest) {
        try {
            Tenant tenant = tenantRepository.findById(Long.valueOf(costQueryRequest.getTenantId()))
                    .orElseThrow(() -> new RuntimeException("未找到对应租户"));

            CloudTypeEnum cloudTypeEnum = CloudTypeEnum.getCloudTypeEnum(tenant.getCloudType());
            if (cloudTypeEnum == null) {
                log.warn("未找到对应云厂商: {}", tenant.getCloudType());
                if (mockDataService.isMockEnabled()) return ApiResponse.success(mockDataService.costList());
                return ApiResponse.success(Collections.emptyList());
            }
            CostService costService = cloudCostServiceFactory.get(cloudTypeEnum);
            if (costService == null) {
                log.warn("未找到对应云厂商的成本服务: {}", tenant.getCloudType());
                if (mockDataService.isMockEnabled()) return ApiResponse.success(mockDataService.costList());
                return ApiResponse.success(Collections.emptyList());
            }

            String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
            String subKey = cloudTypeEnum.name()
                    + ":" + (costQueryRequest.getStartDate() != null ? costQueryRequest.getStartDate().trim() : "")
                    + ":" + (costQueryRequest.getEndDate() != null ? costQueryRequest.getEndDate().trim() : "");
            OciCacheKey cacheKey = OciCredentialScope.key(OciCacheKey.ofTenancy(OciCacheDomain.DAILY_COST, tenancy, subKey), tenant);
            boolean refresh = Boolean.TRUE.equals(costQueryRequest.getRefresh());

            OciCacheResult<List<CloudCostItem>> cached = OciApiCacheManager.global().getOrLoad(
                    OciCacheDomain.DAILY_COST,
                    cacheKey,
                    refresh,
                    () -> {
                        List<?> rawList = costService.queryCustomCost(tenant, costQueryRequest.getStartDate(), costQueryRequest.getEndDate());
                        return convertRawList(rawList, cloudTypeEnum);
                    },
                    list -> list != null
            );
            List<CloudCostItem> result = new ArrayList<>();
            for (CloudCostItem item : cached.getValue()) {
                result.add(new CloudCostItem(item.getCloudType(), item.getResourceId(), item.getResourceType(),
                        item.getSkuName(), item.getDay(), item.getCost()));
            }
            // 模拟数据：无费用数据且开关开启时返回 demo 费用（不写入真实缓存）
            if (result.isEmpty() && mockDataService.isMockEnabled()) {
                return ApiResponse.success(mockDataService.costList());
            }
            return ApiResponse.success(result);
        } catch (Exception e) {
            log.error("查询每日费用失败: {}", e.getMessage(), e);
            if (mockDataService.isMockEnabled()) {
                return ApiResponse.success(mockDataService.costList());
            }
            return ApiResponse.error("查询每日费用失败: " + e.getMessage());
        }
    }

    /**
     * 将不同云厂商底层返回格式，统一转为 CloudCostItem
     */
    private List<CloudCostItem> convertRawList(List<?> rawList, CloudTypeEnum cloudTypeEnum) {

        List<CloudCostItem> result = new ArrayList<>();

        switch (cloudTypeEnum) {

            case ORACLE_CLOUD:
                convertOci(rawList, result);
                break;

            case GOOGLE_CLOUD:
                // convertAws(rawList, result);
                break;

            case AZURE_CLOUD:
                // convertTencent(rawList, result);
                break;
            case AMAZON_CLOUD:
                // convertTencent(rawList, result);
                break;

            default:
                log.warn("未实现的云厂商类型: {}", cloudTypeEnum);
        }
        result.sort(Comparator.comparing(item ->
                LocalDate.parse(item.getDay(), DateTimeFormatter.ofPattern("yyyy-MM-dd"))
        ));
        return result;
    }

    @SuppressWarnings("unchecked")
    private void convertOci(List<?> rawList, List<CloudCostItem> result) {

        for (UsageSummary u : (List<UsageSummary>) rawList) {

            CloudCostItem item = new CloudCostItem();

            item.setCloudType(CloudTypeEnum.ORACLE_CLOUD.getType());
            item.setResourceId(u.getResourceId());
            item.setResourceType(detectResourceTypeById(u.getResourceId()));
            item.setSkuName(u.getSkuName());

            // 格式化 yyyy-MM-dd
            String date = u.getTimeUsageStarted()
                    .toInstant()
                    .atZone(ZoneId.of("UTC"))
                    .toLocalDate()
                    .toString();

            item.setDay(date);
            item.setCost(
                    u.getComputedAmount() == null
                            ? BigDecimal.ZERO
                            : u.getComputedAmount()
            );

            result.add(item);
        }
    }

    private String detectResourceTypeById(String resourceId) {
        if (resourceId == null) return "unknown";

        if (resourceId.startsWith("ocid1.instance")) return "instance";
        if (resourceId.startsWith("ocid1.bootvolume")) return "boot-volume";
        if (resourceId.startsWith("ocid1.volume")) return "block-volume";
        if (resourceId.startsWith("ocid1.vnic")) return "vnic";
        if (resourceId.startsWith("ocid1.vcn")) return "vcn";
        if (resourceId.startsWith("ocid1.loadbalancer")) return "load-balancer";

        // 监控类（非 OCID）
        if (resourceId.contains("health")) return "monitoring";
        if (resourceId.contains("monitoring")) return "monitoring";

        return "other";
    }
}

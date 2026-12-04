package com.nodewebzsz.ociserver.third.openApi.controller;

import com.nodewebzsz.ociserver.service.permissions.OciPermissionDeniedException;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.nodewebzsz.dao.cache.OciCredentialScope;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ocicommon.cache.OciCacheResult;
import com.nodewebzsz.ociai.chat.ChatAiService;
import com.nodewebzsz.ocicommon.param.OpenAIChatRequest;
import com.nodewebzsz.ocicommon.param.OpenAIChatResponse;
import com.nodewebzsz.ociserver.pojo.request.PresignedUrlRequest;
import com.nodewebzsz.ociserver.pojo.response.BucketVO;
import com.nodewebzsz.ociserver.pojo.response.ObjectVO;
import com.nodewebzsz.ociserver.pojo.response.PresignedUrlVO;
import com.nodewebzsz.ociserver.service.TenantService;
import com.nodewebzsz.ociserver.third.openApi.annotation.RequireApiToken;
import com.nodewebzsz.ociserver.third.openApi.request.AiChatRequest;
import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.utils.oracle.OciObjectStorageUtil;
import com.oracle.bmc.objectstorage.model.BucketSummary;
import com.oracle.bmc.objectstorage.model.ObjectSummary;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseBody;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;

import javax.annotation.Resource;
import javax.servlet.http.HttpServletResponse;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.stream.Collectors;

@RestController
@RequestMapping("/oci-pool/open-api/v1")
@Slf4j
public class OpenApiController {

    @Resource
    private ChatAiService chatAiService;

    @Resource
    private TenantService tenantService;
    

    /**
    * @Description: ai聊天
    * @Param:
    * @return:
    * @Author: nodewebzsz
    * @Date: 9/12/25 10:06 AM
    */
    @PostMapping("/chat")
    @RequireApiToken
    public ApiResponse chat(@RequestBody AiChatRequest aiChatRequest) {
        if (StringUtils.isBlank(aiChatRequest.getUserId())){
            return ApiResponse.error("用户ID不能为空");
        }
        if (StringUtils.isBlank(aiChatRequest.getMessage())){
            return ApiResponse.error("输入消息不能为空");
        }
        ApiResponse result = chatAiService.chat(aiChatRequest.getUserId(), aiChatRequest.getMessage(),null)
                .thenApply(ApiResponse::success).join();
        log.info("ai聊天结果: {}", result);
        return result;
    }

    @PostMapping(value = "/chat/completions")
    @RequireApiToken
    public Object chatCompletions(
            @RequestBody OpenAIChatRequest request,
            @RequestHeader(value = "X-User-Id", defaultValue = "admin") String userId,
            HttpServletResponse httpResponse) {

        if (Boolean.TRUE.equals(request.getStream())) {
            SseEmitter emitter = new SseEmitter(0L);
            chatAiService.handleOpenAiStreamBridgeSse(request, userId, emitter);
            return emitter;
        }

        return chatAiService.chatCompletions(request, userId,httpResponse);
    }

    /**
     * new-api标准的模型列表接口
     */
    @GetMapping("/models")
    @RequireApiToken
    public Map<String, Object> models() {
        return chatAiService.enableModels();
    }

    // ─────────────────────────────────────────
    //  OCI 对象存储 Open API
    // ─────────────────────────────────────────

    /**
     * 获取指定租户的存储桶列表
     */
    @GetMapping("/storage/buckets")
    @RequireApiToken
    public ApiResponse listBuckets(
            @RequestParam Long tenantId,
            @RequestParam(value = "refresh", defaultValue = "false") boolean refresh) {
        try {
            Tenant tenant = tenantService.getById(tenantId);
            if (tenant == null) {
                return ApiResponse.error("租户不存在");
            }
            OciPermissions.require(tenant, "BASIC_READ");
            String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
            String regionCode = OciCacheKey.normalizeRegion(tenant.getRegionEn(), tenant.getRegion());
            OciCacheKey cacheKey = OciCredentialScope.key(OciCacheKey.ofRegion(OciCacheDomain.OBJECT_STORAGE, tenancy, regionCode, "openapi-buckets"), tenant);
            OciCacheResult<List<BucketVO>> res = OciApiCacheManager.global().getOrLoad(
                    OciCacheDomain.OBJECT_STORAGE,
                    cacheKey,
                    refresh,
                    () -> {
                        List<BucketSummary> buckets = OciObjectStorageUtil.listBuckets(tenant);
                        return buckets.stream().map(b -> BucketVO.builder()
                                .name(b.getName())
                                .namespace(b.getNamespace())
                                .timeCreated(b.getTimeCreated() != null ? b.getTimeCreated().toString() : null)
                                .publicAccess(b.getFreeformTags() != null ? b.getFreeformTags().getOrDefault("accessType", "NoPublicAccess") : "NoPublicAccess")
                                .build()
                        ).collect(Collectors.toList());
                    },
                    list -> list != null
            );
            return ApiResponse.success(new java.util.ArrayList<BucketVO>(res.getValue()));
        } catch (OciPermissionDeniedException e) {
            throw e;
        } catch (Exception e) {
            log.error("[OpenAPI] 获取存储桶列表失败, tenantId={}", tenantId, e);
            return ApiResponse.error("获取存储桶列表失败: " + e.getMessage());
        }
    }

    /**
     * 获取存储桶中的对象列表
     */
    @GetMapping("/storage/objects")
    @RequireApiToken
    public ApiResponse listObjects(
            @RequestParam Long tenantId,
            @RequestParam String namespace,
            @RequestParam String bucketName,
            @RequestParam(required = false, defaultValue = "") String prefix) {
        try {
            Tenant tenant = tenantService.getById(tenantId);
            if (tenant == null) {
                return ApiResponse.error("租户不存在");
            }
            List<ObjectSummary> objects = OciObjectStorageUtil.listObjects(tenant, namespace, bucketName, prefix);
            List<ObjectVO> result = objects.stream().map(o -> ObjectVO.builder()
                    .name(o.getName())
                    .size(o.getSize())
                    .timeModified(o.getTimeModified() != null ? o.getTimeModified().toString() : null)
                    .build()
            ).collect(Collectors.toList());
            return ApiResponse.success(result);
        } catch (Exception e) {
            log.error("[OpenAPI] 获取对象列表失败, tenantId={}, bucket={}", tenantId, bucketName, e);
            return ApiResponse.error("获取对象列表失败: " + e.getMessage());
        }
    }

    /**
     * 生成对象预签名URL
     */
    @PostMapping("/storage/object/presigned")
    @RequireApiToken
    public ApiResponse generatePresignedUrl(@RequestBody PresignedUrlRequest req) {
        try {
            Tenant tenant = tenantService.getById(req.getTenantId());
            if (tenant == null) {
                return ApiResponse.error("租户不存在");
            }
            String url = OciObjectStorageUtil.generatePresignedUrlForBucket(
                    tenant, req.getNamespace(), req.getBucketName(), req.getObjectName(), req.getValiditySeconds());
            if (url != null) {
                return ApiResponse.success(PresignedUrlVO.builder().url(url).build());
            } else {
                return ApiResponse.error("生成预签名URL失败");
            }
        } catch (Exception e) {
            log.error("[OpenAPI] 生成预签名URL失败", e);
            return ApiResponse.error("生成预签名URL失败: " + e.getMessage());
        }
    }
}

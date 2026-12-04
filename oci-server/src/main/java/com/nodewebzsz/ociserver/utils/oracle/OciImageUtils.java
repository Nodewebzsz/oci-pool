package com.nodewebzsz.ociserver.utils.oracle;

import org.springframework.beans.BeanUtils;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.nodewebzsz.dao.cache.OciCredentialScope;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ocicommon.cache.OciCacheResult;
import com.nodewebzsz.ocicommon.enums.CloudTypeEnum;
import com.nodewebzsz.ociserver.pojo.enums.ArchitectureEnum;
import com.nodewebzsz.ociserver.pojo.response.ImageInfoRes;
import com.oracle.bmc.ClientConfiguration;
import com.oracle.bmc.auth.SimpleAuthenticationDetailsProvider;
import com.oracle.bmc.core.ComputeClient;
import com.oracle.bmc.core.model.Image;
import com.oracle.bmc.core.requests.ListImagesRequest;
import com.oracle.bmc.model.BmcException;
import com.oracle.bmc.retrier.RetryConfiguration;
import com.oracle.bmc.waiter.FixedTimeDelayStrategy;
import com.oracle.bmc.waiter.MaxAttemptsTerminationStrategy;
import lombok.extern.slf4j.Slf4j;

import javax.net.ssl.SSLException;
import java.net.ConnectException;
import java.net.SocketTimeoutException;
import java.net.UnknownHostException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import com.nodewebzsz.ociserver.config.ProxyContext;

/**
 * @version 1.0.0
 * @ClassName OciImageUtils
 * @Description TODO
 * @Author nodewebzsz
 * @Date 2025-10-29 03:46
 */
@Slf4j
public class OciImageUtils {

    /**
     * 镜像列表用于表单联动，需要快速返回：限制单次超时与重试次数，避免 SDK 默认重试拖到数分钟。
     */
    private static final ClientConfiguration IMAGE_CLIENT_CONFIG = ClientConfiguration.builder()
            .connectionTimeoutMillis(10_000)
            .readTimeoutMillis(25_000)
            .retryConfiguration(RetryConfiguration.builder()
                    .terminationStrategy(new MaxAttemptsTerminationStrategy(2))
                    .delayStrategy(new FixedTimeDelayStrategy(1_000))
                    .build())
            .build();

    /** 单页最多拉取的镜像数（OCI 上限 100，其余通过翻页获取） */
    private static final int IMAGE_PAGE_LIMIT = 100;

    /**
     * 获取指定 Shape 可用的官方 Linux 镜像，按「系统 + 版本」去重并保留最新构建。
     * <p>
     * 由 OCI 按 Shape 过滤兼容镜像（不再靠镜像名猜架构），并自动翻页拉全；
     * 仅保留白名单内的官方 Linux 系统（含 Ubuntu Minimal 等以版本区分的变体）。
     *
     * @throws IllegalStateException 查询失败时抛出，消息可直接展示给用户
     */
    public static List<ImageInfoRes> listSupportedLinuxImages(Tenant tenant, String shape, String arch) {
        return listSupportedLinuxImages(tenant, shape, arch, false);
    }

    /**
     * 获取指定 Shape 可用的官方 Linux 平台镜像（接入 L1 12 小时跨租户共享缓存）
     *
     * @param tenant  当前租户（调用前需已完成租户存在性与权限校验）
     * @param shape   OCI 机型 Shape
     * @param arch    架构标识
     * @param refresh 是否强制绕过缓存刷新
     * @return 官方平台镜像列表拷贝
     */
    public static List<ImageInfoRes> listSupportedLinuxImages(Tenant tenant, String shape, String arch, boolean refresh) {
        OciPermissions.require(tenant, "BASIC_READ");
        String region = OciCacheKey.normalizeRegion(tenant.getRegionEn(), tenant.getRegion());
        String realm = OciCacheKey.realmOf(tenant.getTenancy());
        String shapeKey = shape + ":" + arch;
        OciCacheKey cacheKey = region.isEmpty()
                ? OciCredentialScope.key(OciCacheKey.ofTenancy(OciCacheDomain.SYSTEM_IMAGES,
                        OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId()), shapeKey), tenant)
                : OciCacheKey.ofGlobal(OciCacheDomain.SYSTEM_IMAGES, realm + ":" + region + ":" + shapeKey);
        try {
            OciCacheResult<List<ImageInfoRes>> res = OciApiCacheManager.global().getOrLoad(
                    OciCacheDomain.SYSTEM_IMAGES,
                    cacheKey,
                    refresh,
                    () -> fetchSupportedPlatformImagesFromOci(tenant, shape, arch),
                    list -> list != null && !list.isEmpty()
            );
            return res.getValue().stream().map(image -> {
                ImageInfoRes copy = new ImageInfoRes();
                BeanUtils.copyProperties(image, copy);
                return copy;
            }).collect(java.util.stream.Collectors.toList());
        } catch (IllegalStateException e) {
            throw e;
        } catch (Exception e) {
            throw new IllegalStateException(describeFailure(e), e);
        }
    }

    static List<ImageInfoRes> fetchSupportedPlatformImagesFromOci(Tenant tenant, String shape, String arch) {
        SimpleAuthenticationDetailsProvider provider = OciUtils.getProvider(tenant);
        Map<String, Image> latest = new HashMap<String, Image>();

        try (ComputeClient computeClient = ComputeClient.builder()
                .configuration(IMAGE_CLIENT_CONFIG)
                .clientConfigurator(ProxyContext.get())
                .build(provider)) {
            ListImagesRequest request = ListImagesRequest.builder()
                    .compartmentId(provider.getTenantId())
                    .shape(shape)
                    .lifecycleState(Image.LifecycleState.Available)
                    .sortBy(ListImagesRequest.SortBy.Timecreated)
                    .sortOrder(ListImagesRequest.SortOrder.Desc)
                    .limit(IMAGE_PAGE_LIMIT)
                    .build();

            int total = 0;
            for (Image img : computeClient.getPaginators().listImagesRecordIterator(request)) {
                total++;
                // NOTE: 严格只保留 Oracle 官方平台镜像（compartmentId 为空），杜绝跨租户泄漏私有自定义镜像 OCID
                if (img.getCompartmentId() != null && !img.getCompartmentId().trim().isEmpty()) {
                    continue;
                }
                if (img.getOperatingSystem() == null || img.getOperatingSystemVersion() == null) continue;
                String os = img.getOperatingSystem().trim();
                String version = img.getOperatingSystemVersion().trim();
                if (!isAllowedOs(os)) {
                    continue;
                }
                String key = os + "_" + version;
                Image existing = latest.get(key);
                if (existing == null || isNewer(img, existing)) {
                    latest.put(key, img);
                }
            }
            log.info("镜像查询完成 shape={} 共 {} 个镜像，保留 {} 个官方系统版本", shape, total, latest.size());
        } catch (Exception e) {
            log.error("获取镜像系统列表失败 shape={}: {}", shape, e.getMessage(), e);
            throw new IllegalStateException(describeFailure(e), e);
        }

        List<ImageInfoRes> result = new ArrayList<ImageInfoRes>();
        for (Image img : latest.values()) {
            ImageInfoRes info = new ImageInfoRes();
            info.setImageId(img.getId());
            info.setOperatingSystem(img.getOperatingSystem().trim());
            info.setOperatingSystemVersion(img.getOperatingSystemVersion().trim());
            info.setArchitecture(arch);
            info.setAlwaysFreeEligible(isAlwaysFreeImage(info.getOperatingSystem(), info.getOperatingSystemVersion(), arch));
            info.setCloudType(CloudTypeEnum.ORACLE_CLOUD.getType());
            result.add(info);
        }
        result.sort(Comparator.comparing(ImageInfoRes::getOperatingSystem)
                .thenComparing(ImageInfoRes::getOperatingSystemVersion));
        return result;
    }

    private static boolean isNewer(Image candidate, Image current) {
        if (candidate.getTimeCreated() == null) {
            return false;
        }
        return current.getTimeCreated() == null || candidate.getTimeCreated().after(current.getTimeCreated());
    }

    private static String describeFailure(Throwable error) {
        boolean viaProxy = ProxyContext.get() != null;
        String subject = viaProxy ? "代理服务器" : "OCI 服务端";
        for (Throwable t = error; t != null; t = t.getCause()) {
            String message = t.getMessage() == null ? "" : t.getMessage();
            if (t instanceof SSLException && message.contains("Unsupported or unrecognized SSL message")) {
                return "获取镜像失败：与代理的 TLS 握手异常，请确认代理类型（HTTP / SOCKS5）配置正确";
            }
            if (message.contains("407") || message.toLowerCase().contains("proxy authentication")
                    || message.contains("认证失败")) {
                return "获取镜像失败：代理认证失败，请检查代理用户名和密码";
            }
            if (message.contains("SOCKS5")) {
                return "获取镜像失败：" + message;
            }
            if (t instanceof SocketTimeoutException) {
                return "获取镜像失败：连接" + subject + "超时，请检查" + (viaProxy ? "代理可用性或更换代理" : "网络连接") + "后重试";
            }
            if (t instanceof ConnectException) {
                return "获取镜像失败：无法连接" + subject + "，请检查" + (viaProxy ? "代理地址与端口" : "网络连接");
            }
            if (t instanceof UnknownHostException) {
                return "获取镜像失败：" + subject + "地址无法解析，请检查" + (viaProxy ? "代理主机名" : "网络 DNS");
            }
            if (t instanceof BmcException && !((BmcException) t).isClientSide()) {
                BmcException bmc = (BmcException) t;
                return "获取镜像失败：OCI 返回 " + bmc.getStatusCode() + " " + bmc.getServiceCode();
            }
        }
        String message = error.getMessage();
        return "获取镜像失败：" + (message == null || message.isEmpty() ? error.getClass().getSimpleName() : message);
    }

    /**
     *  白名单
     */
    private static boolean isAllowedOs(String os) {
        String lower = os.toLowerCase();
        return lower.contains("oracle linux") ||
                lower.contains("oracle autonomous linux") ||
                lower.contains("ubuntu") ||
                lower.contains("centos");
    }

    /**
     *  判断是否 Always Free
     */
    private static boolean isAlwaysFreeImage(String os, String version, String arch) {
        //todo 为了以后扩展,暂时都是免费
        return true;
    }

    /**
     * 根据 Shape 自动筛选对应的镜像（ARM / AMD）
     * @param tenant 当前租户
     * @param shapeType 当前 Shape，例如 VM.Standard.A1.Flex
     * @return 对应的镜像列表（已自动匹配架构）
     */
    public static List<ImageInfoRes> listImagesByShape(Tenant tenant, String shapeType) {
        return listImagesByShape(tenant, shapeType, false);
    }

    /**
     * 根据 Shape 自动筛选对应的镜像（ARM / AMD），支持强制刷新
     */
    public static List<ImageInfoRes> listImagesByShape(Tenant tenant, String shapeType, boolean refresh) {
        // 根据 shape 获取枚举
        ArchitectureEnum archEnum = ArchitectureEnum.getType(shapeType);
        if (archEnum == null) {
            log.warn("未找到对应的架构类型: {}", shapeType);
            return Collections.emptyList();
        }

        return listSupportedLinuxImages(tenant, archEnum.getShapeDetail(), archEnum.getBackUpName(), refresh);
    }

}

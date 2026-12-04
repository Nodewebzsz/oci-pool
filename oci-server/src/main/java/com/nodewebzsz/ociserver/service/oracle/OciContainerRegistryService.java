package com.nodewebzsz.ociserver.service.oracle;

import com.nodewebzsz.dao.cache.OciCredentialScope;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ocicommon.cache.OciApiCacheManager;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ocicommon.cache.OciCacheResult;
import com.nodewebzsz.ocicommon.enums.RegionEnum;
import com.nodewebzsz.ociserver.config.ProxyContext;
import com.nodewebzsz.ociserver.config.TenantProxyBinder;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.nodewebzsz.ociserver.utils.oracle.OciUtils;
import com.oracle.bmc.Region;
import com.oracle.bmc.artifacts.Artifacts;
import com.oracle.bmc.artifacts.ArtifactsClient;
import com.oracle.bmc.artifacts.model.ContainerConfiguration;
import com.oracle.bmc.artifacts.model.ContainerImage;
import com.oracle.bmc.artifacts.model.ContainerImageCollection;
import com.oracle.bmc.artifacts.model.ContainerImageLayer;
import com.oracle.bmc.artifacts.model.ContainerImageSummary;
import com.oracle.bmc.artifacts.model.ContainerRepository;
import com.oracle.bmc.artifacts.model.ContainerRepositoryCollection;
import com.oracle.bmc.artifacts.model.ContainerRepositoryReadme;
import com.oracle.bmc.artifacts.model.ContainerRepositorySummary;
import com.oracle.bmc.artifacts.model.ContainerVersion;
import com.oracle.bmc.artifacts.model.CreateContainerRepositoryDetails;
import com.oracle.bmc.artifacts.model.UpdateContainerConfigurationDetails;
import com.oracle.bmc.artifacts.model.UpdateContainerRepositoryDetails;
import com.oracle.bmc.artifacts.requests.CreateContainerRepositoryRequest;
import com.oracle.bmc.artifacts.requests.DeleteContainerImageRequest;
import com.oracle.bmc.artifacts.requests.DeleteContainerRepositoryRequest;
import com.oracle.bmc.artifacts.requests.GetContainerConfigurationRequest;
import com.oracle.bmc.artifacts.requests.GetContainerImageRequest;
import com.oracle.bmc.artifacts.requests.ListContainerImagesRequest;
import com.oracle.bmc.artifacts.requests.ListContainerRepositoriesRequest;
import com.oracle.bmc.artifacts.requests.UpdateContainerConfigurationRequest;
import com.oracle.bmc.artifacts.requests.UpdateContainerRepositoryRequest;
import com.oracle.bmc.artifacts.responses.CreateContainerRepositoryResponse;
import com.oracle.bmc.artifacts.responses.GetContainerConfigurationResponse;
import com.oracle.bmc.artifacts.responses.GetContainerImageResponse;
import com.oracle.bmc.artifacts.responses.ListContainerImagesResponse;
import com.oracle.bmc.artifacts.responses.ListContainerRepositoriesResponse;
import com.oracle.bmc.artifacts.responses.UpdateContainerConfigurationResponse;
import com.oracle.bmc.artifacts.responses.UpdateContainerRepositoryResponse;
import com.oracle.bmc.auth.SimpleAuthenticationDetailsProvider;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.Date;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TimeZone;
import java.util.function.Function;
import java.util.regex.Pattern;

/**
 * OCI 容器镜像仓库 (OCIR / Container Registry) 管理服务：
 * - 查看仓库列表、总容量、命名空间与区域登录端点 (<region-key>.ocir.io)
 * - 创建/修改/删除私有或公开容器仓库，开关首次推送自动建仓
 * - 查看仓库内镜像标签、层大小、拉取次数及一键删除旧镜像
 */
@Slf4j
@Service
public class OciContainerRegistryService {

    /** OCI 容器镜像仓库免费层容量上限（GB） */
    public static final int FREE_REGISTRY_STORAGE_GB = 500;
    private static final int MAX_LIST_ITEMS = 200;
    private static final Pattern REPO_NAME_PATTERN = Pattern.compile("^[a-z0-9]+([._/-][a-z0-9]+)*$");

    private final TenantRepository tenantRepository;
    private final Function<Tenant, SimpleAuthenticationDetailsProvider> providerFactory;
    private final Function<SimpleAuthenticationDetailsProvider, Artifacts> artifactsClientFactory;

    @Autowired
    public OciContainerRegistryService(TenantRepository tenantRepository) {
        this(
                tenantRepository,
                OciUtils::getProvider,
                provider -> ArtifactsClient.builder()
                        .clientConfigurator(ProxyContext.get())
                        .build(provider)
        );
    }

    /** 包内构造器：用于单元测试注入 Mock Artifacts 客户端 */
    OciContainerRegistryService(
            TenantRepository tenantRepository,
            Function<Tenant, SimpleAuthenticationDetailsProvider> providerFactory,
            Function<SimpleAuthenticationDetailsProvider, Artifacts> artifactsClientFactory) {
        this.tenantRepository = tenantRepository;
        this.providerFactory = providerFactory;
        this.artifactsClientFactory = artifactsClientFactory;
    }

    /**
     * 获取租户 OCIR 仓库总览、容量统计与全局配置
     */
    public Map<String, Object> getOverview(Long tenantId) {
        return getOverview(tenantId, false);
    }

    /**
     * 获取租户 OCIR 仓库总览、容量统计与全局配置（权限校验前置，接入 L3 3 分钟缓存）
     */
    public Map<String, Object> getOverview(Long tenantId, boolean refresh) {
        Tenant tenant = requireTenant(tenantId, "BASIC_READ");
        String compartmentId = requireCompartmentId(tenant);
        String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
        String regionCode = OciCacheKey.normalizeRegion(tenant.getRegionEn(), tenant.getRegion());
        OciCacheKey cacheKey = OciCredentialScope.key(OciCacheKey.ofRegion(
                OciCacheDomain.CONTAINER_REGISTRY,
                tenancy,
                regionCode,
                "overview:" + tenant.getId()
        ), tenant, compartmentId);
        try {
            OciCacheResult<Map<String, Object>> res = OciApiCacheManager.global().getOrLoad(
                    OciCacheDomain.CONTAINER_REGISTRY,
                    cacheKey,
                    refresh,
                    () -> loadOverviewFromOci(tenantId, tenant, compartmentId),
                    map -> map != null && map.get("summary") != null
            );
            Map<String, Object> copy = new LinkedHashMap<String, Object>(res.getValue());
            copy.put("cached", res.isCached());
            copy.put("cachedAt", res.getCachedAtMs());
            return copy;
        } catch (RuntimeException e) {
            throw e;
        } catch (Exception e) {
            throw new IllegalStateException(e.getMessage(), e);
        }
    }

    private void evictRegistryCache(Tenant tenant) {
        if (tenant == null) {
            return;
        }
        String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
        String regionCode = OciCacheKey.normalizeRegion(tenant.getRegionEn(), tenant.getRegion());
        OciApiCacheManager.global().evictByTenancyAndRegion(tenancy, regionCode, OciCacheDomain.CONTAINER_REGISTRY);
    }

    private Map<String, Object> loadOverviewFromOci(Long tenantId, Tenant tenant, String compartmentId) {
        String rawRegion = StringUtils.trimToEmpty(tenant.getRegion());
        String regionId = normalizeRegionId(rawRegion);
        String regionKey = resolveRegionKey(regionId);
        String registryEndpoint = StringUtils.isNotBlank(regionKey) ? regionKey + ".ocir.io" : "";

        return withArtifacts(tenant, client -> {
            ContainerConfiguration config = null;
            try {
                GetContainerConfigurationResponse cfgResp = client.getContainerConfiguration(
                        GetContainerConfigurationRequest.builder()
                                .compartmentId(compartmentId)
                                .build()
                );
                config = cfgResp != null ? cfgResp.getContainerConfiguration() : null;
            } catch (Exception e) {
                log.warn("获取 OCIR 容器配置失败 tenantId={}: {}", tenantId, e.getMessage());
            }

            List<ContainerRepositorySummary> rawRepos = new ArrayList<>();
            long totalLayersSize = 0L;
            int totalImageCount = 0;
            int totalLayerCount = 0;
            String page = null;
            int guard = 0;
            boolean firstPage = true;
            while (guard++ < 5 && rawRepos.size() < MAX_LIST_ITEMS) {
                ListContainerRepositoriesRequest.Builder req = ListContainerRepositoriesRequest.builder()
                        .compartmentId(compartmentId)
                        .compartmentIdInSubtree(true)
                        .limit(Math.min(100, MAX_LIST_ITEMS - rawRepos.size()))
                        .sortBy(ListContainerRepositoriesRequest.SortBy.Timecreated)
                        .sortOrder(ListContainerRepositoriesRequest.SortOrder.Desc);
                if (page != null) {
                    req.page(page);
                }
                ListContainerRepositoriesResponse resp = client.listContainerRepositories(req.build());
                ContainerRepositoryCollection col = resp != null ? resp.getContainerRepositoryCollection() : null;
                if (col != null) {
                    if (firstPage) {
                        firstPage = false;
                        if (col.getLayersSizeInBytes() != null) {
                            totalLayersSize = col.getLayersSizeInBytes();
                        }
                        if (col.getImageCount() != null) {
                            totalImageCount = col.getImageCount();
                        }
                        if (col.getLayerCount() != null) {
                            totalLayerCount = col.getLayerCount();
                        }
                    }
                    if (col.getItems() != null) {
                        rawRepos.addAll(col.getItems());
                    }
                }
                page = resp != null ? resp.getOpcNextPage() : null;
                if (StringUtils.isBlank(page)) {
                    break;
                }
            }

            String namespace = config != null ? StringUtils.trimToNull(config.getNamespace()) : null;
            if (namespace == null) {
                for (ContainerRepositorySummary item : rawRepos) {
                    if (StringUtils.isNotBlank(item.getNamespace())) {
                        namespace = item.getNamespace();
                        break;
                    }
                }
            }

            int publicCount = 0;
            int privateCount = 0;
            long summedBytes = 0L;
            long summedBillableGb = 0L;
            int summedImages = 0;
            int summedLayers = 0;

            List<Map<String, Object>> repos = new ArrayList<>(rawRepos.size());
            for (ContainerRepositorySummary item : rawRepos) {
                boolean isPublic = Boolean.TRUE.equals(item.getIsPublic());
                if (isPublic) {
                    publicCount++;
                } else {
                    privateCount++;
                }
                long bytes = item.getLayersSizeInBytes() != null ? item.getLayersSizeInBytes() : 0L;
                long billableGb = item.getBillableSizeInGBs() != null ? item.getBillableSizeInGBs() : 0L;
                int imgCount = item.getImageCount() != null ? item.getImageCount() : 0;
                int lyrCount = item.getLayerCount() != null ? item.getLayerCount() : 0;
                summedBytes += bytes;
                summedBillableGb += billableGb;
                summedImages += imgCount;
                summedLayers += lyrCount;

                String repoNs = StringUtils.defaultIfBlank(item.getNamespace(), namespace);
                String fullPath = buildRepoUri(registryEndpoint, repoNs, item.getDisplayName());

                Map<String, Object> row = new LinkedHashMap<>();
                row.put("id", item.getId());
                row.put("displayName", item.getDisplayName());
                row.put("namespace", repoNs);
                row.put("compartmentId", item.getCompartmentId());
                row.put("isPublic", isPublic);
                row.put("imageCount", imgCount);
                row.put("layerCount", lyrCount);
                row.put("layersSizeInBytes", bytes);
                row.put("billableSizeInGBs", billableGb);
                row.put("lifecycleState", item.getLifecycleState() != null ? item.getLifecycleState().getValue() : null);
                row.put("timeCreated", formatDate(item.getTimeCreated()));
                row.put("fullPath", fullPath);
                repos.add(row);
            }

            if (totalLayersSize <= 0L && summedBytes > 0L) {
                totalLayersSize = summedBytes;
            }
            if (totalImageCount <= 0 && summedImages > 0) {
                totalImageCount = summedImages;
            }
            if (totalLayerCount <= 0 && summedLayers > 0) {
                totalLayerCount = summedLayers;
            }

            Map<String, Object> summary = new LinkedHashMap<>();
            summary.put("repositoryCount", repos.size());
            summary.put("publicCount", publicCount);
            summary.put("privateCount", privateCount);
            summary.put("imageCount", totalImageCount);
            summary.put("layerCount", totalLayerCount);
            summary.put("layersSizeInBytes", totalLayersSize);
            summary.put("billableSizeInGBs", summedBillableGb);
            summary.put("freeLimitGBs", FREE_REGISTRY_STORAGE_GB);

            Map<String, Object> result = new LinkedHashMap<>();
            result.put("tenancyId", compartmentId);
            result.put("region", regionId);
            result.put("regionKey", regionKey);
            result.put("registryEndpoint", registryEndpoint);
            result.put("namespace", namespace);
            result.put("isRepositoryCreatedOnFirstPush",
                    config != null && Boolean.TRUE.equals(config.getIsRepositoryCreatedOnFirstPush()));
            result.put("summary", summary);
            result.put("repositories", repos);
            return result;
        });
    }

    /**
     * 列出指定仓库（或整个租户）下的镜像标签与摘要
     */
    public Map<String, Object> listImages(Long tenantId, String repositoryId, String repositoryName, String namespace) {
        return listImages(tenantId, repositoryId, repositoryName, namespace, false);
    }

    /**
     * 列出指定仓库（或整个租户）下的镜像标签与摘要（权限校验前置，接入 L3 3 分钟缓存）
     */
    public Map<String, Object> listImages(Long tenantId, String repositoryId, String repositoryName, String namespace, boolean refresh) {
        Tenant tenant = requireTenant(tenantId, "BASIC_READ");
        String compartmentId = requireCompartmentId(tenant);
        String tenancy = OciCacheKey.normalizeTenancy(tenant.getTenancy(), tenant.getId());
        String regionCode = OciCacheKey.normalizeRegion(tenant.getRegionEn(), tenant.getRegion());
        String subKey = "images:" + tenant.getId()
                + ":" + StringUtils.trimToEmpty(repositoryId)
                + ":" + StringUtils.trimToEmpty(repositoryName)
                + ":" + StringUtils.trimToEmpty(namespace);
        OciCacheKey cacheKey = OciCredentialScope.key(OciCacheKey.ofRegion(OciCacheDomain.CONTAINER_REGISTRY, tenancy, regionCode, subKey), tenant, compartmentId);
        try {
            OciCacheResult<Map<String, Object>> res = OciApiCacheManager.global().getOrLoad(
                    OciCacheDomain.CONTAINER_REGISTRY,
                    cacheKey,
                    refresh,
                    () -> loadImagesFromOci(tenant, compartmentId, repositoryId, repositoryName, namespace),
                    map -> map != null && map.get("images") != null
            );
            Map<String, Object> copy = new LinkedHashMap<String, Object>(res.getValue());
            copy.put("cached", res.isCached());
            copy.put("cachedAt", res.getCachedAtMs());
            return copy;
        } catch (RuntimeException e) {
            throw e;
        } catch (Exception e) {
            throw new IllegalStateException(e.getMessage(), e);
        }
    }

    private Map<String, Object> loadImagesFromOci(
            Tenant tenant, String compartmentId, String repositoryId, String repositoryName, String namespace) {
        String regionKey = resolveRegionKey(tenant.getRegion());
        String registryEndpoint = StringUtils.isNotBlank(regionKey) ? regionKey + ".ocir.io" : "";
        String repoId = StringUtils.trimToNull(repositoryId);
        String repoName = StringUtils.trimToNull(repositoryName);

        return withArtifacts(tenant, client -> {
            List<ContainerImageSummary> rawImages = new ArrayList<>();
            String page = null;
            int guard = 0;
            while (guard++ < 5 && rawImages.size() < MAX_LIST_ITEMS) {
                ListContainerImagesRequest.Builder req = ListContainerImagesRequest.builder()
                        .compartmentId(compartmentId)
                        .compartmentIdInSubtree(true)
                        .limit(Math.min(100, MAX_LIST_ITEMS - rawImages.size()))
                        .sortBy(ListContainerImagesRequest.SortBy.Timecreated)
                        .sortOrder(ListContainerImagesRequest.SortOrder.Desc);
                if (repoId != null) {
                    req.repositoryId(repoId);
                } else if (repoName != null) {
                    req.repositoryName(repoName);
                }
                if (page != null) {
                    req.page(page);
                }
                ListContainerImagesResponse resp = client.listContainerImages(req.build());
                ContainerImageCollection col = resp != null ? resp.getContainerImageCollection() : null;
                if (col != null && col.getItems() != null) {
                    rawImages.addAll(col.getItems());
                }
                page = resp != null ? resp.getOpcNextPage() : null;
                if (StringUtils.isBlank(page)) {
                    break;
                }
            }

            rawImages.sort(Comparator.comparing(
                    ContainerImageSummary::getTimeCreated,
                    Comparator.nullsLast(Comparator.reverseOrder())
            ));

            List<Map<String, Object>> items = new ArrayList<>(rawImages.size());
            for (ContainerImageSummary img : rawImages) {
                String rName = StringUtils.defaultIfBlank(img.getRepositoryName(), repoName);
                String repoUri = buildRepoUri(registryEndpoint, namespace, rName);
                String pullRef = buildPullReference(repoUri, img.getVersion(), img.getDigest());

                Map<String, Object> row = new LinkedHashMap<>();
                row.put("id", img.getId());
                row.put("displayName", img.getDisplayName());
                row.put("version", img.getVersion());
                row.put("digest", img.getDigest());
                row.put("repositoryId", img.getRepositoryId());
                row.put("repositoryName", rName);
                row.put("lifecycleState", img.getLifecycleState() != null ? img.getLifecycleState().getValue() : null);
                row.put("timeCreated", formatDate(img.getTimeCreated()));
                row.put("pullReference", pullRef);
                items.add(row);
            }

            Map<String, Object> result = new LinkedHashMap<>();
            result.put("repositoryId", repoId);
            result.put("repositoryName", repoName);
            result.put("totalCount", items.size());
            result.put("items", items);
            return result;
        });
    }

    /**
     * 获取单个镜像的详细信息（包含镜像层、大小、拉取次数及版本记录）
     */
    public Map<String, Object> getImageDetail(Long tenantId, String imageId) {
        Tenant tenant = requireTenant(tenantId, "BASIC_READ");
        String id = requireText(imageId, "镜像 ID 不能为空");
        return withArtifacts(tenant, client -> {
            GetContainerImageResponse resp = client.getContainerImage(
                    GetContainerImageRequest.builder().imageId(id).build()
            );
            ContainerImage img = resp.getContainerImage();
            Map<String, Object> result = new LinkedHashMap<>();
            result.put("id", img.getId());
            result.put("displayName", img.getDisplayName());
            result.put("version", img.getVersion());
            result.put("digest", img.getDigest());
            result.put("repositoryId", img.getRepositoryId());
            result.put("repositoryName", img.getRepositoryName());
            result.put("layersSizeInBytes", img.getLayersSizeInBytes());
            result.put("manifestSizeInBytes", img.getManifestSizeInBytes());
            result.put("pullCount", img.getPullCount());
            result.put("lifecycleState", img.getLifecycleState() != null ? img.getLifecycleState().getValue() : null);
            result.put("timeCreated", formatDate(img.getTimeCreated()));
            result.put("timeLastPulled", formatDate(img.getTimeLastPulled()));

            List<Map<String, Object>> layers = new ArrayList<>();
            if (img.getLayers() != null) {
                for (ContainerImageLayer layer : img.getLayers()) {
                    Map<String, Object> l = new LinkedHashMap<>();
                    l.put("digest", layer.getDigest());
                    l.put("sizeInBytes", layer.getSizeInBytes());
                    l.put("timeCreated", formatDate(layer.getTimeCreated()));
                    layers.add(l);
                }
            }
            result.put("layers", layers);

            List<Map<String, Object>> versions = new ArrayList<>();
            if (img.getVersions() != null) {
                for (ContainerVersion ver : img.getVersions()) {
                    Map<String, Object> v = new LinkedHashMap<>();
                    v.put("version", ver.getVersion());
                    v.put("timeCreated", formatDate(ver.getTimeCreated()));
                    versions.add(v);
                }
            }
            result.put("versions", versions);
            return result;
        });
    }

    /**
     * 创建新的容器镜像仓库
     */
    public Map<String, Object> createRepository(
            Long tenantId,
            String displayName,
            Boolean isPublic,
            Boolean isImmutable,
            String readmeContent) {
        Tenant tenant = requireTenant(tenantId, "VOLUME_MANAGE");
        String compartmentId = requireCompartmentId(tenant);
        String name = requireText(displayName, "仓库名称不能为空").toLowerCase(Locale.ROOT);
        if (name.length() > 256 || !REPO_NAME_PATTERN.matcher(name).matches()) {
            throw new IllegalArgumentException("仓库名称仅支持小写字母、数字以及 . _ / - 分隔符（例如 app/backend）");
        }

        CreateContainerRepositoryDetails.Builder details = CreateContainerRepositoryDetails.builder()
                .compartmentId(compartmentId)
                .displayName(name)
                .isPublic(Boolean.TRUE.equals(isPublic))
                .isImmutable(Boolean.TRUE.equals(isImmutable));
        if (StringUtils.isNotBlank(readmeContent)) {
            details.readme(ContainerRepositoryReadme.builder()
                    .content(readmeContent.trim())
                    .format(ContainerRepositoryReadme.Format.TextMarkdown)
                    .build());
        }

        return withArtifacts(tenant, client -> {
            CreateContainerRepositoryResponse resp = client.createContainerRepository(
                    CreateContainerRepositoryRequest.builder()
                            .createContainerRepositoryDetails(details.build())
                            .build()
            );
            Map<String, Object> res = serializeRepository(resp.getContainerRepository(), resolveRegionKey(tenant.getRegion()));
            evictRegistryCache(tenant);
            return res;
        });
    }

    /**
     * 更新已有容器仓库属性（公开性、不可变、README）
     */
    public Map<String, Object> updateRepository(
            Long tenantId,
            String repositoryId,
            Boolean isPublic,
            Boolean isImmutable,
            String readmeContent) {
        Tenant tenant = requireTenant(tenantId, "VOLUME_MANAGE");
        String repoId = requireText(repositoryId, "仓库 ID 不能为空");

        UpdateContainerRepositoryDetails.Builder details = UpdateContainerRepositoryDetails.builder();
        boolean changed = false;
        if (isPublic != null) {
            details.isPublic(isPublic);
            changed = true;
        }
        if (isImmutable != null) {
            details.isImmutable(isImmutable);
            changed = true;
        }
        if (readmeContent != null) {
            details.readme(ContainerRepositoryReadme.builder()
                    .content(readmeContent)
                    .format(ContainerRepositoryReadme.Format.TextMarkdown)
                    .build());
            changed = true;
        }
        if (!changed) {
            throw new IllegalArgumentException("请至少提供一项需要更新的仓库属性");
        }

        return withArtifacts(tenant, client -> {
            UpdateContainerRepositoryResponse resp = client.updateContainerRepository(
                    UpdateContainerRepositoryRequest.builder()
                            .repositoryId(repoId)
                            .updateContainerRepositoryDetails(details.build())
                            .build()
            );
            Map<String, Object> res = serializeRepository(resp.getContainerRepository(), resolveRegionKey(tenant.getRegion()));
            evictRegistryCache(tenant);
            return res;
        });
    }

    /**
     * 删除指定容器仓库及其下全部镜像
     */
    public void deleteRepository(Long tenantId, String repositoryId) {
        Tenant tenant = requireTenant(tenantId, "VOLUME_MANAGE");
        String repoId = requireText(repositoryId, "仓库 ID 不能为空");
        withArtifacts(tenant, client -> {
            client.deleteContainerRepository(DeleteContainerRepositoryRequest.builder()
                    .repositoryId(repoId)
                    .build());
            return null;
        });
        evictRegistryCache(tenant);
    }

    /**
     * 删除指定容器镜像版本
     */
    public void deleteImage(Long tenantId, String imageId) {
        Tenant tenant = requireTenant(tenantId, "VOLUME_MANAGE");
        String id = requireText(imageId, "镜像 ID 不能为空");
        withArtifacts(tenant, client -> {
            client.deleteContainerImage(DeleteContainerImageRequest.builder()
                    .imageId(id)
                    .build());
            return null;
        });
        evictRegistryCache(tenant);
    }

    /**
     * 更新租户全局 OCIR 配置（首次推送自动建仓）
     */
    public Map<String, Object> updateConfiguration(Long tenantId, Boolean isRepositoryCreatedOnFirstPush) {
        Tenant tenant = requireTenant(tenantId, "VOLUME_MANAGE");
        String compartmentId = requireCompartmentId(tenant);
        if (isRepositoryCreatedOnFirstPush == null) {
            throw new IllegalArgumentException("isRepositoryCreatedOnFirstPush 不能为空");
        }
        return withArtifacts(tenant, client -> {
            UpdateContainerConfigurationResponse resp = client.updateContainerConfiguration(
                    UpdateContainerConfigurationRequest.builder()
                            .compartmentId(compartmentId)
                            .updateContainerConfigurationDetails(UpdateContainerConfigurationDetails.builder()
                                    .isRepositoryCreatedOnFirstPush(isRepositoryCreatedOnFirstPush)
                                    .build())
                            .build()
            );
            ContainerConfiguration cfg = resp.getContainerConfiguration();
            Map<String, Object> result = new LinkedHashMap<>();
            result.put("namespace", cfg != null ? cfg.getNamespace() : null);
            result.put("isRepositoryCreatedOnFirstPush",
                    cfg != null && Boolean.TRUE.equals(cfg.getIsRepositoryCreatedOnFirstPush()));
            evictRegistryCache(tenant);
            return result;
        });
    }

    private Map<String, Object> serializeRepository(ContainerRepository repo, String regionKey) {
        Map<String, Object> result = new LinkedHashMap<>();
        if (repo == null) {
            return result;
        }
        String endpoint = StringUtils.isNotBlank(regionKey) ? regionKey + ".ocir.io" : "";
        result.put("id", repo.getId());
        result.put("displayName", repo.getDisplayName());
        result.put("namespace", repo.getNamespace());
        result.put("compartmentId", repo.getCompartmentId());
        result.put("isPublic", Boolean.TRUE.equals(repo.getIsPublic()));
        result.put("isImmutable", Boolean.TRUE.equals(repo.getIsImmutable()));
        result.put("imageCount", repo.getImageCount() != null ? repo.getImageCount() : 0);
        result.put("layerCount", repo.getLayerCount() != null ? repo.getLayerCount() : 0);
        result.put("layersSizeInBytes", repo.getLayersSizeInBytes() != null ? repo.getLayersSizeInBytes() : 0L);
        result.put("billableSizeInGBs", repo.getBillableSizeInGBs() != null ? repo.getBillableSizeInGBs() : 0L);
        result.put("lifecycleState", repo.getLifecycleState() != null ? repo.getLifecycleState().getValue() : null);
        result.put("timeCreated", formatDate(repo.getTimeCreated()));
        result.put("timeLastPushed", formatDate(repo.getTimeLastPushed()));
        result.put("fullPath", buildRepoUri(endpoint, repo.getNamespace(), repo.getDisplayName()));
        return result;
    }

    static String normalizeRegionId(String rawRegion) {
        String trimmed = StringUtils.trimToNull(rawRegion);
        if (trimmed == null) {
            return "";
        }
        // NOTE: Tenant.region 可能存中文区域名（如“东京”/“圣何塞”），需先映射到标准 OCI regionId
        String mapped = RegionEnum.getRegionCode(trimmed);
        return StringUtils.isNotBlank(mapped) ? mapped.trim() : trimmed;
    }

    static String resolveRegionKey(String regionId) {
        String normalized = normalizeRegionId(regionId);
        if (StringUtils.isBlank(normalized)) {
            return "";
        }
        try {
            Region region = Region.fromRegionCodeOrId(normalized);
            if (region != null && StringUtils.isNotBlank(region.getRegionCode())) {
                return region.getRegionCode().toLowerCase(Locale.ROOT);
            }
        } catch (Exception ignored) {
            // 回退到标准化后的 regionId（OCIR 同时支持 <region-key>.ocir.io 与 <region-id>.ocir.io）
        }
        return normalized.toLowerCase(Locale.ROOT);
    }

    private static String buildRepoUri(String endpoint, String namespace, String repoName) {
        if (StringUtils.isBlank(repoName)) {
            return "";
        }
        if (StringUtils.isNotBlank(endpoint) && StringUtils.isNotBlank(namespace)) {
            return endpoint + "/" + namespace + "/" + repoName;
        }
        if (StringUtils.isNotBlank(namespace)) {
            return namespace + "/" + repoName;
        }
        return repoName;
    }

    private static String buildPullReference(String repoUri, String version, String digest) {
        if (StringUtils.isBlank(repoUri)) {
            return "";
        }
        if (StringUtils.isNotBlank(version)) {
            return repoUri + ":" + version;
        }
        if (StringUtils.isNotBlank(digest)) {
            return repoUri + "@" + digest;
        }
        return repoUri;
    }

    private Tenant requireTenant(Long tenantId, String permission) {
        if (tenantId == null) {
            throw new IllegalArgumentException("tenantId 不能为空");
        }
        Tenant tenant = tenantRepository.findById(tenantId).orElse(null);
        if (tenant == null) {
            throw new IllegalArgumentException("租户不存在: " + tenantId);
        }
        if (tenant.getCloudType() != 1) {
            throw new IllegalArgumentException("仅支持 OCI 租户访问容器镜像仓库");
        }
        if (StringUtils.isNotBlank(permission)) {
            OciPermissions.require(tenant, permission);
        }
        return tenant;
    }

    private static String requireCompartmentId(Tenant tenant) {
        // NOTE: 本项目中 Tenant.tenancy 存 Tenancy OCID，Tenant.tenantId 存 IAM User OCID（见 OciUtils.getProvider）
        String id = StringUtils.trimToNull(tenant.getTenancy());
        if (id == null) {
            throw new IllegalArgumentException("租户缺少 Tenancy OCID，无法访问容器镜像仓库");
        }
        return id;
    }

    private static String requireText(String value, String message) {
        String trimmed = StringUtils.trimToNull(value);
        if (trimmed == null) {
            throw new IllegalArgumentException(message);
        }
        return trimmed;
    }

    private <R> R withArtifacts(Tenant tenant, Function<Artifacts, R> action) {
        TenantProxyBinder.applyForTenant(tenant);
        Artifacts client = null;
        try {
            SimpleAuthenticationDetailsProvider provider = providerFactory.apply(tenant);
            client = artifactsClientFactory.apply(provider);
            return action.apply(client);
        } finally {
            closeQuietly(client);
            TenantProxyBinder.clear();
        }
    }

    private static void closeQuietly(AutoCloseable resource) {
        if (resource == null) {
            return;
        }
        try {
            resource.close();
        } catch (Exception e) {
            log.debug("关闭 OCI Artifacts 客户端异常: {}", e.getMessage());
        }
    }

    private static String formatDate(Date date) {
        if (date == null) {
            return null;
        }
        SimpleDateFormat fmt = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.ROOT);
        fmt.setTimeZone(TimeZone.getTimeZone("UTC"));
        return fmt.format(date);
    }
}

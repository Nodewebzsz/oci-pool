package com.nodewebzsz.ociserver.service.impl;

import com.oracle.bmc.core.requests.GetBootVolumeRequest;
import com.nodewebzsz.ocicommon.cache.OciCacheKey;
import com.nodewebzsz.ocicommon.cache.OciCacheDomain;
import com.nodewebzsz.ociserver.service.cache.OciMutationMonitor;
import com.nodewebzsz.ociserver.service.cache.OciCacheInvalidator;
import cn.hutool.core.util.IdUtil;
import cn.hutool.core.util.RandomUtil;
import cn.hutool.json.JSONUtil;
import com.nodewebzsz.dao.entity.BootInstance;
import com.nodewebzsz.dao.entity.CloudTenancy;
import com.nodewebzsz.dao.entity.InstanceCloudNetWork;
import com.nodewebzsz.dao.entity.InstanceDetails;
import com.nodewebzsz.dao.entity.OtherBootInstance;
import com.nodewebzsz.dao.entity.RegisterDetail;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.entity.TenantEmailConfig;
import com.nodewebzsz.dao.entity.VpnProxyRecord;
import com.nodewebzsz.dao.entity.VpnProxyTenantBind;
import com.nodewebzsz.dao.repository.BootInstanceRepository;
import com.nodewebzsz.dao.repository.CloudTenancyRepository;
import com.nodewebzsz.dao.repository.OciComputerInfoRepository;
import com.nodewebzsz.dao.repository.OciMultipartUploadRecordRepository;
import com.nodewebzsz.dao.repository.OracleInstanceDetailRepository;
import com.nodewebzsz.dao.repository.OtherBootInstanceRepository;
import com.nodewebzsz.dao.repository.RegisterDetailRepository;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.dao.repository.VpnProxyRecordRepository;
import com.nodewebzsz.dao.repository.VpnProxyTenantBindRepository;
import com.nodewebzsz.ociai.chat.ChatAiService;
import com.nodewebzsz.ocicommon.enums.CloudTypeEnum;
import com.nodewebzsz.ocicommon.enums.RegionEnum;
import com.nodewebzsz.ocicommon.enums.oci.AccountTypeSubEnum;
import com.nodewebzsz.ocicommon.enums.oci.PlanTypeSubEnum;
import com.nodewebzsz.ocicommon.param.OpenRegionNotify;
import com.nodewebzsz.ocicommon.utils.FileUtils;
import com.nodewebzsz.ociserver.config.ProxyContext;
import com.nodewebzsz.ociserver.config.annotations.UseSocksProxy;
import com.nodewebzsz.ociserver.pojo.dto.OciAuditEventDto;
import com.nodewebzsz.ociserver.pojo.dto.OciPageResult;
import com.nodewebzsz.ociserver.pojo.dto.TenantTransferRequest;
import com.nodewebzsz.ociserver.pojo.enums.AccountTypeEnum;
import com.nodewebzsz.ociserver.pojo.enums.MessageEnum;
import com.nodewebzsz.ociserver.pojo.request.AuditLogRequest;
import com.nodewebzsz.ociserver.pojo.request.DeleteOciUserRequest;
import com.nodewebzsz.ociserver.pojo.request.ResetOciPassRequest;
import com.nodewebzsz.ociserver.pojo.request.UpdateOciUserStateRequest;
import com.nodewebzsz.ociserver.service.permissions.AccountPermissionScope;
import com.nodewebzsz.ociserver.service.permissions.ManagedAccountAccessService;
import com.nodewebzsz.ociserver.service.permissions.ManagedDomainRoleService;
import com.nodewebzsz.ociserver.service.permissions.ManagedOciIdentityProvisioner;
import com.nodewebzsz.ociserver.service.permissions.ManagedTenantImportService;
import com.nodewebzsz.ociserver.service.permissions.OciPermissionCatalog;
import com.nodewebzsz.ociserver.service.permissions.OciPermissionDeniedException;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.nodewebzsz.ociserver.pojo.response.PasswordPolicyDetail;
import com.nodewebzsz.ociserver.pojo.response.ResetOciPassResponse;
import com.nodewebzsz.ociserver.service.DbConfigService;
import com.nodewebzsz.ociserver.service.EmailService;
import com.nodewebzsz.ociserver.service.cloud.CloudInstanceServiceFactory;
import com.nodewebzsz.ociserver.utils.oracle.AuditLogUtils;
import com.nodewebzsz.ociserver.utils.oracle.OciClassLoader;
import com.nodewebzsz.ociserver.service.message.factory.MessageFactory;
import com.nodewebzsz.ociserver.service.oracle.OracleInstanceService;
import com.nodewebzsz.ociserver.service.oracle.sync.OciSyncQueueManager;
import com.nodewebzsz.ociserver.pojo.request.BootVolumeUpdateRequest;
import com.nodewebzsz.ociserver.pojo.request.TenancyDetail;
import com.nodewebzsz.ociserver.pojo.request.TenantDTO;
import com.nodewebzsz.ociserver.pojo.response.AccountCheckRes;
import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.pojo.response.BootVolumeRes;
import com.nodewebzsz.ociserver.pojo.response.OciGroupResp;
import com.nodewebzsz.ociserver.pojo.response.TenantPortraitVO;
import com.nodewebzsz.ociserver.service.BootInstanceService;
import com.nodewebzsz.ociserver.service.RegisterDetailService;
import com.nodewebzsz.ociserver.service.TenantService;
import com.nodewebzsz.ociserver.config.task.CreateInstanceTaskV2;
import com.nodewebzsz.ociserver.utils.oracle.OciEmailUtils;
import com.nodewebzsz.ociserver.utils.oracle.OciGateWayUtils;
import com.nodewebzsz.ociserver.utils.oracle.OciUtils;
import com.nodewebzsz.ociserver.utils.oracle.SignOnPolicyUtils;
import com.nodewebzsz.ociserver.utils.oracle.region.OciRegionSubscriptionUtils;
import com.oracle.bmc.auth.SimpleAuthenticationDetailsProvider;
import com.oracle.bmc.core.BlockstorageClient;
import com.oracle.bmc.core.VirtualNetworkClient;
import com.oracle.bmc.core.model.BootVolume;
import com.oracle.bmc.core.model.UpdateBootVolumeDetails;
import com.oracle.bmc.core.requests.ListBootVolumesRequest;
import com.oracle.bmc.core.requests.UpdateBootVolumeRequest;
import com.oracle.bmc.core.responses.ListBootVolumesResponse;
import com.oracle.bmc.core.responses.UpdateBootVolumeResponse;
import com.oracle.bmc.email.model.EmailDomain;
import com.oracle.bmc.http.client.jersey.JerseyHttpProvider;
import com.oracle.bmc.identity.Identity;
import com.oracle.bmc.identity.IdentityClient;
import com.oracle.bmc.identity.model.RegionSubscription;
import com.oracle.bmc.identity.model.User;
import com.oracle.bmc.identity.requests.DeleteMfaTotpDeviceRequest;
import com.oracle.bmc.identity.requests.GetTenancyRequest;
import com.oracle.bmc.identity.requests.ListCompartmentsRequest;
import com.oracle.bmc.identity.requests.ListMfaTotpDevicesRequest;
import com.oracle.bmc.identity.requests.ListUsersRequest;
import com.oracle.bmc.identity.responses.GetTenancyResponse;
import com.oracle.bmc.identity.responses.ListMfaTotpDevicesResponse;
import com.oracle.bmc.identity.model.AddUserToGroupDetails;
import com.oracle.bmc.identity.model.CreateApiKeyDetails;
import com.oracle.bmc.identity.model.CreateGroupDetails;
import com.oracle.bmc.identity.model.CreatePolicyDetails;
import com.oracle.bmc.identity.model.CreateUserDetails;
import com.oracle.bmc.identity.model.DomainSummary;
import com.oracle.bmc.identity.requests.AddUserToGroupRequest;
import com.oracle.bmc.identity.requests.CreateGroupRequest;
import com.oracle.bmc.identity.requests.CreatePolicyRequest;
import com.oracle.bmc.identity.requests.CreateUserRequest;
import com.oracle.bmc.identity.requests.ListDomainsRequest;
import com.oracle.bmc.identity.requests.UploadApiKeyRequest;
import com.oracle.bmc.identity.responses.CreateGroupResponse;
import com.oracle.bmc.identity.responses.CreatePolicyResponse;
import com.oracle.bmc.identity.responses.CreateUserResponse;
import com.oracle.bmc.identity.responses.ListDomainsResponse;
import com.oracle.bmc.identity.responses.UploadApiKeyResponse;
import com.oracle.bmc.core.ComputeClient;
import com.oracle.bmc.core.requests.ListInstancesRequest;
import com.nodewebzsz.ociserver.utils.oracle.OciConsoleUtils;
import com.nodewebzsz.ociserver.config.TenantProxyBinder;
import com.oracle.bmc.Region;
import cn.hutool.core.util.RandomUtil;
import java.io.ByteArrayInputStream;
import java.time.LocalTime;
import java.time.format.DateTimeFormatter;
import java.util.Arrays;
import com.oracle.bmc.identitydomains.model.PasswordPolicy;
import com.oracle.bmc.logging.LoggingManagementClient;
import com.oracle.bmc.model.BmcException;
import com.oracle.bmc.ospgateway.model.Subscription;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.BeanUtils;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Lazy;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.util.CollectionUtils;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;

import javax.annotation.Resource;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Date;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicReference;
import java.util.stream.Collectors;

import static com.nodewebzsz.ocicommon.template.MessageTemplate.MESSAGE_CONFIG_DEAD_ACCOUNT_TEMPLATE;
import static com.nodewebzsz.ocicommon.template.MessageTemplate.MESSAGE_CONFIG_SUCCESS_ACCOUNT_TEMPLATE;
import static com.nodewebzsz.ocicommon.template.MessageTemplate.MESSAGE_CONSOLE_PASSWORD_RESET_WITH_PASSWORD_TEMPLATE;
import static com.nodewebzsz.ocicommon.utils.DateTimeUtils.calculateDaysFromNow;
import static com.nodewebzsz.ocicommon.utils.FileUtils.deleteFile;
import static com.nodewebzsz.ociserver.utils.oracle.OciCliUtils.createVcnAndFlowLogs;
import static com.nodewebzsz.ociserver.utils.oracle.OciUtils.getProvider;

/**
 * @author nodewebzsz
 * @date 2024:10:07日 21:01
 */
@Service
@Slf4j
public class TenantServiceImpl implements TenantService {

    @Value("${baseFile.filePath}")
    private String baseFile;

    @Resource
    private TenantRepository tenantRepository;

    @Resource
    private ManagedTenantImportService managedTenantImportService;

    @Resource
    private ManagedDomainRoleService managedDomainRoleService;

    @Resource
    private ManagedOciIdentityProvisioner managedIdentityProvisioner;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.nodewebzsz.ociai.utils.OciAiClientManager aiClientManager;

    @Resource
    private com.nodewebzsz.ociserver.mock.MockDataService mockDataService;

    @Resource
    private VpnProxyRecordRepository vpnProxyRecordRepository;

    @Resource
    private VpnProxyTenantBindRepository vpnProxyTenantBindRepository;

    @Resource
    private BootInstanceRepository bootInstanceRepository;

    @Resource
    MessageFactory messageFactory;

    @Resource
    OciClassLoader ociClassLoader;

    @Resource
    OracleInstanceService oracleInstanceService;

    @Resource
    OracleInstanceDetailRepository oracleInstanceDetailRepository;

    @Resource
    BootInstanceService bootInstanceService;

    /*@Resource
    TaskRepository taskRepository;*/

    @Resource
    CreateInstanceTaskV2 createInstanceTask;

    @Resource
    OciSyncQueueManager ociSyncQueueManager;

    @Resource
    RegisterDetailRepository registerDetailRepository;

    @Resource
    RegisterDetailService registerDetailService;

    @Resource
    OciComputerInfoRepository ociComputerInfoRepository;

    @Resource
    OtherBootInstanceRepository otherBootInstanceRepository;

    @Resource
    CloudTenancyRepository cloudTenancyRepository;

    @Resource
    CloudInstanceServiceFactory cloudInstanceServiceFactory;

    @Resource
    EmailService emailService;

    @Resource
    OciMultipartUploadRecordRepository ociMultipartUploadRecordRepository;

    @Resource
    AuditLogUtils auditLogUtils;

    @Resource
    OciEmailUtils ociEmailUtils;

    @Resource
    ChatAiService chatAiService;

    @Resource
    @Lazy
    private TenantService self;

    @Resource
    private OciMutationMonitor ociMutationMonitor;

    @Resource
    @Lazy
    private DbConfigService dbConfigService;

    @Override
    @Transactional
    public Page<Tenant> getAllTenants(Integer cloudType, int page, int size) {
        Pageable pageable = PageRequest.of(page, size,Sort.by(
                Sort.Order.desc("createdAt"),
                Sort.Order.asc("region")
        ));

        // 获取父记录
        Page<Tenant> parentTenants = tenantRepository.findByParenIdIsNullOrParenIdAndCloudType( 0L,cloudType, pageable);

        if (parentTenants != null && !parentTenants.getContent().isEmpty()) {
            List<Tenant> modifiedContent = new ArrayList<>();

            // 处理每个父记录
            for (Tenant parent : parentTenants.getContent()) {
                Optional<CloudTenancy> byTenancyNameAndCloudType = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(parent.getTenancy(), cloudType,1);
                if (byTenancyNameAndCloudType.isPresent()){
                    CloudTenancy cloudTenancy = byTenancyNameAndCloudType.get();
                    String cost = cloudTenancy.getAccountCost() == null ? "0" : cloudTenancy.getAccountCost();
                    parent.setDefName(cloudTenancy.getDefName());
                    parent.setAccountCost(cost);
                }else {
                    parent.setDefName(parent.getTenancyName() != null && !parent.getTenancyName().isEmpty() ? parent.getTenancyName() : parent.getUserName());
                    parent.setAccountCost("0");
                }
                // 设置区域名称
                parent.setIdStr(parent.getId().toString());
                String regionName = RegionEnum.getNameByCode(parent.getRegion());
                parent.setRegion(regionName);
                Optional<RegisterDetail> byTenantId = registerDetailRepository.findForTenant(parent.getId(), parent.getTenantId());
                if (byTenantId.isPresent()){
                    RegisterDetail registerDetail = byTenantId.get();
                    parent.setRegisterDetail(registerDetail);
                    Subscription.AccountType accountType = registerDetail.getAccountType();
                    Subscription.PlanType planType = registerDetail.getPlanType();
                    String accountTypeName = AccountTypeSubEnum.getByCode(accountType.getValue()) + PlanTypeSubEnum.getByCode(planType.getValue());
                    if (StringUtils.isNotBlank(accountTypeName)){
                        parent.setAccountTypeName(accountTypeName);
                    }else {
                        parent.setAccountTypeName("未知");
                    }
                    //计算账号天数
                    String activeDays = calculateDaysFromNow(registerDetail.getRegisterTime());
                    parent.setActiveDays(activeDays);
                }else {
                    parent.setAccountTypeName("未知");
                }
                boolean contains = RegionEnum.getSupportAiRegion().contains(RegionEnum.getCodeByName(parent.getRegion()));
                if (contains){
                    parent.setSupportAI(1);
                }
                AtomicReference<Boolean> openInsFlag = new AtomicReference<>(false);
                if (openInsFlag.get().equals(Boolean.FALSE)){
                    Boolean openInsFlagChild = bootInstanceRepository.existsRunningTaskByTenantId(parent.getId());
                    if (openInsFlagChild){
                        openInsFlag.set(true);
                    }
                }
                // 获取并处理子记录
                List<Tenant> children = this.regionList(parent.getId());
                children.removeIf(child -> child.getId().equals(parent.getId()));
                // 核心修复：必须在塞入 parentClone 自身之前判断是否真实存在其他子区域记录！
                boolean hasRealChildren = !children.isEmpty();

                Tenant parentClone = new Tenant();
                BeanUtils.copyProperties(parent, parentClone);
                parentClone.setChildren(null);
                parentClone.setRegion(parent.getRegion());
                children.add(0, parentClone);

                if (hasRealChildren) {
                    children.forEach(child -> {
                        child.setRegion(RegionEnum.getNameByCode(child.getRegion()));
                        child.setIdStr(child.getId().toString());
                        boolean childContains = RegionEnum.getSupportAiRegion().contains(RegionEnum.getCodeByName(child.getRegion()));
                        if (childContains){
                            parent.setSupportAI(1);
                        }
                        child.setChildren(null);
                        child.setHasChildren(false);
                        if (openInsFlag.get().equals(Boolean.FALSE)){
                            boolean b = bootInstanceRepository.existsRunningTaskByTenantId(child.getId());
                            openInsFlag.set(b);
                        }
                    });
                    parent.setChildren(children);
                    parent.setHasChildren(true);
                } else {
                    boolean b = bootInstanceRepository.existsRunningTaskByTenantId(parent.getId());
                    openInsFlag.set(b);
                    parent.setChildren(null);
                    parent.setHasChildren(false);
                }
                parent.setOpenBootFlag(openInsFlag.get());
                modifiedContent.add(parent);
            }

            fillProxyBoundFlags(modifiedContent);
            return new PageImpl<>(modifiedContent, parentTenants.getPageable(), parentTenants.getTotalElements());
        }

        return parentTenants;
    }

    /**
     * 批量标记是否已绑定专属代理 / 是否强制代理（列表护盾）。
     * 绑定记在父租户上时，子区域也算已绑定（继承）。
     * <ul>
     *   <li>绿：已绑定且非强制</li>
     *   <li>橙：已绑定且强制代理</li>
     *   <li>灰：未绑定</li>
     * </ul>
     */
    private void fillProxyBoundFlags(List<Tenant> tenants) {
        if (tenants == null || tenants.isEmpty()) {
            return;
        }
        try {
            // 租户 → 是否强制（true=强制，false=已绑非强制）
            java.util.Map<Long, Boolean> forceByTenant = new java.util.HashMap<>();

            // 1) 新绑定表
            try {
                List<VpnProxyTenantBind> binds = vpnProxyTenantBindRepository.findAll();
                if (binds != null && !binds.isEmpty()) {
                    java.util.Set<Long> proxyIds = new java.util.HashSet<>();
                    for (VpnProxyTenantBind b : binds) {
                        if (b != null && b.getProxyId() != null) {
                            proxyIds.add(b.getProxyId());
                        }
                    }
                    java.util.Map<Long, VpnProxyRecord> proxyMap = new java.util.HashMap<>();
                    if (!proxyIds.isEmpty()) {
                        for (VpnProxyRecord r : vpnProxyRecordRepository.findAllById(proxyIds)) {
                            if (r != null && r.getId() != null) {
                                proxyMap.put(r.getId(), r);
                            }
                        }
                    }
                    for (VpnProxyTenantBind b : binds) {
                        if (b == null || b.getTenantId() == null || b.getProxyId() == null) {
                            continue;
                        }
                        VpnProxyRecord r = proxyMap.get(b.getProxyId());
                        boolean force = r != null && r.getForceProxy() != null && r.getForceProxy() == 1;
                        Boolean prev = forceByTenant.get(b.getTenantId());
                        forceByTenant.put(b.getTenantId(), (prev != null && prev) || force);
                    }
                }
            } catch (Exception ignore) {
                // bind 表尚未创建时忽略，走旧列
            }

            // 2) 兼容旧 tenant_id 列
            List<VpnProxyRecord> boundRecords = vpnProxyRecordRepository.findAllBoundRecords();
            if (boundRecords != null) {
                for (VpnProxyRecord r : boundRecords) {
                    if (r == null || r.getTenantId() == null) {
                        continue;
                    }
                    // 若已从 bind 表写入则合并强制标记
                    boolean force = r.getForceProxy() != null && r.getForceProxy() == 1;
                    Boolean prev = forceByTenant.get(r.getTenantId());
                    forceByTenant.put(r.getTenantId(), (prev != null && prev) || force);
                }
            }
            for (Tenant t : tenants) {
                if (t == null || t.getId() == null) {
                    continue;
                }
                Long bindKey = t.getId();
                boolean bound = forceByTenant.containsKey(bindKey);
                boolean force = bound && Boolean.TRUE.equals(forceByTenant.get(bindKey));
                if (!bound) {
                    Long parenId = t.getParenId();
                    if (parenId != null && parenId > 0L && forceByTenant.containsKey(parenId)) {
                        bindKey = parenId;
                        bound = true;
                        force = Boolean.TRUE.equals(forceByTenant.get(parenId));
                    }
                }
                t.setProxyBound(bound);
                t.setProxyForce(bound && force);
            }
        } catch (Exception e) {
            log.debug("填充代理绑定标识失败: {}", e.getMessage());
        }
    }

    @Override
    @Transactional
    public Page<Tenant> getAllTenantsByParentId(Long Id,Integer cloudType, int page, int size) {
        Pageable pageable = PageRequest.of(page, size,Sort.by(
                Sort.Order.asc("region"),
                Sort.Order.desc("createdAt")
        ));
        Optional<Tenant> byId = tenantRepository.findById(Id);
        if (!byId.isPresent()){
            return null;
        }
        Tenant parent = byId.get();
        List<Tenant> modifiedContent = new ArrayList<>();

        // 处理每个父记录
        Optional<CloudTenancy> byTenancyNameAndCloudType = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(parent.getTenancy(), cloudType,1);
        if (byTenancyNameAndCloudType.isPresent()){
            parent.setDefName(byTenancyNameAndCloudType.get().getDefName());
        }else {
            parent.setDefName(parent.getTenancyName() != null && !parent.getTenancyName().isEmpty() ? parent.getTenancyName() : parent.getUserName());
        }
        // 设置区域名称
        parent.setIdStr(parent.getId().toString());
        String regionName = RegionEnum.getNameByCode(parent.getRegion());
        parent.setRegion(regionName);
        Optional<RegisterDetail> byTenantId = registerDetailRepository.findForTenant(parent.getId(), parent.getTenantId());
        if (byTenantId.isPresent()){
            RegisterDetail registerDetail = byTenantId.get();
            parent.setRegisterDetail(registerDetail);
            Subscription.AccountType accountType = registerDetail.getAccountType();
            Subscription.PlanType planType = registerDetail.getPlanType();
            String accountTypeName = AccountTypeSubEnum.getByCode(accountType.getValue()) + PlanTypeSubEnum.getByCode(planType.getValue());
            if (StringUtils.isNotBlank(accountTypeName)){
                parent.setAccountTypeName(accountTypeName);
            }else {
                parent.setAccountTypeName("未知");
            }
        }else {
            parent.setAccountTypeName("未知");
        }
        boolean contains = RegionEnum.getSupportAiRegion().contains(RegionEnum.getCodeByName(parent.getRegion()));
        if (contains){
            parent.setSupportAI(1);
        }
        AtomicReference<Boolean> openInsFlag = new AtomicReference<>(false);
        if (openInsFlag.get().equals(Boolean.FALSE)){
            Boolean openInsFlagChild = bootInstanceRepository.existsRunningTaskByTenantId(parent.getId());
            if (openInsFlagChild){
                openInsFlag.set(true);
            }
        }
        // 获取并处理子记录
        //List<Tenant> children = tenantRepository.findByParenId(parent.getId());
        List<Tenant> children = this.regionList(parent.getId());
        children.removeIf(child -> child.getId().equals(parent.getId()));
        if (!children.isEmpty()) {
            children.forEach(child -> {
                child.setRegion(RegionEnum.getNameByCode(child.getRegion()));
                child.setIdStr(child.getId().toString());
                boolean childContains = RegionEnum.getSupportAiRegion().contains(RegionEnum.getCodeByName(child.getRegion()));
                if (childContains){
                    parent.setSupportAI(1);
                }
                child.setChildren(null);
            });
            parent.setChildren(children);
            parent.setHasChildren(true);
        } else {
            boolean b = bootInstanceRepository.existsRunningTaskByTenantId(parent.getId());
            openInsFlag.set(b);
            parent.setHasChildren(false);
        }
        parent.setOpenBootFlag(openInsFlag.get());
        modifiedContent.add(parent);

        return new PageImpl<>(modifiedContent, pageable, 1);
    }

    @Transactional(rollbackFor = Exception.class)
    @Override
    public void saveTenant(Tenant tenant, MultipartFile keyFile) throws IOException {
        int cloudType = tenant.getCloudType();
        if (CloudTypeEnum.ORACLE_CLOUD.getType() == cloudType) {
            if (tenantRepository.findByTenantId(tenant.getTenantId()).stream()
                    .anyMatch(OciPermissions::isManaged)) {
                throw new IllegalArgumentException("该用户已作为受限 API 导入，请通过租户列表更新其授权");
            }
            // Direct import retains the supplied identity; it never provisions or changes OCI users.
            // Do not accept client-supplied managed metadata through this legacy model-binding endpoint.
            tenant.setPermissionMode(null);
            tenant.setPermissionsJson(null);
            tenant.setManagedUserName(null);
            tenant.setManagedGroupId(null);
            tenant.setManagedPolicyId(null);
            tenant.setAccountScopeJson(null);
            tenant.setManagedDomainId(null);
            tenant.setManagedDomainUrl(null);
            tenant.setManagedDomainGrantsJson(null);
        }
        if (keyFile != null && !keyFile.isEmpty()) {
            FileUtils.checkFile(baseFile);
            Path filePath = resolveSafeKeyFilePath(baseFile, keyFile.getOriginalFilename());
            Files.createDirectories(filePath.getParent());
            Files.write(filePath, keyFile.getBytes());
            tenant.setKeyFile(filePath.toString());
        }
        String shortCode = RandomUtil.randomString(6);
        String userName = RegionEnum.getRegionCode(tenant.getRegion()) + "_" + shortCode;
        List<RegionSubscription> regionSubscriptions = null;
        TenancyDetail tenancyDetail = null;
        Subscription subscription = null;
        String tenancyName = null;
        String description = null;
        if (CloudTypeEnum.ORACLE_CLOUD.getType() == cloudType){
            try {
                tenancyDetail = ociClassLoader.loadManyRegions(tenant);
            } catch (Exception e) {
                log.warn("保存租户调用 Oracle API 失败: {}", e.getMessage());
                boolean authFailure = (e instanceof BmcException && ((BmcException) e).getStatusCode() == 401)
                        || (e.getMessage() != null && (e.getMessage().contains("NotAuthenticated") || e.getMessage().contains("401")));
                if (authFailure) {
                    throw new IllegalArgumentException("该账号已失效或已被封禁(401 NotAuthenticated)，导入失败");
                }
                throw e;
            }
            subscription = OciGateWayUtils.getAccountTypeInfo(tenant);
            tenancyName = resolveTenancyName(tenancyDetail, tenant);
            description = tenancyDetail.getDescription();
            if (description == null)description = StringUtils.EMPTY;
            regionSubscriptions = tenancyDetail.getRegionSubscriptions();
        }else if (CloudTypeEnum.GOOGLE_CLOUD.getType() == cloudType){
            tenancyName = resolveTenancyName(null, tenant);
            description = StringUtils.EMPTY;
            tenancyDetail = new TenancyDetail();
            tenancyDetail.setAccountTypeEnum(AccountTypeEnum.FREE_ACCOUNT);
            tenant.setRegion(RegionEnum.GCP_REGION.getCode());
        }
        String finalDefName1 = resolveDefName(tenant, tenancyName);
        List<Tenant> tenants = new ArrayList<>();
        long snowflakeNextId = IdUtil.getSnowflakeNextId();
        if (regionSubscriptions == null){
            Tenant tenantAdd = new Tenant();
            BeanUtils.copyProperties(tenant, tenantAdd);
            List<Tenant> tenantList = tenantRepository.queryByUserName(tenantAdd.getUserName());
            if (tenantList.size() > 0){
                userName = RegionEnum.getRegionCode(tenant.getRegion()) + "_" + RandomUtil.randomString(6);
            }else{
                userName = tenantAdd.getUserName();
            }
            long parentId = 0L;
            log.debug("当前区域:{}为主区域", tenant.getRegion());
            tenantAdd.setId(snowflakeNextId);
            tenantAdd.setParenId(parentId);
            tenantAdd.setAccountType(resolveImportedAccountType(subscription, tenancyDetail));
            //只有是主区域的时候保存注册信息
            if (subscription != null) {
                registerDetailService.saveRegisterDetail(snowflakeNextId, tenant.getTenantId(), subscription);
            }
            tenantAdd.setUserName(userName);
            tenantAdd.setRegion(RegionEnum.getRegionCode(tenant.getRegion()));
            tenantAdd.setIsHomeRegion(true);
            tenantAdd.setTenancyName(tenancyName);
            tenantAdd.setTenancyDes(description);
            // 保护自定义名称：优先保留用户已设置的自定义名称，全新导入未设置时才默认等于租户名
            tenantAdd.setDefName(finalDefName1);
            tenants.add(tenantAdd);
        }else{
            for (RegionSubscription regionSubscription : regionSubscriptions) {
                doExecuteTenants(tenants,tenant,regionSubscription,snowflakeNextId,subscription,tenancyDetail,tenancyName,description,finalDefName1);
            }
        }

        log.debug("保存租户的信息是:{}", JSONUtil.toJsonStr(tenants));
        tenantRepository.saveAll(tenants);
        if (cloudType == CloudTypeEnum.ORACLE_CLOUD.getType() && !tenants.isEmpty()) {
            OciCacheInvalidator.evictCredentialsAfterCommit(tenants.get(0));
        }
    }

    @Transactional(rollbackFor = Exception.class)
    @Override
    public List<Tenant> saveTenantInner(Tenant tenant) throws IOException {
        int cloudType = tenant.getCloudType();
        String userName = "";
        List<RegionSubscription> regionSubscriptions = null;
        TenancyDetail tenancyDetail = null;
        Subscription subscription = null;
        String tenancyName = null;
        String description = null;
        if (CloudTypeEnum.ORACLE_CLOUD.getType() == cloudType){
            tenancyDetail = ociClassLoader.loadManyRegionsInner(tenant);
            subscription = OciGateWayUtils.getAccountTypeInfo(tenant);
            tenancyName = resolveTenancyName(tenancyDetail, tenant);
            description = tenancyDetail.getDescription();
            if (description == null)description = StringUtils.EMPTY;
            regionSubscriptions = tenancyDetail.getRegionSubscriptions();
        }else if (CloudTypeEnum.GOOGLE_CLOUD.getType() == cloudType){
            tenancyName = resolveTenancyName(null, tenant);
            description = StringUtils.EMPTY;
            tenancyDetail = new TenancyDetail();
            tenancyDetail.setAccountTypeEnum(AccountTypeEnum.FREE_ACCOUNT);
            tenant.setRegion(RegionEnum.GCP_REGION.getCode());
        }
        String finalDefName2 = resolveDefName(tenant, tenancyName);
        List<Tenant> tenants = new ArrayList<>();
        long snowflakeNextId = IdUtil.getSnowflakeNextId();
        if (regionSubscriptions == null){
            Tenant tenantAdd = new Tenant();
            BeanUtils.copyProperties(tenant, tenantAdd);
            List<Tenant> tenantList = tenantRepository.queryByUserName(tenantAdd.getUserName());
            if (tenantList.size() > 0){
                //重复
                userName = tenantAdd.getUserName() +"_" +RegionEnum.getRegionCode(tenant.getRegion()) +"_" + System.currentTimeMillis();
            }else{
                userName = tenantAdd.getUserName();
            }
            long parentId = 0L;
            log.debug("当前区域:{}为主区域", tenant.getRegion());
            tenantAdd.setId(snowflakeNextId);
            tenantAdd.setParenId(parentId);
            tenantAdd.setAccountType(resolveImportedAccountType(subscription, tenancyDetail));
            //只有是主区域的时候保存注册信息
            if (subscription != null) {
                registerDetailService.saveRegisterDetail(snowflakeNextId, tenant.getTenantId(), subscription);
            }
            tenantAdd.setUserName(userName);
            tenantAdd.setRegion(RegionEnum.getRegionCode(tenant.getRegion()));
            tenantAdd.setIsHomeRegion(true);
            tenantAdd.setTenancyName(tenancyName);
            tenantAdd.setTenancyDes(description);
            // 保护自定义名称：优先保留用户已设置的自定义名称，全新导入未设置时才默认等于租户名
            tenantAdd.setDefName(finalDefName2);
            tenants.add(tenantAdd);
        }else{
            for (RegionSubscription regionSubscription : regionSubscriptions) {
                doExecuteTenants(tenants,tenant,regionSubscription,snowflakeNextId,subscription,tenancyDetail,tenancyName,description,finalDefName2);
            }
        }

        log.debug("保存租户的信息是:{}", JSONUtil.toJsonStr(tenants));
        tenantRepository.saveAll(tenants);
        return tenants;
    }

    private void doExecuteTenants(List<Tenant> tenants,Tenant tenant,RegionSubscription regionSubscription,Long snowflakeNextId,Subscription subscription,TenancyDetail tenancyDetail,String tenancyName,String description,String defName) {
        Tenant tenantAdd = new Tenant();
        BeanUtils.copyProperties(tenant, tenantAdd);
        List<Tenant> tenantList = tenantRepository.queryByUserName(tenantAdd.getUserName());
        String userName = "";
        if (tenantList.size() > 0){
            //重复
            userName = tenantAdd.getUserName() +"_" +regionSubscription.getRegionName() +"_" + System.currentTimeMillis();
        }else{
            userName = tenantAdd.getUserName();
        }
        long parentId = 0L;
        Boolean isHomeRegion = regionSubscription.getIsHomeRegion();
        if (isHomeRegion){
            log.debug("当前区域:{}为主区域", regionSubscription.getRegionName() );
            tenantAdd.setId(snowflakeNextId);
            tenantAdd.setParenId(parentId);
            tenantAdd.setAccountType(resolveImportedAccountType(subscription, tenancyDetail));
            //只有是主区域的时候保存注册信息
            if (subscription != null){
                registerDetailService.saveRegisterDetail(snowflakeNextId, tenant.getTenantId(), subscription);
            }
        }else{
            log.info("当前区域:{}为附区域", regionSubscription.getRegionName());
            tenantAdd.setId(IdUtil.getSnowflakeNextId());
            tenantAdd.setParenId(snowflakeNextId);
        }

        //保存网络信息
        /*List<InstanceCloudNetWork> instanceCloudNetWorkList = doCreateCloudNetWork(tenant);
        oracleCloudNetworkService.saveBatch(instanceCloudNetWorkList);*/

        tenantAdd.setUserName(userName);
        tenantAdd.setRegion(regionSubscription.getRegionName());
        tenantAdd.setIsHomeRegion(regionSubscription.getIsHomeRegion());
        tenantAdd.setTenancyName(tenancyName);
        tenantAdd.setTenancyDes(description);
        tenantAdd.setDefName(defName);
        tenants.add(tenantAdd);
    }

    /**
     * 智能解析并保护租户名称：
     * 1. 优先采用 OCI 官方返回的 tenancyName（需非空且不是 ocid1.）
     * 2. 次优先保留原有传入的租户名（用户导入时输入的名称），严禁退化覆盖为 OCID
     * 3. 再次使用用户已设置的自定义名称
     * 4. 兜底才使用 userName
     */
    private String resolveTenancyName(TenancyDetail tenancyDetail, Tenant tenant) {
        String apiName = tenancyDetail != null ? tenancyDetail.getTenancyName() : null;
        if (StringUtils.isNotBlank(apiName) && !apiName.startsWith("ocid1.")) {
            return apiName;
        }
        String existingName = tenant != null ? tenant.getTenancyName() : null;
        if (StringUtils.isNotBlank(existingName) && !existingName.startsWith("ocid1.")) {
            return existingName;
        }
        String defName = tenant != null ? tenant.getDefName() : null;
        if (StringUtils.isNotBlank(defName) && !defName.startsWith("ocid1.")) {
            return defName;
        }
        return (tenant != null && StringUtils.isNotBlank(tenant.getUserName())) ? tenant.getUserName() : "Unknown";
    }

    /**
     * 智能解析并保护自定义名称：
     * 1. 如果已有用户修改过的有效 defName（非空且非 OCID），必须原样保护保留！
     * 2. 如果 CloudTenancy 库表存有该租户的 defName，也优先保留！
     * 3. 只有全新的租户且从未设置过自定义名称时，才默认等于租户名。
     */
    private String resolveDefName(Tenant tenant, String resolvedTenancyName) {
        String existingDefName = tenant != null ? tenant.getDefName() : null;
        if (StringUtils.isNotBlank(existingDefName) && !existingDefName.startsWith("ocid1.")) {
            return existingDefName;
        }
        if (tenant != null && StringUtils.isNotBlank(tenant.getTenancy())) {
            try {
                Optional<CloudTenancy> ct = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(tenant.getTenancy(), tenant.getCloudType(), 1);
                if (ct.isPresent() && StringUtils.isNotBlank(ct.get().getDefName()) && !ct.get().getDefName().startsWith("ocid1.")) {
                    return ct.get().getDefName();
                }
            } catch (Exception ignored) {
            }
        }
        return resolvedTenancyName;
    }

    /**
    * 获取租户区域下的网络信息
    */
    @Override
    public List<InstanceCloudNetWork> doCreateCloudNetWork(Tenant tenant) {
        List<InstanceCloudNetWork> instanceCloudNetWorkList = new ArrayList<>();
        SimpleAuthenticationDetailsProvider provider = getProvider(tenant);
        try (VirtualNetworkClient virtualNetworkClient = VirtualNetworkClient.builder().build(provider);
             LoggingManagementClient loggingManagementClient = LoggingManagementClient.builder().build(provider);) {
             instanceCloudNetWorkList = createVcnAndFlowLogs(tenant.getTenantId(), tenant.getRegion(), tenant.getCloudType() , virtualNetworkClient, loggingManagementClient, provider.getTenantId(), 1);
        } catch (Exception e) {
            log.error("创建vcn和日志组失败:", e);
        }
        return instanceCloudNetWorkList;
    }

    @Transactional
    @Override
    public List<Tenant> updateTenancyDetail(String tenantId) {
        List<Tenant> tenants = new ArrayList<>();
        Tenant tenant = getById(Long.valueOf(tenantId));
        if (tenant != null){
            if (OciPermissions.isManaged(tenant)) {
                return managedTenantImportService.refreshRegions(tenant);
            }
            try {
                // 关键保护：删除前暂存该租户已有的真实租户名与自定义名称，防止重新入库时被抹除为 OCID
                String oldTenancyName = tenant.getTenancyName();
                String oldDefName = tenant.getDefName();

                self.deleteApi(Long.valueOf(tenantId),Boolean.FALSE);
                Path path = Paths.get(tenant.getKeyFile()).toAbsolutePath().normalize();
                tenant.setTmpKeyFile(path.toAbsolutePath().toString());

                // 回填到临时租户对象中供 saveTenantInner 识别与保护
                tenant.setTenancyName(oldTenancyName);
                tenant.setDefName(oldDefName);

                tenants = self.saveTenantInner(tenant);
            } catch (IOException e) {
                throw new RuntimeException(e);
            }
        }
        return tenants;
    }

    /**
    * 获取已经订阅的区域列表
    */
    @Override
    public List<RegionSubscription> regionSub(long tenantId) {
        return regionSub(tenantId, false);
    }

    @Override
    public List<RegionSubscription> regionSub(long tenantId, boolean refresh) {
        Tenant tenant = getById(tenantId);
        return OciRegionSubscriptionUtils.getSubscribedRegions(tenant, refresh);
    }

    @Override
    @Transactional
    public boolean updateCustomName(Tenant tenant, String defName) {
        Optional<CloudTenancy> byTenancyName = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(tenant.getTenancy(),tenant.getCloudType(),1);
        if (byTenancyName.isPresent()){
            CloudTenancy cloudTenancy = byTenancyName.get();
            cloudTenancy.setTenancyName(tenant.getTenancy());
            cloudTenancy.setDefName(defName);
            cloudTenancy.setCloudType(tenant.getCloudType());
            cloudTenancy.setType(1);
            cloudTenancyRepository.save(cloudTenancy);
        }else{
            CloudTenancy cloudTenancy = new CloudTenancy();
            cloudTenancy.setTenancyName(tenant.getTenancy());
            cloudTenancy.setCloudType(tenant.getCloudType());
            cloudTenancy.setDefName(defName);
            cloudTenancy.setType(1);
            cloudTenancyRepository.save(cloudTenancy);
        }
        return true;
    }

    @Override
    public boolean updateAccountCost(Tenant tenant, String newCost) {
        Optional<CloudTenancy> byTenancyName = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(tenant.getTenancy(),tenant.getCloudType(),1);
        if (byTenancyName.isPresent()){
            CloudTenancy cloudTenancy = byTenancyName.get();
            cloudTenancy.setTenancyName(tenant.getTenancy());
            cloudTenancy.setAccountCost(newCost);
            cloudTenancy.setCloudType(tenant.getCloudType());
            cloudTenancy.setType(1);
            cloudTenancyRepository.save(cloudTenancy);
        }else{
            CloudTenancy cloudTenancy = new CloudTenancy();
            cloudTenancy.setTenancyName(tenant.getTenancy());
            cloudTenancy.setCloudType(tenant.getCloudType());
            cloudTenancy.setAccountCost(newCost);
            cloudTenancy.setType(1);
            cloudTenancyRepository.save(cloudTenancy);
        }
        return true;
    }

    @Override
    public Page<Tenant> findParentTenant(int cloudType, int page, int size) {
        Pageable pageable = PageRequest.of(page, size,Sort.by(
                Sort.Order.asc("region"),
                Sort.Order.desc("createdAt")
        ));

        // 获取父记录
        return tenantRepository.findParentTenant( cloudType, pageable);
    }


    /**
    * @Description: updateUserPasswordPolicy
    * @Param: [java.lang.String, boolean, java.lang.Integer]
    * @return: void
     * enablePasswordExpiry
     * true 表示启用强制修改密码
     * false 表示禁用强制修改密码
    * @Author: nodewebzsz
    * @Date: 8/24/25 3:56 PM
    */
    @Override
    public Boolean updateUserPasswordPolicy(String tenantId, boolean enablePasswordExpiry, Integer expiryDays) {
        if (enablePasswordExpiry) {
            int days = expiryDays == null ? 120 : expiryDays;
            if (days < 0 || days > 365) {
                throw new IllegalArgumentException("过期天数必须在0-365之间");
            }
            expiryDays = days;
        }
        Tenant tenant = tenantRepository.findById(Long.valueOf(tenantId)).get();
        Boolean result = Boolean.TRUE;
        if (enablePasswordExpiry){
            result =  OciUtils.enablePasswordExpirationWithAutoDomain(tenant, expiryDays);
        }else{
            result = OciUtils.disablePasswordExpirationWithAutoDomain(tenant);
        }
        return result;
    }

    @Override
    public List<PasswordPolicyDetail> getPasspolicy(String tenantId) {
        Tenant tenant = tenantRepository.findById(Long.valueOf(tenantId)).get();
        List<PasswordPolicyDetail> result = new ArrayList<>();
        List<PasswordPolicy> currentPasswordPolicy = OciUtils.getCurrentPasswordPolicy(tenant);
        if (!CollectionUtils.isEmpty(currentPasswordPolicy)){
            for (PasswordPolicy passwordPolicy : currentPasswordPolicy) {
                PasswordPolicy.PasswordStrength passwordStrength = passwordPolicy.getPasswordStrength();
                PasswordPolicyDetail passwordPolicyDetail = new PasswordPolicyDetail();
                passwordPolicyDetail.setName(passwordPolicy.getName());
                passwordPolicyDetail.setPasswordStrength(passwordStrength != null ? passwordStrength.getValue() : null);
                passwordPolicyDetail.setPriority(passwordPolicy.getPriority());
                Integer passwordExpiresAfter = passwordPolicy.getPasswordExpiresAfter();
                boolean enabled = passwordExpiresAfter != null && passwordExpiresAfter > 0;
                passwordPolicyDetail.setEnablePasswordExpiry(enabled);
                passwordPolicyDetail.setExpiryDays(passwordExpiresAfter != null ? passwordExpiresAfter : 0);
                passwordPolicyDetail.setEditable(
                        PasswordPolicy.PasswordStrength.Custom.equals(passwordStrength)
                                && OciUtils.isPasswordPolicyReplaceable(passwordPolicy));
                passwordPolicyDetail.setManaged(
                        OciUtils.MANAGED_PASSWORD_POLICY_NAME.equals(passwordPolicy.getName()));
                result.add(passwordPolicyDetail);
            }
        }
        return result;
    }

    @Override
    public List<Tenant> querySupportAiRecords(int cloudType) {
        List<Tenant> all = tenantRepository.findAll();
        List<Tenant> newList = new ArrayList<>();
        if (!CollectionUtils.isEmpty( all)){
            for (Tenant tenant : all) {
                if (tenant.getCloudType() == cloudType){
                    boolean contains = RegionEnum.getSupportAiRegion().contains(RegionEnum.getCodeByName(tenant.getRegion()));
                    if (contains){
                        newList.add(tenant);
                    }
                }
            }
        }
        return newList;
    }

    @Override
    public ApiResponse resetPassword(ResetOciPassRequest request) {
        String userId = request.getUserId();
        Tenant tenant = tenantRepository.findById(Long.valueOf(request.getTenantId()))
                .orElseThrow(() -> new IllegalArgumentException("租户不存在"));
        ManagedAccountAccessService.requireUserAction(tenant, "USER_PASSWORD_RESET", userId);
        try {
            ResetOciPassResponse resetOciPassResponse;
            if (ManagedAccountAccessService.useDomainUserManager(tenant, "USER_PASSWORD_RESET", userId)) {
                try (com.oracle.bmc.identitydomains.IdentityDomainsClient domains =
                             ManagedAccountAccessService.openDomainClient(tenant)) {
                    com.oracle.bmc.identitydomains.model.User user =
                            ManagedAccountAccessService.resolveDomainUser(domains, tenant, userId);
                    domains.putUserPasswordResetter(
                            com.oracle.bmc.identitydomains.requests.PutUserPasswordResetterRequest.builder()
                                    .userPasswordResetterId(user.getId())
                                    .userPasswordResetter(com.oracle.bmc.identitydomains.model.UserPasswordResetter.builder()
                                            .schemas(Collections.singletonList("urn:ietf:params:scim:schemas:oracle:idcs:UserPasswordResetter"))
                                            .bypassNotification(false).build()).build());
                    resetOciPassResponse = new ResetOciPassResponse();
                    resetOciPassResponse.setSuccess(true);
                    resetOciPassResponse.setEmailSent(true);
                    resetOciPassResponse.setResetTime(com.nodewebzsz.ocicommon.utils.DateTimeUtils.formatDate(new Date()));
                    resetOciPassResponse.setMessage("密码重置请求已完成，请用户查收身份域发送的重置邮件");
                }
            } else {
                resetOciPassResponse = SignOnPolicyUtils.resetPass(tenant, userId);
            }
            resetOciPassResponse.setLoginUser(request.getUserName());
            if (StringUtils.isNotBlank(resetOciPassResponse.getTemporaryPassword())) {
                // 重置成功，发送通知
                try {
                    messageFactory.getType(MessageEnum.TELEGRAM).sendMessageTemplate(
                            "控制台密码重置成功，用户：" + request.getUserName()
                                    + "。请在本次操作结果中查看临时密码。");
                } catch (Exception notificationError) {
                    log.warn("密码重置已完成，但发送结果通知失败");
                }
            }
            return ApiResponse.success(resetOciPassResponse);
        } catch (OciPermissionDeniedException e) {
            throw e;
        } catch (com.oracle.bmc.model.BmcException e) {
            log.warn("OCI 密码重置失败，HTTP状态：{}", e.getStatusCode());
            return ApiResponse.error("密码重置未完成：OCI 拒绝请求或目标用户不可用（HTTP " + e.getStatusCode() + "）");
        } catch (Exception e) {
            log.warn("密码重置未完成");
            return ApiResponse.error("密码重置未完成，请检查用户状态及身份域配置");
        }
    }

    @Override
    public ApiResponse updateUserState(UpdateOciUserStateRequest request) {
        if (request.getActive() == null) throw new IllegalArgumentException("必须明确指定启用或禁用");
        Tenant tenant = tenantRepository.findById(Long.valueOf(request.getTenantId()))
                .orElseThrow(() -> new IllegalArgumentException("租户不存在"));
        ManagedAccountAccessService.requireUserAction(tenant, "DOMAIN_USER_MANAGE", request.getUserId());
        try (com.oracle.bmc.identitydomains.IdentityDomainsClient domains =
                     ManagedAccountAccessService.openDomainClient(tenant)) {
            com.oracle.bmc.identitydomains.model.User user =
                    ManagedAccountAccessService.resolveDomainUser(domains, tenant, request.getUserId());
            domains.putUserStatusChanger(com.oracle.bmc.identitydomains.requests.PutUserStatusChangerRequest.builder()
                    .userStatusChangerId(user.getId())
                    .userStatusChanger(com.oracle.bmc.identitydomains.model.UserStatusChanger.builder()
                            .schemas(Collections.singletonList("urn:ietf:params:scim:schemas:oracle:idcs:UserStatusChanger"))
                            .active(request.getActive()).build()).build());
            Map<String, Object> result = new HashMap<>();
            result.put("userId", request.getUserId());
            result.put("active", request.getActive());
            result.put("message", request.getActive() ? "用户已启用" : "用户已禁用");
            return ApiResponse.success(result);
        } catch (OciPermissionDeniedException e) {
            throw e;
        } catch (com.oracle.bmc.model.BmcException e) {
            log.warn("OCI 用户状态修改失败，HTTP状态：{}", e.getStatusCode());
            return ApiResponse.error("用户状态未修改：OCI 拒绝请求或目标用户不可用（HTTP " + e.getStatusCode() + "）");
        }
    }

    @Override
    public ApiResponse enableEmailService(Map<String, Object> request) {
        try {
            Object emailDomain = request.get("emailDomain");
            if (emailDomain == null) {
                return ApiResponse.error("邮件域名不能为空");
            }
            String emailDomainName = emailDomain.toString();
            // 参数验证
            Object tenantIdObj = request.get("tenantId");
            if (tenantIdObj == null) {
                return ApiResponse.error("租户ID不能为空");
            }

            Long tenantId;
            try {
                tenantId = Long.valueOf(tenantIdObj.toString());
            } catch (NumberFormatException e) {
                return ApiResponse.error("租户ID格式错误");
            }
            Tenant tenant = getById(tenantId);
            if (tenant == null) {
                return ApiResponse.error("租户不存在");
            }

            // 检查是否已经启用过邮件服务
            if (tenant.getEmailEnable() == 1) {
                EmailDomain emailDomainByName = ociEmailUtils.findEmailDomainByName(tenant, emailDomainName);
                if (emailDomainByName != null){
                    log.warn("当前租户已经启用过邮件服务,且输入的邮箱域名和当前租户的邮箱域名一致");
                    TenantEmailConfig tenantEmailConfig = emailService.getTenantEmailConfigByName(emailDomainName);
                    if (tenantEmailConfig != null){
                        //查询租户id是否存在
                        Optional<Tenant> byId = tenantRepository.findById(tenantEmailConfig.getTenantId());
                        if (!byId.isPresent()){
                            //需要重新绑定
                            emailService.update(tenant,tenantEmailConfig);
                            log.info("租户[{}]邮件服务重新绑定成功", tenantId);
                            return ApiResponse.success();
                        }
                    }
                }

            }

            ApiResponse apiResponse = emailService.enableEmailForTenant(tenant, emailDomainName, tenantId);
            if (null == apiResponse || !apiResponse.isSuccess()){
                tenant.setEmailEnable(0);
            }else{
                // 更新租户邮件启用状态
                tenant.setEmailEnable(1);
            }
            tenantRepository.save(tenant);
            log.info("租户[{}]邮件服务启用成功", tenantId);
            return ApiResponse.success();

        } catch (Exception e) {
            log.error("启用邮件服务时发生异常", e);
            return ApiResponse.error("启用邮件服务失败: " + e.getMessage());
        }
    }

    @Override
    public ApiResponse getEmailServiceStatus(Long tenantId) {
        return null;
    }

    @Override
    public ApiResponse disableEmailService(Map<String, Object> request) {
        return null;
    }

    @Override
    public ApiResponse testEmailService(Map<String, Object> request) {
        return null;
    }

    @Override
    public ApiResponse deleteUser(DeleteOciUserRequest request) {
        String userId = request.getUserId();
        Tenant tenant = tenantRepository.findById(Long.valueOf(request.getTenantId()))
                .orElseThrow(() -> new IllegalArgumentException("租户不存在"));
        ManagedAccountAccessService.requireUserAction(tenant, "USER_DELETE", userId);
        try {
            if (ManagedAccountAccessService.useDomainUserManager(tenant, "USER_DELETE", userId)) {
                try (com.oracle.bmc.identitydomains.IdentityDomainsClient domains =
                             ManagedAccountAccessService.openDomainClient(tenant)) {
                    com.oracle.bmc.identitydomains.model.User user =
                            ManagedAccountAccessService.resolveDomainUser(domains, tenant, userId);
                    domains.deleteUser(com.oracle.bmc.identitydomains.requests.DeleteUserRequest.builder()
                            .userId(user.getId()).build());
                }
                return ApiResponse.success("删除用户成功");
            }
            if (OciPermissions.isManaged(tenant)) {
                try (IdentityClient identity = IdentityClient.builder()
                        .clientConfigurator(ProxyContext.get()).build(getProvider(tenant))) {
                    identity.deleteUser(com.oracle.bmc.identity.requests.DeleteUserRequest.builder()
                            .userId(userId).build());
                }
                return ApiResponse.success("删除用户成功");
            }
            SignOnPolicyUtils.deleteUser(tenant,userId);
            return ApiResponse.success("删除用户成功");
        } catch (Exception e) {
            log.warn("删除用户失败");
            return ApiResponse.error("删除用户失败，请检查目标用户、用户组和 OCI 权限");
        }
    }

    @Override
    public SseEmitter streamAccountCheckProgress() {
        // 不设置超时，确保长连接持续存在
        SseEmitter emitter = new SseEmitter(0L);

        new Thread(() -> {
            try {
                // 1. 获取租户信息
                Page<Tenant> allTenants = findParentTenant(1, 0, 1000);

                if (allTenants == null) {
                    emitter.send(SseEmitter.event().name("error").data("没有获取到租户信息"));
                    emitter.complete();
                    return;
                }

                List<Tenant> all = allTenants.getContent();
                int totalAccounts = all.size();
                int activeAccounts = 0;
                int inactiveAccounts = 0;
                List<String> inactiveAccountNames = new ArrayList<>();

                // 2. 推送检测开始信息
                Map<String, Object> startData = new HashMap<>();
                startData.put("message", "开始检测，共 " + totalAccounts + " 个账号...");
                startData.put("total", totalAccounts);
                emitter.send(SseEmitter.event().name("start").data(startData));


                // 3. 遍历检测
                List<Long> noActiveIds = new ArrayList<>();
                List<String> failedCheckNames = new ArrayList<>();
                if (!CollectionUtils.isEmpty(all)) {
                    for (int i = 0; i < all.size(); i++) {
                        Tenant tenant = all.get(i);
                        String username = tenant.getUserName();
                        try {
                            ResponseEntity<?> responseEntity = oracleInstanceService.checkAccountStatus(tenant.getId());
                            boolean isActive = isStatusSuccess(responseEntity);

                            if (isActive) {
                                activeAccounts++;
                                emitter.send(SseEmitter.event()
                                        .name("progress")
                                        .data(String.format("✅ [%d/%d] %s 正常", i + 1, totalAccounts, username)));
                            } else if ("auth".equals(probeErrorKind(responseEntity))) {
                                // 认证类失败(401/NotAuthenticated)才是真死账号，才置为失效
                                noActiveIds.add(tenant.getId());
                                inactiveAccounts++;
                                inactiveAccountNames.add(username);
                                emitter.send(SseEmitter.event()
                                        .name("progress")
                                        .data(String.format("❌ [%d/%d] %s 异常(账号已失效或已被封禁)", i + 1, totalAccounts, username)));
                            } else {
                                // 瞬时故障(网络/代理/服务端错误)不判死，状态保持不变，下次检测再确认
                                failedCheckNames.add(username);
                                emitter.send(SseEmitter.event()
                                        .name("progress")
                                        .data(String.format("⚠️ [%d/%d] %s 检测失败(网络原因，本次不判死)", i + 1, totalAccounts, username)));
                            }

                            // 轻微延迟，避免过快推送导致前端无法及时显示
                            Thread.sleep(300);

                        } catch (Exception ex) {
                            log.warn("检测账号失败 {}: {}", username, ex.getMessage());
                            emitter.send(SseEmitter.event()
                                    .name("progress")
                                    .data(String.format("⚠️ [%d/%d] %s 检测失败：%s", i + 1, totalAccounts, username, ex.getMessage())));
                        }
                    }
                }

                // 4. 推送最终结果
                AccountCheckRes result = new AccountCheckRes(totalAccounts, activeAccounts, inactiveAccounts, inactiveAccountNames);
                emitter.send(SseEmitter.event().name("complete").data(result));

                // 5. 发送 Telegram 消息
                try {
                    //处理失效账号
                    if (!noActiveIds.isEmpty()) {
                        tenantRepository.batchUpdateStatusToInactive(noActiveIds);
                    }

                    if (!inactiveAccountNames.isEmpty()) {
                        messageFactory.getType(MessageEnum.TELEGRAM)
                                .sendMessageTemplate(String.format(MESSAGE_CONFIG_DEAD_ACCOUNT_TEMPLATE,
                                        totalAccounts, inactiveAccounts, StringUtils.join(inactiveAccountNames, ",")));
                    } else {
                        messageFactory.getType(MessageEnum.TELEGRAM)
                                .sendMessageTemplate(String.format(MESSAGE_CONFIG_SUCCESS_ACCOUNT_TEMPLATE, totalAccounts));
                    }

                    // 网络类失败单独提示，不与死亡账号混淆
                    if (!failedCheckNames.isEmpty()) {
                        messageFactory.getType(MessageEnum.TELEGRAM)
                                .sendMessageTemplate(String.format("⚠️ 有 %d 个账号因网络原因检测失败(未判死，保持原状态)：%s",
                                        failedCheckNames.size(), StringUtils.join(failedCheckNames, ",")));
                    }
                } catch (Exception e) {
                    log.warn("发送消息失败: {}", e.getMessage(), e);
                }

                emitter.complete();

            } catch (Exception e) {
                log.error("检测异常", e);
                try {
                    emitter.send(SseEmitter.event().name("error").data("检测异常：" + e.getMessage()));
                } catch (IOException ignored) {}
                emitter.completeWithError(e);
            }
        }).start();

        return emitter;
    }

    /**
    * @Description: 查询租户的审计日志
    * @Param: [java.lang.String]
    * @return: com.nodewebzsz.ociserver.pojo.response.base.ApiResponse
    * @Author: nodewebzsz
    * @Date: 10/31/25 1:47 PM
    */
    @Override
    @UseSocksProxy
    public ApiResponse queryAuditLogs(AuditLogRequest auditLogRequest) {
        try {
            Tenant tenant = tenantRepository.findById(Long.valueOf(auditLogRequest.getTenantId()))
                    .orElseThrow(() -> new RuntimeException("未找到对应租户"));

            OciPageResult<OciAuditEventDto> result;
            if (auditLogRequest.getStartDate() != null && !auditLogRequest.getStartDate().isEmpty()) {
                result = auditLogUtils.listAuditEventsByDateRange(
                        tenant,
                        auditLogRequest.getStartDate(),
                        auditLogRequest.getEndDate(),
                        auditLogRequest.getPageToken());
            } else {
                int days = auditLogRequest.getDays() > 0 ? auditLogRequest.getDays() : 1;
                result = auditLogUtils.listRecentAuditEvents(
                        tenant, days, auditLogRequest.getPageToken());
            }

            // 空结果：仅在显式演示模式下返回 mock，且必须带 mock 标记让前端能提示「演示数据」
            if ((result == null || result.getData() == null || result.getData().isEmpty())
                    && mockDataService.isMockEnabled()) {
                log.warn("审计日志查询结果为空，返回演示数据（MODERN_UI_MOCK_DATA=true）");
                return ApiResponse.success(mockAuditPage());
            }
            return ApiResponse.success(result);

        } catch (IllegalArgumentException e) {
            // 参数非法（日期格式 / 区间超限）：明确报错，绝不回退 mock，
            // 否则用户会把假数据当成「该区间没有日志」
            log.warn("审计日志查询参数非法: {}", e.getMessage());
            return ApiResponse.error(400, e.getMessage());
        } catch (Exception e) {
            log.warn("审计日志查询出现异常, 原因: {}", e.getMessage(), e);
            if (mockDataService.isMockEnabled()) {
                log.warn("审计日志查询失败，返回演示数据（MODERN_UI_MOCK_DATA=true）");
                return ApiResponse.success(mockAuditPage());
            }
            return ApiResponse.error("审计日志查询失败：" + e.getMessage());
        }
    }

    /**
     * 构造带 mock 标记的演示数据分页结果。
     * 统一返回 OciPageResult 形态（而非裸 List），使真实/演示两条路径的响应结构一致。
     */
    private OciPageResult<Map<String, Object>> mockAuditPage() {
        return OciPageResult.<Map<String, Object>>builder()
                .data(mockDataService.auditEvents())
                .nextPageToken(null)
                .mock(true)
                .build();
    }

    @Override
    public ResponseEntity<?> exportData() {
        Page<Tenant> allTenants = this.getAllTenants(1, 0, 1000);
        List<Tenant> tenants = allTenants.getContent();
        return doExport( tenants);
    }

    @Override
    public ResponseEntity<?> exportData(Long Id) {
        Page<Tenant> allTenantsByParentId = getAllTenantsByParentId(Id, 1, 0, 1000);
        List<Tenant> tenants = allTenantsByParentId.getContent();
        return doExport(tenants);
    }


    private ResponseEntity<?> doExport(List<Tenant> tenants){
        try {
            List<Map<String, Object>> result = new ArrayList<>();
            for (Tenant tenant : tenants) {
                Map<String, Object> tenantData = new HashMap<>();

                // 基本租户信息
                tenantData.put("id", tenant.getId());
                tenantData.put("tenant_id", tenant.getTenantId());
                tenantData.put("user_name", tenant.getUserName());
                putManagedPermissions(tenantData, tenant);
                tenantData.put("fingerprint", tenant.getFingerprint());
                tenantData.put("tenancy", tenant.getTenancy());
                tenantData.put("region", RegionEnum.getRegionCode(tenant.getRegion()));
                tenantData.put("created_at", tenant.getCreatedAt());
                tenantData.put("api_synced", Boolean.FALSE);
                tenantData.put("enable_icmp", tenant.getEnableIcmp());
                tenantData.put("enable_all_protocol", tenant.getEnableAllProtocol());
                tenantData.put("is_home_region", tenant.getIsHomeRegion());
                tenantData.put("paren_id", tenant.getParenId());
                tenantData.put("tenancy_name", tenant.getTenancyName());
                tenantData.put("tenancy_des", tenant.getTenancyDes());
                tenantData.put("account_type", tenant.getAccountType());
                tenantData.put("cloud_type", tenant.getCloudType());
                tenantData.put("region_en", tenant.getRegionEn());
                tenantData.put("id_str", tenant.getIdStr());
                tenantData.put("email_address", tenant.getEmailAddress());

                // 读取密钥文件内容
                String keyFilePath = tenant.getKeyFile();
                if (keyFilePath != null && !keyFilePath.isEmpty()) {
                    try {
                        String keyFileContent = new String(Files.readAllBytes(Paths.get(keyFilePath)), StandardCharsets.UTF_8);
                        tenantData.put("key_file_content", keyFileContent);
                    } catch (IOException e) {
                        log.warn("无法读取密钥文件: {}, 错误: {}", keyFilePath, e.getMessage());
                        tenantData.put("key_file_content", null);
                    }
                } else {
                    tenantData.put("key_file_content", null);
                }

                // 处理子租户信息
                List<Tenant> children = tenant.getChildren();
                List<Map<String, Object>> childrenData = new ArrayList<>();

                if (children != null && !children.isEmpty()) {
                    for (Tenant child : children) {
                        Map<String, Object> childData = new HashMap<>();
                        childData.put("id", child.getId());
                        childData.put("tenant_id", child.getTenantId());
                        childData.put("user_name", child.getUserName());
                        putManagedPermissions(childData, child);
                        childData.put("fingerprint", child.getFingerprint());
                        childData.put("tenancy", child.getTenancy());
                        childData.put("region", RegionEnum.getRegionCode(child.getRegion()));
                        childData.put("created_at", child.getCreatedAt());
                        childData.put("api_synced", Boolean.FALSE);
                        childData.put("enable_icmp", child.getEnableIcmp());
                        childData.put("enable_all_protocol", child.getEnableAllProtocol());
                        childData.put("is_home_region", child.getIsHomeRegion());
                        childData.put("paren_id", child.getParenId());
                        childData.put("tenancy_name", child.getTenancyName());
                        childData.put("tenancy_des", child.getTenancyDes());
                        childData.put("account_type", child.getAccountType());
                        childData.put("cloud_type", child.getCloudType());
                        childData.put("region_en", child.getRegionEn());
                        childData.put("id_str", child.getIdStr());
                        childData.put("email_address", child.getEmailAddress());

                        // 读取子租户的密钥文件内容
                        String childKeyFilePath = child.getKeyFile();
                        if (childKeyFilePath != null && !childKeyFilePath.isEmpty()) {
                            try {
                                String childKeyFileContent = new String(Files.readAllBytes(Paths.get(childKeyFilePath)), StandardCharsets.UTF_8);
                                childData.put("key_file_content", childKeyFileContent);
                            } catch (IOException e) {
                                log.warn("无法读取子租户密钥文件: {}, 错误: {}", childKeyFilePath, e.getMessage());
                                childData.put("key_file_content", null);
                            }
                        } else {
                            childData.put("key_file_content", null);
                        }

                        childrenData.add(childData);
                    }
                }

                tenantData.put("children", childrenData);
                result.add(tenantData);
            }

            return ResponseEntity.ok(result);
        } catch (Exception e) {
            log.error("导出数据失败: {}", e.getMessage(), e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body("导出失败：" + e.getMessage());
        }
    }

    @Transactional
    @Override
    public void deleteApi(Long tenantIdReq,Boolean deleteFile) {
        List<Tenant> tenants = regionList(tenantIdReq);
        for (Tenant tenant : tenants) {
            String userName = tenant.getUserName();
            tenantRepository.deleteById(tenant.getId());
            if (deleteFile){
                deleteFile(tenant.getKeyFile());
            }
            //删除关联的实例
            List<BootInstance> bootInstances = bootInstanceRepository.queryBootInstanceByTenantId(tenant.getId());
            //如果有开机的boot,一律停止
            for (BootInstance bootInstance : bootInstances) {
                String uniqueId = userName + "_" + bootInstance.getId();
                //taskRepository.deleteTask(bootInstance.getBootId());
                createInstanceTask.deleteTask(bootInstance.getBootId());
                //CompletableFuture.runAsync(() -> messageFactory.getType(MessageEnum.TELEGRAM).sendMessageTemplate(String.format(MESSAGE_CONFIG_STOP_TEMPLATE,userName,uniqueId)));
            }
            if (bootInstances.size() > 0) {
                List<Long> ids = bootInstances.stream()
                        .map(BootInstance::getId)
                        .collect(Collectors.toList());
                bootInstanceRepository.deleteAllByIdInBatch(ids);

                //删除实例预开数据
                List<String> bootIds = bootInstances.stream()
                        .map(BootInstance::getBootId)
                        .collect(Collectors.toList());
                ociComputerInfoRepository.deleteAllByBootIdStrInBatch(bootIds);
            }

            //delete async instance
            oracleInstanceDetailRepository.deleteByTenantId(tenant.getId());

            //删除邮箱配置
            emailService.deleteEmailConfig(tenant.getId());

            //删除分片上传记录
            ociMultipartUploadRecordRepository.deleteByTenantId(tenant.getId());

            OciCacheInvalidator.evictCredentialsAfterCommit(tenant);

            //删除正在抢机中的任务
            //ociClassLoader.removeKey(tenant.getUserName());
        }
    }

    @Override
    @Transactional
    public synchronized void syncOci(Long tenantId) {
        Optional<Tenant> byId = tenantRepository.findById(tenantId);
        if (!byId.isPresent()) {
            log.warn("同步失败，租户不存在: {}", tenantId);
            return;
        }
        Tenant tenant = byId.get();
        // 统一走多云工厂：OCI / GCP 均写入 instance_detail（merge 本地字段）
        if (!cloudInstanceServiceFactory.supports(tenant.getCloudType())) {
            log.warn("租户[{}] cloudType={} 暂无实例同步实现", tenantId, tenant.getCloudType());
            return;
        }
        cloudInstanceServiceFactory.get(tenant.getCloudType()).syncToLocal(tenant);
        if (tenant.getCloudType() == CloudTypeEnum.ORACLE_CLOUD.getType()) {
            OciCacheInvalidator.evictTenantAfterCommit(tenant);
        }

        // GCP 兼容：同步后刷新 OTHER_BOOT_INSTANCE（旧 UI 仍可读）
        if (tenant.getCloudType() == CloudTypeEnum.GOOGLE_CLOUD.getType()) {
            try {
                refreshOtherBootFromInstanceDetail(tenant);
            } catch (Exception e) {
                log.warn("刷新 OTHER_BOOT_INSTANCE 兼容表失败: {}", tenantId, e);
            }
        }
    }

    /**
     * 将 instance_detail 中的 GCP 实例回写 OTHER 表，兼容旧列表页。
     */
    private void refreshOtherBootFromInstanceDetail(Tenant tenant) {
        List<InstanceDetails> details = oracleInstanceDetailRepository.findByTenantId(tenant.getId());
        Map<String, String> passwordMap = new HashMap<String, String>();
        List<OtherBootInstance> oldList = otherBootInstanceRepository.findByTenantIdAndCloudType(
                tenant.getId(), CloudTypeEnum.GOOGLE_CLOUD.getType());
        if (!CollectionUtils.isEmpty(oldList)) {
            for (OtherBootInstance o : oldList) {
                if (o.getInstanceName() != null && o.getRootPassword() != null) {
                    passwordMap.put(o.getInstanceName(), o.getRootPassword());
                }
            }
        }
        otherBootInstanceRepository.deleteByTenantId(tenant.getId());
        if (CollectionUtils.isEmpty(details)) {
            return;
        }
        List<OtherBootInstance> toSave = new ArrayList<OtherBootInstance>();
        for (InstanceDetails d : details) {
            if (d.getCloudType() != CloudTypeEnum.GOOGLE_CLOUD.getType()) {
                continue;
            }
            OtherBootInstance o = new OtherBootInstance();
            o.setBootId("gcp-" + (d.getInstanceId() == null ? UUID.randomUUID().toString().substring(0, 8) : d.getInstanceId()).replace("/", "-"));
            o.setTenantId(tenant.getId());
            o.setInstanceName(d.getDisplayName());
            o.setZone(d.getAvailabilityDomain());
            o.setOcpu(d.getOcpus() == null ? 1 : d.getOcpus());
            o.setMemory(d.getMemoryInGBs() == null ? 1 : d.getMemoryInGBs());
            o.setDisk(d.getBootVolumeSizeInGBs() == null ? 20 : d.getBootVolumeSizeInGBs().intValue());
            o.setInstanceCount(1);
            o.setPublicIp(StringUtils.defaultIfBlank(d.getPublicIps(), "0.0.0.0"));
            o.setArchitecture(StringUtils.defaultIfBlank(d.getArchitecture(), "X86_64"));
            o.setCloudType(CloudTypeEnum.GOOGLE_CLOUD.getType());
            String pwd = StringUtils.isNotBlank(d.getPassword()) ? d.getPassword()
                    : passwordMap.getOrDefault(d.getDisplayName(), "UNKNOW");
            o.setRootPassword(pwd);
            if ("RUNNING".equalsIgnoreCase(d.getState())) {
                o.setStatus(2);
            } else if ("PROVISIONING".equalsIgnoreCase(d.getState()) || "STAGING".equalsIgnoreCase(d.getState())) {
                o.setStatus(1);
            } else {
                o.setStatus(0);
            }
            o.setRemark(d.getRemark());
            toSave.add(o);
        }
        if (!toSave.isEmpty()) {
            otherBootInstanceRepository.saveAll(toSave);
        }
    }

    @Override
    public void globalSyncOci() {
        List<Tenant> allTenants = tenantRepository.findAll();
        if (!CollectionUtils.isEmpty(allTenants)) {
            int submitted = ociSyncQueueManager.submitAllTenants(allTenants);
            log.info("已将{}个租户的同步任务提交到队列，队列当前深度: {}",
                    submitted, ociSyncQueueManager.getQueueDepth());
        } else {
            log.info("没有找到需要同步的租户");
        }
    }

    @Override
    public List<User> listUsers(String tenantId) {
        Optional<Tenant> byId = tenantRepository.findById(Long.valueOf(tenantId));
        Tenant tenant = byId.get();
        SimpleAuthenticationDetailsProvider provider = getProvider(tenant);
        String compartmentId = provider.getTenantId();
        try(IdentityClient identityClient = IdentityClient.builder().clientConfigurator(ProxyContext.get()).build(provider)) {
            ListUsersRequest request = ListUsersRequest.builder()
                    .compartmentId(compartmentId)
                    .build();
            List<User> items = identityClient.listUsers(request).getItems();
            log.debug("获取到的用户信息是:{}",items);
            return items;
        }
    }

    @Override
    public String createUser(String tenantId, String username,String email,String groupId) {
        return oracleInstanceService.createOciAdminUser(Long.valueOf(tenantId),username,email,groupId);
    }

    @Override
    public List<Map<String, Object>> fetchTenantAndBootInstanceData() {
        return tenantRepository.fetchTenantAndBootInstanceData();
    }

    @Override
    @Transactional(readOnly = true)
    public boolean existsCustomName(String name, Integer cloudType, Long excludeTenantId, String excludeTenancy) {
        if (StringUtils.isBlank(name)) {
            return false;
        }
        Integer effectiveCloudType = cloudType == null ? 1 : cloudType;
        String normalizedName = name.trim();
        return tenantRepository.existsParentByTenancyNameAndCloudType(
                        normalizedName, effectiveCloudType, excludeTenantId)
                || cloudTenancyRepository.existsByCustomName(
                        normalizedName, effectiveCloudType, 1, excludeTenancy);
    }

    @Transactional
    @Override
    public void importData(List<Map<String, Object>> requestData) {
        List<String> createdKeyFiles = new ArrayList<>();
        Set<String> importNames = new HashSet<>();

        try {
            for (Map<String, Object> record : requestData) {
                String id = getStringValue(record, "id");
                if (id == null || id.trim().isEmpty()) {
                    log.warn("跳过无效记录：id 为空");
                    continue;
                }

                // 检查租户是否已存在（通过 tenantId 字段）
                Optional<Tenant> byId = tenantRepository.findById(Long.valueOf(id));
                if (byId.isPresent()) {
                    log.info("租户 {} 已存在，跳过导入", byId.get().getTenantId());
                    continue;
                }

                // API 导入弹窗通过 custom_name 传递用户明确填写的自定义名称。
                // 空值不参与校验；非空名称同时校验当前批次和数据库权威数据。
                String customName = getStringValue(record, "custom_name");
                if (StringUtils.isNotBlank(customName)) {
                    String normalizedName = customName.toLowerCase(Locale.ROOT);
                    if (!importNames.add(normalizedName)
                            || existsCustomName(customName, getIntegerValue(record, "cloud_type", 1),
                            Long.valueOf(id), getStringValue(record, "tenancy"))) {
                        throw new IllegalArgumentException("自定义名称已存在: " + customName);
                    }
                }

                // 创建并保存父租户
                Tenant tenant = createTenantFromRecord(record, createdKeyFiles);
                if (tenant.getCloudType() == CloudTypeEnum.ORACLE_CLOUD.getType()) {
                    validateTenantHealthOnImport(tenant, requestData.size());
                }
                Tenant savedTenant = tenantRepository.save(tenant);

                // 处理子租户
                @SuppressWarnings("unchecked")
                List<Map<String, Object>> childrenData = (List<Map<String, Object>>) record.get("children");
                if (childrenData != null && !childrenData.isEmpty()) {
                    for (Map<String, Object> childRecord : childrenData) {
                        String childId = getStringValue(childRecord, "id");
                        if (childId == null || childId.trim().isEmpty()) {
                            log.warn("跳过无效的子租户记录：id 为空");
                            continue;
                        }

                        // 检查子租户是否已存在
                        Optional<Tenant> existingChild = tenantRepository.findById(Long.valueOf(childId));
                        if (existingChild.isPresent()) {
                            log.info("子租户 {} 已存在，跳过导入", existingChild.get().getTenantId());
                            continue;
                        }

                        // 创建子租户
                        Tenant childTenant = createTenantFromRecord(childRecord, createdKeyFiles);
                        // 设置父租户关系
                        childTenant.setParenId(savedTenant.getId());

                        // 保存子租户
                        tenantRepository.save(childTenant);
                    }
                }
            }
            log.info("数据导入成功！共处理 " + requestData.size() + " 条记录");
        } catch (Exception e) {
            log.error("数据导入失败: {}", e.getMessage(), e);

            // 清理已创建的密钥文件
            for (String keyFilePath : createdKeyFiles) {
                try {
                    FileUtils.deleteFile(keyFilePath);
                } catch (Exception cleanupException) {
                    log.error("清理密钥文件失败: {}", cleanupException.getMessage());
                }
            }

            throw new RuntimeException("导入失败: " + e.getMessage());
        }
    }

    private Tenant createTenantFromRecord(Map<String, Object> record, List<String> createdKeyFiles) {
        Tenant tenant = new Tenant();

        // 设置所有字段（除了主键ID）
        tenant.setId(getLongValue(record, "id"));
        String rawTenantId = getStringValue(record, "tenant_id");
        String rawUserName = getStringValue(record, "user_name");
        String rawTenancyName = getStringValue(record, "tenancy_name");
        if (rawTenantId != null && rawTenantId.startsWith("ocid1.tenancy.")
                && rawUserName != null && rawUserName.startsWith("ocid1.user.")) {
            tenant.setTenantId(rawUserName);
            tenant.setUserName(StringUtils.isNotBlank(rawTenancyName) ? rawTenancyName : rawUserName);
        } else {
            tenant.setTenantId(rawTenantId);
            tenant.setUserName(rawUserName);
        }
        tenant.setFingerprint(getStringValue(record, "fingerprint"));
        tenant.setTenancy(getStringValue(record, "tenancy"));
        tenant.setRegion(getStringValue(record, "region"));
        tenant.setApiSynced(getBooleanValue(record, "api_synced"));
        tenant.setEnableIcmp(getBooleanValue(record, "enable_icmp", false));
        tenant.setEnableAllProtocol(getBooleanValue(record, "enable_all_protocol", false));
        tenant.setIsHomeRegion(getBooleanValue(record, "is_home_region", true));
        tenant.setParenId(getLongValue(record, "paren_id"));
        tenant.setTenancyName(getStringValue(record, "tenancy_name"));
        tenant.setTenancyDes(getStringValue(record, "tenancy_des"));
        tenant.setAccountType(getStringValue(record, "account_type"));
        tenant.setCloudType(getIntegerValue(record, "cloud_type", 1));
        tenant.setRegionEn(getStringValue(record, "region_en"));
        tenant.setIdStr(getStringValue(record, "id_str"));
        tenant.setEmailAddress(getStringValue(record, "email_address"));
        tenant.setPermissionMode(getStringValue(record, "permission_mode"));
        tenant.setPermissionsJson(getStringValue(record, "permissions_json"));
        tenant.setManagedUserName(getStringValue(record, "managed_user_name"));
        tenant.setManagedGroupId(getStringValue(record, "managed_group_id"));
        tenant.setManagedPolicyId(getStringValue(record, "managed_policy_id"));
        tenant.setAccountScopeJson(getStringValue(record, "account_scope_json"));
        tenant.setManagedDomainId(getStringValue(record, "managed_domain_id"));
        tenant.setManagedDomainUrl(getStringValue(record, "managed_domain_url"));
        tenant.setManagedDomainGrantsJson(getStringValue(record, "managed_domain_grants_json"));

        // 处理创建时间
        String createdAtStr = getStringValue(record, "created_at");
        if (createdAtStr != null && !createdAtStr.trim().isEmpty()) {
            try {
                LocalDateTime createdAt = LocalDateTime.parse(createdAtStr, DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss"));
                tenant.setCreatedAt(createdAt);
            } catch (Exception e) {
                log.warn("解析创建时间失败: {}, 使用当前时间", createdAtStr);
                // 构造函数已经设置了当前时间，无需额外处理
            }
        }

        // 处理密钥文件
        String keyFileContent = getStringValue(record, "key_file_content");
        if (keyFileContent != null && !keyFileContent.trim().isEmpty()) {
            try {
                FileUtils.checkFile(baseFile);
                String keyFilePath = baseFile + UUID.randomUUID() + "_key.pem";
                Files.write(Paths.get(keyFilePath), keyFileContent.getBytes(StandardCharsets.UTF_8));
                tenant.setKeyFile(keyFilePath);
                createdKeyFiles.add(keyFilePath); // 记录创建的文件，用于异常时清理
            } catch (IOException e) {
                log.error("写入密钥文件失败: {}", e.getMessage(), e);
                throw new RuntimeException("写入密钥文件失败: " + e.getMessage());
            }
        }

        return tenant;
    }

    /**
     * 导入时进行账号健康探测与有效性校验。
     * 若为 401 封号/认证失败：单账号导入直接阻断抛出异常，批量恢复导入将租户明确标记为失效(false)。
     */
    private void validateTenantHealthOnImport(Tenant tenant, int batchSize) {
        if (tenant.getCloudType() != CloudTypeEnum.ORACLE_CLOUD.getType()) {
            return;
        }
        try {
            SimpleAuthenticationDetailsProvider provider = OciUtils.getProvider(tenant);
            try (IdentityClient identityClient = IdentityClient.builder()
                    .httpProvider(JerseyHttpProvider.getInstance())
                    .clientConfigurator(ProxyContext.get())
                    .build(provider)) {
                ListCompartmentsRequest request = ListCompartmentsRequest.builder()
                        .compartmentId(provider.getTenantId())
                        .build();
                identityClient.listCompartments(request);

                // 探测成功，顺便拉取真实的 tenancyName 确保租户名称准确
                try {
                    GetTenancyRequest getTenancyRequest = GetTenancyRequest.builder()
                            .tenancyId(provider.getTenantId())
                            .build();
                    GetTenancyResponse tenancyResponse = identityClient.getTenancy(getTenancyRequest);
                    if (tenancyResponse != null && tenancyResponse.getTenancy() != null) {
                        String realName = tenancyResponse.getTenancy().getName();
                        if (StringUtils.isNotBlank(realName)) {
                            tenant.setTenancyName(realName);
                        }
                    }
                } catch (Exception ignored) {
                }
            }
        } catch (Exception e) {
            log.warn("导入租户[{}]健康状态探测异常: {}", tenant.getUserName(), e.getMessage());
            boolean authFailure = (e instanceof BmcException && ((BmcException) e).getStatusCode() == 401)
                    || (e.getMessage() != null && (e.getMessage().contains("NotAuthenticated") || e.getMessage().contains("401")));
            if (authFailure) {
                if (batchSize <= 1) {
                    throw new IllegalArgumentException("该账号已失效或已被封禁(401 NotAuthenticated)，导入失败");
                } else {
                    tenant.setActive(false);
                }
            }
        }
    }

    /**
     * 安全获取字符串值的辅助方法
     */
    private String getStringValue(Map<String, Object> record, String key) {
        Object value = record.get(key);
        return value != null ? value.toString().trim() : null;
    }

    private void putManagedPermissions(Map<String, Object> record, Tenant tenant) {
        record.put("permission_mode", tenant.getPermissionMode());
        record.put("permissions_json", tenant.getPermissionsJson());
        record.put("managed_user_name", tenant.getManagedUserName());
        record.put("managed_group_id", tenant.getManagedGroupId());
        record.put("managed_policy_id", tenant.getManagedPolicyId());
        record.put("account_scope_json", tenant.getAccountScopeJson());
        record.put("managed_domain_id", tenant.getManagedDomainId());
        record.put("managed_domain_url", tenant.getManagedDomainUrl());
        record.put("managed_domain_grants_json", tenant.getManagedDomainGrantsJson());
    }

    /**
     * 安全获取布尔值的辅助方法
     */
    private Boolean getBooleanValue(Map<String, Object> record, String key) {
        Object value = record.get(key);
        if (value == null) return null;
        if (value instanceof Boolean) return (Boolean) value;
        String strValue = value.toString().toLowerCase().trim();
        return "true".equals(strValue) || "1".equals(strValue);
    }

    /**
     * 安全获取布尔值的辅助方法（带默认值）
     */
    private Boolean getBooleanValue(Map<String, Object> record, String key, Boolean defaultValue) {
        Boolean value = getBooleanValue(record, key);
        return value != null ? value : defaultValue;
    }

    /**
     * 安全获取长整型值的辅助方法
     */
    private Long getLongValue(Map<String, Object> record, String key) {
        Object value = record.get(key);
        if (value == null) return null;
        try {
            return Long.valueOf(value.toString());
        } catch (NumberFormatException e) {
            log.warn("无法解析长整型值: {} = {}", key, value);
            return null;
        }
    }

    /**
     * 安全获取整型值的辅助方法（带默认值）
     */
    private Integer getIntegerValue(Map<String, Object> record, String key, Integer defaultValue) {
        Object value = record.get(key);
        if (value == null) return defaultValue;
        try {
            return Integer.valueOf(value.toString());
        } catch (NumberFormatException e) {
            log.warn("无法解析整型值: {} = {}, 使用默认值: {}", key, value, defaultValue);
            return defaultValue;
        }
    }

    @Override
    public AccountCheckRes checkBatchAccounts() {
        //Page<Tenant> allTenants = getAllTenants(1,0, 1000);
        Page<Tenant> allTenants = findParentTenant(1, 0, 1000);
        // 添加null检查
        if (allTenants == null) {
            // 处理null情况，例如返回一个默认结果或日志记录
            log.warn("没有获取到租户信息");
            return new AccountCheckRes(0, 0, 0, new ArrayList<>());
        }
        List<Tenant> all = allTenants.getContent();
        int totalAccounts = all.size();
        int activeAccounts = 0;
        int inactiveAccounts = 0;
        List<Long> noActiveIds = new ArrayList<>();
        List<String> inactiveAccountNames = new ArrayList<>();
        List<String> failedCheckNames = new ArrayList<>();
        if (!CollectionUtils.isEmpty(all)){
            for (Tenant tenant : all) {
                ResponseEntity<?> responseEntity = oracleInstanceService.checkAccountStatus(tenant.getId());
                boolean isActive = isStatusSuccess(responseEntity);
                if (isActive) {
                    activeAccounts++;
                } else if ("auth".equals(probeErrorKind(responseEntity))) {
                    // 认证类失败(401/NotAuthenticated)才是真死账号，才置为失效
                    noActiveIds.add(tenant.getId());
                    inactiveAccounts++;
                    String tenancyName = tenant.getTenancyName();
                    if (StringUtils.isBlank(tenancyName)){
                        tenancyName = tenant.getUserName();
                    }
                    inactiveAccountNames.add(tenancyName);
                } else {
                    // 瞬时故障(网络/代理/服务端错误)不判死，避免网络抖动把健康账号批量标红
                    String tenancyName = tenant.getTenancyName();
                    if (StringUtils.isBlank(tenancyName)){
                        tenancyName = tenant.getUserName();
                    }
                    failedCheckNames.add(tenancyName);
                }
            }
        }

        //发送消息
        try {
            //处理失效账号
            if (noActiveIds.size() > 0){
                tenantRepository.batchUpdateStatusToInactive(noActiveIds);
            }
            if (inactiveAccountNames.size() > 0){
                messageFactory.getType(MessageEnum.TELEGRAM).sendMessageTemplate(String.format(MESSAGE_CONFIG_DEAD_ACCOUNT_TEMPLATE,totalAccounts,inactiveAccounts,StringUtils.join(inactiveAccountNames, ",")));
            }else {
                messageFactory.getType(MessageEnum.TELEGRAM).sendMessageTemplate(String.format(MESSAGE_CONFIG_SUCCESS_ACCOUNT_TEMPLATE,totalAccounts));
            }
            // 网络类失败单独提示，不与死亡账号混淆
            if (failedCheckNames.size() > 0){
                messageFactory.getType(MessageEnum.TELEGRAM).sendMessageTemplate(String.format("⚠️ 有 %d 个账号因网络原因检测失败(未判死，保持原状态)：%s",failedCheckNames.size(),StringUtils.join(failedCheckNames, ",")));
            }
        } catch (Exception e) {
            log.warn("发送消息失败: {}", e.getMessage(), e);
        }
        return new AccountCheckRes(totalAccounts, activeAccounts, inactiveAccounts, inactiveAccountNames);

    }

    @Override
    public List<BootVolumeRes> getAllBootVolumes(String tenantId) {
        Optional<Tenant> byId = tenantRepository.findById(Long.valueOf(tenantId));
        Tenant tenant = byId.get();
        SimpleAuthenticationDetailsProvider provider = getProvider(tenant);
        try (BlockstorageClient blockstorageClient = BlockstorageClient.builder().build(provider)) {
            // 获取所有compartmentId
            List<String> allCompartmentIds = OciUtils.getAllCompartmentIds(tenant);

            // 创建结果集合
            List<BootVolumeRes> allBootVolumes = new ArrayList<>();

            // 遍历每个compartmentId查询引导卷
            for (String compartmentId : allCompartmentIds) {
                try {
                    ListBootVolumesRequest request = ListBootVolumesRequest.builder()
                            .compartmentId(compartmentId)
                            .build();

                    ListBootVolumesResponse response = blockstorageClient.listBootVolumes(request);

                    // 处理当前compartment的引导卷并添加到结果集合
                    List<BootVolumeRes> compartmentBootVolumes = response.getItems().stream()
                            .filter(bootVolume -> BootVolume.LifecycleState.Available.equals(bootVolume.getLifecycleState()))
                            .map(bootVolume -> {
                                BootVolumeRes bootVolumeRes = BootVolumeRes.fromBootVolume(bootVolume);
                                // 根据引导卷ID查询本地实例信息
                                // 获取List的第一个元素
                                oracleInstanceDetailRepository.findByBootVolumeId(bootVolume.getId())
                                        .stream()
                                        .findFirst()
                                        .ifPresent(instanceDetails -> {
                                            bootVolumeRes.setInstanceId(instanceDetails.getInstanceId());
                                            bootVolumeRes.setInstanceDetailsId(instanceDetails.getId());
                                            bootVolumeRes.setInstanceName(instanceDetails.getDisplayName());
                                            bootVolumeRes.setCompartmentId(compartmentId);
                                        });
                                return bootVolumeRes;
                            })
                            .collect(Collectors.toList());

                    allBootVolumes.addAll(compartmentBootVolumes);
                    log.debug("从compartment[{}]获取到{}个引导卷", compartmentId, compartmentBootVolumes.size());

                } catch (Exception e) {
                    // 记录错误但继续处理其他compartment
                    log.warn("获取compartment[{}]引导卷时出现异常: {}", compartmentId, e.getMessage());
                }
            }

            log.debug("共获取到{}个有效引导卷", allBootVolumes.size());
            return allBootVolumes;

        } catch (Exception e) {
            log.error("获取引导卷过程中出现异常: {}", e.getMessage(), e);
            throw new RuntimeException("获取引导卷失败: " + e.getMessage(), e);
        }
    }

    /**
    * @Description: 修改引导卷性能
    * @Param: [java.lang.String]
    * @return: void
    * @Author nodewebzsz
    * @Date: 12/23/24 8:19 PM
    */
    @Override
    @Transactional
    public UpdateBootVolumeResponse updateBootVolumeVpus(String bootVolumeId, BootVolumeUpdateRequest request) {
        Optional<Tenant> byId = tenantRepository.findById(Long.valueOf(request.getTenantId()));
        if (!byId.isPresent()) {
            throw new RuntimeException("Tenant not found");
        }
        Tenant tenant = byId.get();
        SimpleAuthenticationDetailsProvider provider = getProvider(tenant);
        UpdateBootVolumeResponse response = null;

        try (BlockstorageClient blockstorageClient = BlockstorageClient.builder().build(provider)) {
            UpdateBootVolumeDetails.Builder updateDetailsBuilder = UpdateBootVolumeDetails.builder();

            // 只有当displayName不为空字符串时，才更新名称
            if (request.getDisplayName() != null && !request.getDisplayName().isEmpty()) {
                updateDetailsBuilder.displayName(request.getDisplayName());
            }

            // 只有当vpusPerGB不为-1时，才更新VPUs
            if (request.getVpusPerGB() != -1) {
                updateDetailsBuilder.vpusPerGB(request.getVpusPerGB());
            }

            UpdateBootVolumeDetails updateDetails = updateDetailsBuilder.build();

            UpdateBootVolumeRequest updateRequest = UpdateBootVolumeRequest.builder()
                    .bootVolumeId(bootVolumeId)
                    .updateBootVolumeDetails(updateDetails)
                    .build();

            response = blockstorageClient.updateBootVolume(updateRequest);
            watchBootVolume(tenant, bootVolumeId, false, volume ->
                    volume.getLifecycleState() == BootVolume.LifecycleState.Available
                            && (updateDetails.getDisplayName() == null
                                || updateDetails.getDisplayName().equals(volume.getDisplayName()))
                            && (updateDetails.getVpusPerGB() == null
                                || updateDetails.getVpusPerGB().equals(volume.getVpusPerGB())));
            // 同步vpusPerGB到本地数据库
            if (request.getInstanceDetailId() != null && request.getVpusPerGB() != null && request.getVpusPerGB() != -1) {
                Optional<InstanceDetails> instanceDetailsOpt = oracleInstanceDetailRepository.findById(request.getInstanceDetailId());
                if (instanceDetailsOpt.isPresent()) {
                    InstanceDetails instanceDetails = instanceDetailsOpt.get();
                    instanceDetails.setVpusPerGB(String.valueOf(request.getVpusPerGB()));
                    oracleInstanceDetailRepository.save(instanceDetails);
                }
            }
            return response;
        } catch (Exception e) {
            log.error("修改引导卷出现异常,原因为:{}", e.getMessage(), e);
            throw new RuntimeException("Failed to update boot volume", e);
        }
    }

    @Override
    public List<TenantDTO> getAllTenantsForDropdown() {
        List<Tenant> tenants = tenantRepository.findAll();

        return tenants.stream()
                .map(tenant -> {
                    TenantDTO dto = new TenantDTO();
                    dto.setTenantId(String.valueOf(tenant.getId()));
                    dto.setUserName(tenant.getRegion());
                    return dto;
                })
                .collect(Collectors.toList());
    }

    @Override
    public List<OciGroupResp> findGroups(String tenantId) {
        return oracleInstanceService.findGroup(Long.valueOf(tenantId));
    }

    @Override
    public List<Tenant> regionList(long tenantId) {
        List<Tenant> resultList = new ArrayList<>();
        // 查询指定的租户记录
        Optional<Tenant> tenantOptional = tenantRepository.findById(tenantId);

        if (tenantOptional.isPresent()) {
            Tenant parentTenant = tenantOptional.get();
            // 设置区域名称
            parentTenant.setRegion(RegionEnum.getNameByCode(parentTenant.getRegion()));
            if (getOpenInsTask(parentTenant.getId())){
                parentTenant.setOpenInsFlag("1");
            }
            String defName = "";
            Optional<CloudTenancy> parentCloudTenancy = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(parentTenant.getTenancy(), parentTenant.getCloudType(),1);
            if (parentCloudTenancy.isPresent()){
                defName = parentCloudTenancy.get().getDefName();
            }else{
                // 未设置自定义名称时，回填为租户名（与导入时默认一致），而非 OCID
                defName = parentTenant.getTenancyName() != null && !parentTenant.getTenancyName().isEmpty()
                        ? parentTenant.getTenancyName() : parentTenant.getUserName();
            }
            parentTenant.setDefName(defName);
            boolean childConSu = RegionEnum.getSupportAiRegion().contains(RegionEnum.getCodeByName(parentTenant.getRegion()));
            if (childConSu){
                parentTenant.setSupportAI(1);
            }
            boolean pb = bootInstanceRepository.existsRunningTaskByTenantId(parentTenant.getId());
            parentTenant.setOpenBootFlag(pb);

            // 获取所有子租户
            List<Tenant> children = tenantRepository.findByParenId(parentTenant.getId());

            if (!children.isEmpty()) {
                // 处理每个子记录
                String finalDefName = defName;
                children.forEach(child -> {
                    // 设置区域名称
                    child.setRegion(RegionEnum.getNameByCode(child.getRegion()));
                    if (getOpenInsTask(child.getId())){
                        child.setOpenInsFlag("1");
                    }
                    boolean b = bootInstanceRepository.existsRunningTaskByTenantId(child.getId());
                    child.setOpenBootFlag(b);
                    // 子记录没有下层记录
                    child.setHasChildren(false);
                    child.setDefName(finalDefName);
                    boolean childCon = RegionEnum.getSupportAiRegion().contains(RegionEnum.getCodeByName(child.getRegion()));
                    if (childCon){
                        child.setSupportAI(1);
                    }

                });

                parentTenant.setChildren(children);
                parentTenant.setHasChildren(true);
            } else {
                parentTenant.setHasChildren(false);
            }

            // 将父租户添加到结果列表
            resultList.add(parentTenant);

            // 将所有子租户也添加到结果列表
            resultList.addAll(children);
        }
        return resultList;
    }

    private boolean getOpenInsTask(Long tenantId) {
        final int i = bootInstanceRepository.countRunningTasksByTenantId(tenantId);
        if (i > 0){
            return true;
        }else {
            return false;
        }
    }

    @Override
    public Page<Tenant> searchTenants(String keyword,Integer cloudType, int page, int size) {
        Pageable pageable = PageRequest.of(page, size,Sort.by(
                        Sort.Order.desc("createdAt"),
                        Sort.Order.asc("region")
                )
        );

        // 使用自定义查询方法进行搜索
        Page<Tenant> searchResults = tenantRepository.searchByKeyword(keyword,cloudType, 0L, pageable);

        if (searchResults != null && !searchResults.getContent().isEmpty()) {
            List<Tenant> modifiedContent = new ArrayList<>();

            // 处理搜索结果
            for (Tenant parent : searchResults.getContent()) {
                Optional<CloudTenancy> byTenancyNameAndCloudType = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(parent.getTenancy(), cloudType,1);
                if (byTenancyNameAndCloudType.isPresent()){
                    CloudTenancy cloudTenancy = byTenancyNameAndCloudType.get();
                    String cost = cloudTenancy.getAccountCost() == null ? "0" : cloudTenancy.getAccountCost();
                    parent.setDefName(cloudTenancy.getDefName());
                    parent.setAccountCost(cost);
                }else {
                    parent.setDefName(parent.getTenancyName() != null && !parent.getTenancyName().isEmpty() ? parent.getTenancyName() : parent.getUserName());
                    parent.setAccountCost("0");
                }
                // 设置区域名称
                String regionName = RegionEnum.getNameByCode(parent.getRegion());
                parent.setRegion(regionName);
                parent.setIdStr(String.valueOf(parent.getId()));
                Optional<RegisterDetail> byTenantId = registerDetailRepository.findForTenant(parent.getId(), parent.getTenantId());
                if (byTenantId.isPresent()){
                    RegisterDetail registerDetail = byTenantId.get();
                    parent.setRegisterDetail(registerDetail);
                    Subscription.AccountType accountType = registerDetail.getAccountType();
                    Subscription.PlanType planType = registerDetail.getPlanType();
                    String accountTypeName = AccountTypeSubEnum.getByCode(accountType.getValue()) + PlanTypeSubEnum.getByCode(planType.getValue());
                    if (StringUtils.isNotBlank(accountTypeName)){
                        parent.setAccountTypeName(accountTypeName);
                    }else {
                        parent.setAccountTypeName("未知");
                    }
                    String activeDays = calculateDaysFromNow(registerDetail.getRegisterTime());
                    parent.setActiveDays(activeDays);
                }else {
                    parent.setAccountTypeName("未知");
                }
                boolean contains = RegionEnum.getSupportAiRegion().contains(RegionEnum.getCodeByName(parent.getRegion()));
                if (contains){
                    parent.setSupportAI(1);
                }

                AtomicReference<Boolean> openInsFlag = new AtomicReference<>(false);
                // 获取并处理子记录
                List<Tenant> children = tenantRepository.findByParenId(parent.getId());
                children.removeIf(child -> child.getId().equals(parent.getId()));
                if (!children.isEmpty()) {
                    children.forEach(child -> {
                        child.setRegion(RegionEnum.getNameByCode(child.getRegion()));
                        boolean childCon = RegionEnum.getSupportAiRegion().contains(RegionEnum.getCodeByName(child.getRegion()));
                        if (childCon){
                            child.setSupportAI(1);
                        }
                        if (openInsFlag.get().equals(Boolean.FALSE)){
                            Boolean openInsFlagChild = bootInstanceRepository.existsRunningTaskByTenantId(child.getId());
                            if (openInsFlagChild){
                                openInsFlag.set(true);
                            }
                        }
                        child.setChildren(null);
                    });
                    parent.setChildren(children);
                    parent.setHasChildren(true);
                } else {
                    parent.setHasChildren(false);
                }
                parent.setOpenBootFlag(openInsFlag.get());
                modifiedContent.add(parent);
            }

            fillProxyBoundFlags(modifiedContent);
            return new PageImpl<>(modifiedContent, searchResults.getPageable(), searchResults.getTotalElements());
        }

        return searchResults;
    }

    @Override
    public Page<Tenant> getTenantsByEmailEnable(Integer cloudType, int emailEnable, String keyword, int page, int size) {
        Pageable pageable = PageRequest.of(page, size, Sort.by(Sort.Order.desc("createdAt")));
        Page<Tenant> results;
        if (keyword != null && !keyword.trim().isEmpty()) {
            results = tenantRepository.findByCloudTypeAndEmailEnableAndKeyword(cloudType, emailEnable, keyword, pageable);
        } else {
            results = tenantRepository.findByCloudTypeAndEmailEnable(cloudType, emailEnable, pageable);
        }
        for (Tenant t : results.getContent()) {
            t.setIdStr(String.valueOf(t.getId()));
            Optional<CloudTenancy> ct = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(t.getTenancy(), cloudType, 1);
            if (ct.isPresent()) {
                t.setDefName(ct.get().getDefName());
            } else if (t.getDefName() == null || t.getDefName().isEmpty()) {
                t.setDefName(t.getTenancyName() != null && !t.getTenancyName().isEmpty() ? t.getTenancyName() : t.getUserName());
            }
            String regionName = RegionEnum.getNameByCode(t.getRegion());
            if (regionName != null) t.setRegion(regionName);
        }
        return results;
    }

    /*@Override
    public List<Tenant> getParentTenants() {
         Page<Tenant> byParenIdIsNullOrParenId = tenantRepository.findByParenIdIsNullOrParenIdAndCloudType(0L,1, PageRequest.of(0, 1000));
         if (null !=byParenIdIsNullOrParenId ){
             List<Tenant> content = byParenIdIsNullOrParenId.getContent();
             for (Tenant tenant : content) {
                 Optional<RegisterDetail> byTenantId = registerDetailRepository.findByTenantId(tenant.getTenantId());
                 if (byTenantId.isPresent()){
                     RegisterDetail registerDetail = byTenantId.get();
                     tenant.setRegisterDetail(registerDetail);
                     Subscription.AccountType accountType = registerDetail.getAccountType();
                     Subscription.PlanType planType = registerDetail.getPlanType();
                     String accountTypeName = AccountTypeSubEnum.getByCode(accountType.getValue()) + PlanTypeSubEnum.getByCode(planType.getValue());
                     if (StringUtils.isNotBlank(accountTypeName)){
                         tenant.setAccountTypeName(accountTypeName);
                     }else {
                         tenant.setAccountTypeName("未知");
                     }
                     String activeDays = calculateDaysFromNow(registerDetail.getRegisterTime());
                     tenant.setActiveDays(activeDays);
                 }else {
                     tenant.setAccountTypeName("未知");
                 }
             }
             return content;
         }else {
             return new ArrayList<>();
         }
    }*/

    @Override
    public List<Tenant> getParentTenants() {
        Page<Tenant> byParenIdIsNullOrParenId = tenantRepository.findByParenIdIsNullOrParenIdAndCloudType(0L, 1, PageRequest.of(0, 1000));

        if (byParenIdIsNullOrParenId == null || byParenIdIsNullOrParenId.isEmpty()) {
            return new ArrayList<>();
        }

        List<Tenant> content = byParenIdIsNullOrParenId.getContent();
        List<String> tenantIds = content.stream()
                .map(Tenant::getTenantId)
                .filter(StringUtils::isNotBlank)
                .collect(Collectors.toList());

        if (tenantIds.isEmpty()) {
            return content;
        }

        List<RegisterDetail> registerDetails = registerDetailRepository.findByTenantIdIn(tenantIds);

        Map<String, RegisterDetail> registerDetailMap = registerDetails.stream()
                .collect(Collectors.toMap(RegisterDetail::getTenantId, detail -> detail, (existing, replacement) -> existing));

        List<Long> localIds = content.stream().map(Tenant::getId).collect(Collectors.toList());
        Map<Long, RegisterDetail> localRegisterDetails = registerDetailRepository.findByTenantPrvIdIn(localIds).stream()
                .collect(Collectors.toMap(RegisterDetail::getTenantPrvId, detail -> detail,
                        (a, b) -> a.getId() >= b.getId() ? a : b));

        for (Tenant tenant : content) {
            // 自定义/显示名：优先云租户配置里的自定义名，否则回落到租户名（对齐 Web getTenantAlias）
            Optional<CloudTenancy> cloudTenancyOptional = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(tenant.getTenancy(), tenant.getCloudType(), 1);
            if (cloudTenancyOptional.isPresent()) {
                tenant.setDefName(cloudTenancyOptional.get().getDefName());
            } else {
                tenant.setDefName(StringUtils.isNotBlank(tenant.getTenancyName()) ? tenant.getTenancyName() : tenant.getUserName());
            }

            RegisterDetail registerDetail = localRegisterDetails.getOrDefault(tenant.getId(),
                    registerDetailMap.get(tenant.getTenantId()));

            if (registerDetail != null) {
                tenant.setRegisterDetail(registerDetail);

                Subscription.AccountType accountType = registerDetail.getAccountType();
                Subscription.PlanType planType = registerDetail.getPlanType();

                String accountTypeName = "";
                if (accountType != null && planType != null) {
                    accountTypeName = AccountTypeSubEnum.getByCode(accountType.getValue()) + PlanTypeSubEnum.getByCode(planType.getValue());
                }

                if (StringUtils.isNotBlank(accountTypeName)) {
                    tenant.setAccountTypeName(accountTypeName);
                } else {
                    tenant.setAccountTypeName("未知");
                }

                String activeDays = calculateDaysFromNow(registerDetail.getRegisterTime());
                tenant.setActiveDays(activeDays);
            } else {
                tenant.setAccountTypeName("未知");
            }
        }

        return content;
    }

    /**
    * 重置账号的验证因子
    */
    @Override
    public ApiResponse resetAccountFactor(Long tenantId) {
        Optional<Tenant> byId = tenantRepository.findById(tenantId);
        if (byId.isPresent()){
            Tenant tenant = byId.get();
            SimpleAuthenticationDetailsProvider provider = getProvider(tenant);
            String userId = provider.getUserId();
            try(Identity identityClient = IdentityClient.builder()
                    .build(provider)) {
                // 3. 构建获取 MFA 设备列表的请求
                ListMfaTotpDevicesRequest listRequest = ListMfaTotpDevicesRequest.builder()
                        .userId(userId)
                        .build();

                // 获取 MFA 设备列表
                ListMfaTotpDevicesResponse response = identityClient.listMfaTotpDevices(listRequest);

                response.getItems().forEach(device -> {
                    String deviceId = device.getId();
                    if (log.isDebugEnabled()){
                        log.debug("设备ID: " + deviceId);
                        log.debug("设备状态: " + device.getLifecycleState());
                        log.debug("是否已激活: " + device.getIsActivated());
                        log.debug("最后更新时间: " + device.getTimeCreated());
                        log.debug("-----------------------------");
                    }

                    DeleteMfaTotpDeviceRequest deleteRequest = DeleteMfaTotpDeviceRequest.builder()
                            .userId(userId)
                            .mfaTotpDeviceId(device.getId())
                            .build();
                    identityClient.deleteMfaTotpDevice(deleteRequest);
                    log.info("当前租户:[{}]下的用户:[{}]重置验证因子成功",tenant.getTenancyName(),provider.getUserId());

                });
            } catch (Exception e) {
                log.error("获取验证因素列表时发生错误,原因是:[{}]",e.getMessage());
                return ApiResponse.error("重置验证因素失败,请稍后再试");
            }
        }
        return ApiResponse.success();
    }

    @Override
    public Map<String, Object> deleteBootVolume(Long tenantId, String volumeId) {
        Tenant tenant = tenantRepository.findById(tenantId).orElseThrow(() -> new IllegalArgumentException("租户不存在"));
        return OciUtils.deleteBootVolume(tenant, volumeId, () -> watchBootVolume(tenant, volumeId, true,
                volume -> volume.getLifecycleState() == BootVolume.LifecycleState.Terminated));
    }

    private void watchBootVolume(Tenant tenant, String volumeId, boolean deleting,
                                 java.util.function.Predicate<BootVolume> terminal) {
        ociMutationMonitor.watch(tenant, OciCacheKey.normalizeRegion(tenant.getRegionEn(), tenant.getRegion()),
                () -> {
                    try (BlockstorageClient client = BlockstorageClient.builder().clientConfigurator(ProxyContext.get())
                            .build(getProvider(tenant))) {
                        BootVolume volume = client.getBootVolume(GetBootVolumeRequest.builder()
                                .bootVolumeId(volumeId).build()).getBootVolume();
                        return volume != null && terminal.test(volume);
                    } catch (BmcException error) {
                        if (error.getStatusCode() == 404) {
                            return deleting;
                        }
                        throw error;
                    }
                }, OciCacheDomain.BLOCK_STORAGE, OciCacheDomain.QUOTA_SUMMARY, OciCacheDomain.QUOTA_PAGE);
    }

    /**
    * @Description: 展示不重复的所有区域
    * @Param: []
    * @return: java.util.List<com.nodewebzsz.ocicommon.param.OpenRegionNotify>
    * @Author nodewebzsz
    * @Date: 5/24/25 10:47 AM
    */
    @Override
    public List<OpenRegionNotify> listDisTenants() {
        List<OpenRegionNotify> results = new ArrayList<>();
        Set<String> uniqueRegions = new HashSet<>();
        List<Tenant> all = tenantRepository.findAll();
        if (all.size() > 0){
            for (Tenant tenant : all) {
                String regionCode = RegionEnum.getRegionCode(tenant.getRegion());
                if (!uniqueRegions.contains(regionCode)){
                    uniqueRegions.add(regionCode);
                    OpenRegionNotify openRegionNotify = new OpenRegionNotify();
                    openRegionNotify.setRegion(regionCode);
                    results.add(openRegionNotify);
                }
            }
        }
        return results;
    }

    @Override
    @Transactional
    public void updateAccountDetail(Long tenantId) {
        Optional<Tenant> byId = tenantRepository.findById(tenantId);
        if (byId.isPresent()){
            Tenant tenant = byId.get();
            Subscription subscription = OciGateWayUtils.getAccountTypeInfo(tenant);
            if (null != subscription){
                registerDetailService.saveRegisterDetail(tenant.getId(), tenant.getTenantId(), subscription);
            }
        }
    }

    @Override
    public Tenant getById(Long tenantId) {
        Optional<Tenant> byId = tenantRepository.findById(tenantId);
        if (byId.isPresent()){
            Tenant tenant = byId.get();
            //查询租户名称
            Optional<CloudTenancy> byTenancyNameAndCloudType = cloudTenancyRepository.findByTenancyNameAndCloudTypeAndType(tenant.getTenancy(), tenant.getCloudType(),1);
            if (byTenancyNameAndCloudType.isPresent()){
                tenant.setDefName(byTenancyNameAndCloudType.get().getDefName());
            }else {
                tenant.setDefName(tenant.getTenancyName() != null && !tenant.getTenancyName().isEmpty() ? tenant.getTenancyName() : tenant.getUserName());
            }
            return tenant;
        }else{
            return null;
        }
    }

    @Override
    public List<User> getPageUsers(String tenantId) {
        return listUsers(tenantId);
    }

    /**
     * 判断检测状态是否为成功
     */
    private boolean isStatusSuccess(ResponseEntity<?> responseEntity) {
        if (responseEntity.getBody() instanceof Map) {
            Map<String, Object> result = (Map<String, Object>) responseEntity.getBody();
            return "success".equals(result.get("status"));
        }
        return false;
    }

    /**
     * 读取健康探测结果的错误分类: auth=认证失效(账号被封/密钥失效), transient=网络/代理/服务端等瞬时故障, null=探测成功。
     * 批量检测/定时任务据此决定是否将租户置为失效——只有 auth 才判死，瞬时故障保持原状态。
     */
    private String probeErrorKind(ResponseEntity<?> responseEntity) {
        if (responseEntity == null || !(responseEntity.getBody() instanceof Map)) {
            return "transient";
        }
        Object kind = ((Map<String, Object>) responseEntity.getBody()).get("errorKind");
        return kind == null ? null : String.valueOf(kind);
    }

    @Override
    public ApiResponse assetAnalysis(Integer cloudType) {
        if (cloudType == null) {
            cloudType = 1;
        }
        Page<Tenant> allTenants = getAllTenants(cloudType, 0, 1000);
        List<Tenant> content = allTenants.getContent();
        long totalCount = content.size();
        long upgradeCount = content.stream()
                .filter(t -> "upgrade".equals(resolveAccountPlan(t)))
                .count();
        long freeCount = content.stream()
                .filter(t -> "free".equals(resolveAccountPlan(t)))
                .count();
        double totalCost = content.stream()
                .map(Tenant::getAccountCost)
                .filter(StringUtils::isNotBlank)
                .mapToDouble(Double::parseDouble)
                .sum();

        Map<String, Object> levelInfo = calculateUserLevel((int) totalCount);
        Map<String, Object> result = new HashMap<>();
        result.put("totalCount", totalCount);
        result.put("upgradeCount", upgradeCount);
        result.put("freeCount", freeCount);
        result.put("totalCost", String.format("%.2f", totalCost));
        result.put("level", levelInfo.get("level"));
        result.put("levelTitle", levelInfo.get("title"));
        return ApiResponse.success(result);
    }

    @Transactional(rollbackFor = Exception.class)
    public ApiResponse transferTenant(TenantTransferRequest request) {
        Optional<Tenant> tenantOptional = tenantRepository.findById(request.getTenantId());
        if (!tenantOptional.isPresent()) {
            return ApiResponse.error("未找到对应租户信息");
        }
        Tenant tenant = tenantOptional.get();
        List<BootInstance> bootInstances = bootInstanceRepository.queryBootInstanceByTenantId(tenant.getId());
        for (BootInstance bootInstance : bootInstances) {
            createInstanceTask.deleteTask(bootInstance.getBootId());
        }
        tenant.setTransferStatus(1);
        tenant.setTransferAmount(request.getTransferAmount());
        tenantRepository.save(tenant);
        return ApiResponse.success("转移成功");
    }

    @Override
    public void analyzeAllTenantsStream(SseEmitter emitter) {
         Page<Tenant> allTenants = getAllTenants(1, 0, 1000);
         List<Tenant> content = allTenants.getContent();
         if (content.size() > 0){
             chatAiService.analyzeAllTenantsStream(emitter,content);
         }
    }

    /**
    * @Description: 更新租户的资源信息
    * @Param: [java.lang.String, org.springframework.web.servlet.mvc.method.annotation.SseEmitter]
    * @return: void
    * @Author: nodewebzsz
    * @Date: 2/27/26 10:32 AM
    */
    @Override
    public void updateTenantWithSSE(String tenantId, SseEmitter emitter) {
        CompletableFuture.runAsync(() -> {
            try {
                // 0. 前置健康探测：账号已被封禁时立即终止，不再执行虚假的实例/数据库同步
                sendSseEvent(emitter, "progress", "正在探测账号健康状态...");
                Long tid = Long.valueOf(tenantId);
                ResponseEntity<?> probe = oracleInstanceService.checkAccountStatus(tid);
                Map<String, Object> probeBody = (probe != null && probe.getBody() instanceof Map)
                        ? (Map<String, Object>) probe.getBody() : null;
                if (probeBody == null || !"success".equals(probeBody.get("status"))) {
                    boolean authFailure = probeBody != null && "auth".equals(probeBody.get("errorKind"));
                    if (authFailure) {
                        // 认证类失败(401/NotAuthenticated)判定账号死亡，置为失效让列表/详情页胶囊变红
                        tenantRepository.batchUpdateStatusToInactive(Collections.singletonList(tid));
                        log.warn("租户[{}]健康探测判定账号失效(401)，已置为Inactive", tenantId);
                    }
                    String detail = probeBody == null ? "健康探测无响应" : String.valueOf(probeBody.get("message"));
                    String reason = authFailure
                            ? "账号已失效或已被封禁(401 NotAuthenticated)，更新终止"
                            : "无法连接Oracle Cloud(" + detail + ")，更新终止，请检查网络或代理后重试";
                    log.warn("租户[{}]账户更新中止: {}", tenantId, detail);
                    sendSseEvent(emitter, "error", reason);
                    emitter.complete();
                    return;
                }
                sendSseEvent(emitter, "progress", "账号状态正常，开始更新租户及资源信息...");
                List<Tenant> tenants = self.updateTenancyDetail(tenantId);
                for (Tenant tenant : tenants) {
                    sendSseEvent(emitter, "progress", "开始更新租户[" + tenant.getUserName() + "]区域:["+tenant.getRegion()+"]实例资源...");
                    self.syncOci(tenant.getId());
                    //更新数据库信息
                    if (OciPermissions.allows(tenant, "MYSQL_READ")) {
                        sendSseEvent(emitter, "progress", "开始更新租户[" + tenant.getUserName() + "]区域:["+tenant.getRegion()+"]数据库资源...");
                        dbConfigService.syncMysqlFromCloud(tenant.getId());
                    }
                }
                sendSseEvent(emitter, "success", "更新完成");
                emitter.complete();
            } catch (Exception e) {
                log.warn("租户[{}]更新失败, 原因为: {}", tenantId, e.getMessage());
                sendSseEvent(emitter, "error", "更新失败: " + e.getMessage());
                emitter.completeWithError(e);
            }
        });
    }

    @Override
    public void batchUpdateStatusToInactive(List<Long> inactiveTenantIds) {
        tenantRepository.batchUpdateStatusToInactive(inactiveTenantIds);
    }

    private void sendSseEvent(SseEmitter emitter, String eventName, String data) {
        try {
            emitter.send(SseEmitter.event().name(eventName).data(data));
        } catch (IOException | IllegalStateException e) {
            log.error("SSE 推送消息失败 [事件: {}]", eventName, e);
        }
    }

    /**
     * 根据账号数量判定等级
     */
    private Map<String, Object> calculateUserLevel(int count) {
        int level;
        String title;

        if (count >= 30) {
            level = 5; title = "🏅🏅🏅🏅🏅"; // 五枚勋章
        } else if (count >= 16) {
            level = 4; title = "🏅🏅🏅🏅";
        } else if (count >= 6) {
            level = 3; title = "🏅🏅🏅";
        } else if (count >= 3) {
            level = 2; title = "🏅🏅";
        } else {
            level = 1; title = "🏅";
        }

        Map<String, Object> map = new HashMap<>();
        map.put("level", level);
        map.put("title", title);
        return map;
    }

    @Override
    public Map<String, Object> getBackupKeyInfo(Long tenantId) {
        Tenant tenant = tenantRepository.findById(tenantId)
                .orElseThrow(() -> new RuntimeException("租户不存在"));
        Tenant target = (tenant.getParenId() == null || tenant.getParenId() == 0)
                ? tenant
                : tenantRepository.findById(tenant.getParenId()).orElse(tenant);

        String keyContent = "";
        try {
            if (target.getKeyFile() != null && Files.exists(Paths.get(target.getKeyFile()))) {
                keyContent = new String(Files.readAllBytes(Paths.get(target.getKeyFile())), StandardCharsets.UTF_8);
            }
        } catch (Exception e) {
            log.warn("读取租户[{}]私钥文件失败: {}", target.getId(), target.getKeyFile(), e);
        }

        String realTenantName = StringUtils.isNotBlank(target.getTenancyName())
                ? target.getTenancyName()
                : (StringUtils.isNotBlank(target.getDefName()) ? target.getDefName() : (StringUtils.isNotBlank(target.getUserName()) ? target.getUserName() : "oci_api"));
        String regionCode = RegionEnum.getRegionCode(target.getRegion());
        if (StringUtils.isBlank(regionCode)) {
            regionCode = "ap-singapore-1";
        }
        String fileName = realTenantName + "_private_key.pem";
        String configSnippet = String.format(
                "[DEFAULT]\nuser=%s\nfingerprint=%s\ntenancy=%s\nregion=%s\nkey_file=./%s\n",
                target.getTenantId() != null ? target.getTenantId() : "",
                target.getFingerprint() != null ? target.getFingerprint() : "",
                target.getTenancy() != null ? target.getTenancy() : "",
                regionCode,
                fileName
        );

        Map<String, Object> res = new HashMap<>();
        res.put("tenantId", target.getId());
        res.put("userName", realTenantName);
        res.put("userOcid", target.getTenantId());
        res.put("tenancyOcid", target.getTenancy());
        res.put("fingerprint", target.getFingerprint());
        res.put("region", regionCode);
        res.put("fileName", fileName);
        res.put("keyContent", keyContent);
        res.put("configSnippet", configSnippet);
        return res;
    }

    @Override
    public void switchRestrictedApiWithSSE(Long tenantId, SseEmitter emitter) {
        switchRestrictedApiWithSSE(tenantId, null, null, null, emitter);
    }

    @Override
    public void switchRestrictedApiWithSSE(Long tenantId, String managedUserNameParam, String permissionsJson, String accountScopeJson, SseEmitter emitter) {
        CompletableFuture.runAsync(() -> {
            try {
                Tenant tenant = tenantRepository.findById(tenantId)
                        .orElseThrow(() -> new RuntimeException("租户不存在"));
                Tenant parentTenant = (tenant.getParenId() == null || tenant.getParenId() == 0)
                        ? tenant
                        : tenantRepository.findById(tenant.getParenId()).orElse(tenant);

                Set<String> selected;
                if (StringUtils.isNotBlank(permissionsJson)) {
                    selected = OciPermissionCatalog.normalize(OciPermissionCatalog.parse(permissionsJson));
                } else {
                    selected = OciPermissionCatalog.normalize(new HashSet<>(Arrays.asList(
                            "BASIC_READ", "INSTANCE_POWER", "INSTANCE_CREATE", "INSTANCE_DELETE",
                            "INSTANCE_UPDATE", "INSTANCE_REINSTALL", "VOLUME_MANAGE", "NETWORK_MANAGE",
                            "COST_READ", "TRAFFIC_READ", "USER_READ"
                    )));
                }
                if (selected.isEmpty()) {
                    selected = Collections.singleton("BASIC_READ");
                }
                final Set<String> finalSelected = selected;
                AccountPermissionScope scope = AccountPermissionScope.forSelection(accountScopeJson, selected);

                TenantProxyBinder.applyForTenant(parentTenant);
                SimpleAuthenticationDetailsProvider adminProvider = OciUtils.getProvider(parentTenant);
                String tenancyOcid = parentTenant.getTenancy();
                String requestedUserName = StringUtils.isNotBlank(managedUserNameParam)
                        ? managedUserNameParam.trim()
                        : "oci-pool-operator";

                ManagedOciIdentityProvisioner.ExistingIdentity previous = new ManagedOciIdentityProvisioner.ExistingIdentity();
                if (OciPermissions.isManaged(parentTenant) && requestedUserName.equalsIgnoreCase(parentTenant.getManagedUserName())) {
                    previous.setUserId(parentTenant.getTenantId());
                    previous.setGroupId(parentTenant.getManagedGroupId());
                    previous.setPolicyId(parentTenant.getManagedPolicyId());
                    previous.setDomainId(parentTenant.getManagedDomainId());
                    previous.setFingerprint(parentTenant.getFingerprint());
                }

                // ── 步骤 1~4: 统一委托给 ManagedOciIdentityProvisioner 幂等编排 ──
                ManagedOciIdentityProvisioner.Result provResult = managedIdentityProvisioner.provision(
                        adminProvider,
                        tenancyOcid,
                        parentTenant.getTenantId(),
                        requestedUserName,
                        gid -> OciPermissionCatalog.statements(gid, finalSelected, scope),
                        previous,
                        selected,
                        scope,
                        new ManagedOciIdentityProvisioner.ProgressListener() {
                            @Override
                            public void onGroupReady(String gName, String gId) {
                                sendStepSse(emitter, 1, "创建专用组", gName, gId, LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm:ss")));
                            }

                            @Override
                            public void onPolicyReady(String pName, String pId) {
                                sendStepSse(emitter, 2, "创建权限策略", pName, pId, LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm:ss")));
                            }

                            @Override
                            public void onUserReady(String uName, String uId) {
                                sendStepSse(emitter, 3, "创建受限用户并加入组", uName, uId, LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm:ss")));
                            }

                            @Override
                            public void onKeyReady(String fp) {
                                sendStepSse(emitter, 4, "生成新 Key 并上传公钥", "指纹: " + fp, fp, LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm:ss")));
                            }
                        }
                );

                String domainName = StringUtils.defaultIfBlank(provResult.getDomainName(), "Default");
                String groupName = provResult.getGroupName();
                String groupId = provResult.getGroupId();
                String policyName = provResult.getPolicyName();
                String policyId = provResult.getPolicyId();
                String userName = requestedUserName;
                String userId = provResult.getTargetUserId();
                String newFingerprint = provResult.getFingerprint();
                String domainId = provResult.getDomainId();
                String domainUrl = provResult.getDomainUrl();
                String domainGrantsJson = provResult.getDomainGrantsJson();
                byte[] newKeyBytes = provResult.getPrivateKeyPem();
                if (newKeyBytes == null && StringUtils.isNotBlank(parentTenant.getKeyFile()) && Files.isRegularFile(Paths.get(parentTenant.getKeyFile()))) {
                    newKeyBytes = Files.readAllBytes(Paths.get(parentTenant.getKeyFile()));
                }
                if (newKeyBytes == null) {
                    throw new RuntimeException("未获取到受限用户私钥数据");
                }
                final byte[] testKeyBytes = newKeyBytes;

                // ── 步骤 5: 等待新 Key 和权限生效 (轮询探测 30~120s) ──────────────────
                SimpleAuthenticationDetailsProvider testProvider = SimpleAuthenticationDetailsProvider.builder()
                        .userId(userId)
                        .fingerprint(newFingerprint)
                        .tenantId(tenancyOcid)
                        .privateKeySupplier(() -> new ByteArrayInputStream(testKeyBytes))
                        .region(Region.fromRegionId(RegionEnum.getRegionCode(parentTenant.getRegion())))
                        .build();

                ComputeClient testComputeClient = ComputeClient.builder()
                        .clientConfigurator(ProxyContext.get())
                        .build(testProvider);

                boolean verified = false;
                for (int attempt = 1; attempt <= 24; attempt++) {
                    int elapsed = attempt * 5;
                    sendStepProgressSse(emitter, 5, "等待权限在全球边缘节点同步生效 (已耗时 " + elapsed + "s / 预计 30~90s)...", elapsed);
                    try {
                        testComputeClient.listInstances(ListInstancesRequest.builder()
                                .compartmentId(tenancyOcid)
                                .limit(1)
                                .build());
                        verified = true;
                        log.info("受限新 Key 鉴权探测成功，耗时 {} 秒", elapsed);
                        break;
                    } catch (BmcException bmcEx) {
                        log.debug("探测受限新 Key 响应码 [{}]: {}", bmcEx.getStatusCode(), bmcEx.getMessage());
                    } catch (Exception ex) {
                        log.debug("探测受限新 Key 异常: {}", ex.getMessage());
                    }
                    Thread.sleep(5000);
                }

                if (!verified) {
                    throw new RuntimeException("受限新密钥在 120 秒内未能在云端完成权限扩散，切换已安全中止，原配置未做任何改动");
                }
                sendStepSse(emitter, 5, "等待新 Key 和权限生效", "边缘鉴权验证通过", "", LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm:ss")));

                // ── 步骤 6: 切换系统的 API 配置 ──────────────────────────────────────
                Path managedDir = Paths.get(baseFile).toAbsolutePath().normalize().resolve("managed-oci");
                Files.createDirectories(managedDir);
                byte[] identityDigest = java.security.MessageDigest.getInstance("SHA-256")
                        .digest((tenancyOcid + "\n" + userName.toLowerCase(Locale.ROOT)).getBytes(StandardCharsets.UTF_8));
                StringBuilder identityHex = new StringBuilder();
                for (byte b : identityDigest) {
                    identityHex.append(String.format(Locale.ROOT, "%02x", b & 0xff));
                }
                Path newKeyFilePath = managedDir.resolve(identityHex + ".pem");
                Files.write(newKeyFilePath, testKeyBytes);
                String oldKeyFile = parentTenant.getKeyFile();

                parentTenant.setTenantId(userId);
                parentTenant.setFingerprint(newFingerprint);
                parentTenant.setKeyFile(newKeyFilePath.toString());
                parentTenant.setPermissionMode(OciPermissions.MODE);
                parentTenant.setPermissionsJson(OciPermissionCatalog.serialize(selected));
                parentTenant.setManagedUserName(userName);
                parentTenant.setManagedGroupId(groupId);
                parentTenant.setManagedPolicyId(policyId);
                parentTenant.setAccountScopeJson(scope.toJson());
                parentTenant.setManagedDomainId(domainId);
                parentTenant.setManagedDomainUrl(domainUrl);
                parentTenant.setManagedDomainGrantsJson(domainGrantsJson);
                List<Tenant> credentialRows = new ArrayList<>();
                credentialRows.add(parentTenant);

                List<Tenant> children = tenantRepository.findByParenId(parentTenant.getId());
                if (!CollectionUtils.isEmpty(children)) {
                    for (Tenant child : children) {
                        child.setTenantId(userId);
                        child.setFingerprint(newFingerprint);
                        child.setKeyFile(newKeyFilePath.toString());
                        child.setPermissionMode(OciPermissions.MODE);
                        child.setPermissionsJson(OciPermissionCatalog.serialize(selected));
                        child.setManagedUserName(userName);
                        child.setManagedGroupId(groupId);
                        child.setManagedPolicyId(policyId);
                        child.setAccountScopeJson(scope.toJson());
                        child.setManagedDomainId(domainId);
                        child.setManagedDomainUrl(domainUrl);
                        child.setManagedDomainGrantsJson(domainGrantsJson);
                        credentialRows.add(child);
                    }
                }
                tenantRepository.saveAll(credentialRows);
                OciCacheInvalidator.evictCredentialsAfterCommit(parentTenant);
                if (aiClientManager != null) {
                    credentialRows.forEach(aiClientManager::removeClient);
                }
                sendStepSse(emitter, 6, "切换系统的 API 配置", "本地配置更新完成", "", LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm:ss")));

                // ── 步骤 7: 复验新配置 ────────────────────────────────────────────────
                try {
                    Tenant freshTenant = tenantRepository.findById(parentTenant.getId()).orElse(parentTenant);
                    SimpleAuthenticationDetailsProvider freshProvider = OciUtils.getProvider(freshTenant);
                    ComputeClient freshComputeClient = ComputeClient.builder()
                            .clientConfigurator(ProxyContext.get())
                            .build(freshProvider);
                    freshComputeClient.listInstances(ListInstancesRequest.builder()
                            .compartmentId(freshTenant.getTenancy())
                            .limit(1)
                            .build());
                    sendStepSse(emitter, 7, "复验新配置", "新配置实机环境冒烟测试通过", "", LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm:ss")));
                } catch (Exception ex) {
                    log.warn("复验新配置产生警告(不影响切换成功): {}", ex.getMessage());
                    sendStepSse(emitter, 7, "复验新配置", "配置切换已完成", "", LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm:ss")));
                }

                // ── 步骤 8: 清理项目内旧凭据并完成 ─────────────────────────────────────
                try {
                    if (StringUtils.isNotBlank(oldKeyFile) && !oldKeyFile.equals(newKeyFilePath.toString())) {
                        Path oldPath = Paths.get(oldKeyFile);
                        if (Files.exists(oldPath)) {
                            Files.delete(oldPath);
                            log.info("已安全删除本地旧私钥文件: {}", oldKeyFile);
                        }
                    }
                } catch (Exception ex) {
                    log.warn("清理本地旧私钥失败: {}", oldKeyFile, ex);
                }

                Map<String, Object> summary = new HashMap<>();
                summary.put("type", "step_done");
                summary.put("step", 8);
                summary.put("title", "清理项目内旧凭据并完成");
                summary.put("domainName", domainName);
                summary.put("groupName", groupName);
                summary.put("groupId", groupId);
                summary.put("policyName", policyName);
                summary.put("policyId", policyId);
                summary.put("userName", userName);
                summary.put("userId", userId);
                summary.put("fingerprint", newFingerprint);
                summary.put("permissionMode", OciPermissions.MODE);
                summary.put("permissions", selected);
                summary.put("managedUserName", userName);
                summary.put("time", LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm:ss")));
                sendSseEvent(emitter, "step", JSONUtil.toJsonStr(summary));

                sendSseEvent(emitter, "success", "受限 API 切换完成");
                emitter.complete();
            } catch (Exception e) {
                log.error("切换为受限 API 失败, tenantId: {}", tenantId, e);
                Map<String, Object> err = new HashMap<>();
                err.put("type", "error");
                err.put("message", e.getMessage());
                sendSseEvent(emitter, "error", JSONUtil.toJsonStr(err));
                emitter.complete();
            }
        });
    }

    private void sendStepSse(SseEmitter emitter, int step, String title, String detail, String extra, String time) {
        Map<String, Object> data = new HashMap<>();
        data.put("type", "step_done");
        data.put("step", step);
        data.put("title", title);
        data.put("detail", detail);
        data.put("extra", extra);
        data.put("time", time);
        sendSseEvent(emitter, "step", JSONUtil.toJsonStr(data));
    }

    private void sendStepProgressSse(SseEmitter emitter, int step, String detail, int elapsedSeconds) {
        Map<String, Object> data = new HashMap<>();
        data.put("type", "step_progress");
        data.put("step", step);
        data.put("detail", detail);
        data.put("elapsed", elapsedSeconds);
        sendSseEvent(emitter, "step", JSONUtil.toJsonStr(data));
    }

    @Override
    public TenantPortraitVO getTenantPortrait() {
        List<Tenant> allTenants = tenantRepository.findAll();
        if (allTenants != null && !allTenants.isEmpty() && registerDetailRepository != null) {
            List<Tenant> mainTenants = allTenants.stream()
                    .filter(TenantServiceImpl::isPortraitMainTenant)
                    .collect(Collectors.toList());
            List<String> tenantIds = mainTenants.stream()
                    .map(Tenant::getTenantId)
                    .filter(StringUtils::isNotBlank)
                    .distinct()
                    .collect(Collectors.toList());
            Map<String, RegisterDetail> byOcid = tenantIds.isEmpty()
                    ? Collections.emptyMap()
                    : registerDetailRepository.findByTenantIdIn(tenantIds).stream()
                            .filter(d -> d != null && StringUtils.isNotBlank(d.getTenantId()))
                            .collect(Collectors.toMap(RegisterDetail::getTenantId, d -> d, (a, b) -> a));

            List<Long> localIds = mainTenants.stream()
                    .map(Tenant::getId)
                    .filter(Objects::nonNull)
                    .collect(Collectors.toList());
            Map<Long, RegisterDetail> byPrvId = localIds.isEmpty()
                    ? Collections.emptyMap()
                    : registerDetailRepository.findByTenantPrvIdIn(localIds).stream()
                            .filter(d -> d != null && d.getTenantPrvId() != null)
                            .collect(Collectors.toMap(RegisterDetail::getTenantPrvId, d -> d,
                                    (a, b) -> (a.getId() != null && b.getId() != null && a.getId() >= b.getId()) ? a : b));

            for (Tenant main : mainTenants) {
                if (main.getRegisterDetail() == null) {
                    RegisterDetail detail = byPrvId.getOrDefault(main.getId(), byOcid.get(main.getTenantId()));
                    if (detail != null) {
                        main.setRegisterDetail(detail);
                    }
                }
            }
        }
        return computeTenantPortrait(allTenants);
    }

    private static boolean isPortraitMainTenant(Tenant tenant) {
        return tenant != null
                && tenant.getCloudType() == CloudTypeEnum.ORACLE_CLOUD.getType()
                && (tenant.getParenId() == null || tenant.getParenId() == 0L)
                && !Boolean.FALSE.equals(tenant.getIsHomeRegion());
    }

    public static TenantPortraitVO computeTenantPortrait(List<Tenant> allTenants) {
        TenantPortraitVO vo = new TenantPortraitVO();
        Map<String, Long> ageBuckets = new LinkedHashMap<>();
        ageBuckets.put("lt30d", 0L);
        ageBuckets.put("d30To180", 0L);
        ageBuckets.put("d180To365", 0L);
        ageBuckets.put("gt365d", 0L);

        Map<String, Long> regionBuckets = new LinkedHashMap<>();
        regionBuckets.put("r1", 0L);
        regionBuckets.put("r2", 0L);
        regionBuckets.put("r3Plus", 0L);

        vo.setAgeBuckets(ageBuckets);
        vo.setRegionCountBuckets(regionBuckets);

        if (allTenants == null || allTenants.isEmpty()) {
            return vo;
        }

        Map<Long, Long> childCountByParent = new HashMap<>();
        List<Tenant> mainTenants = new ArrayList<>();
        long inactive = 0L;
        for (Tenant t : allTenants) {
            if (t == null || t.getCloudType() != CloudTypeEnum.ORACLE_CLOUD.getType()) {
                continue;
            }
            if (isPortraitMainTenant(t)) {
                if (Boolean.FALSE.equals(t.getActive())) {
                    inactive++;
                } else {
                    mainTenants.add(t);
                }
            } else if (t.getParenId() != null && t.getParenId() > 0L) {
                childCountByParent.merge(t.getParenId(), 1L, Long::sum);
            }
        }

        long upgraded = 0L;
        long free = 0L;
        long unknownPlan = 0L;
        long corporate = 0L;
        long personal = 0L;
        long unknownEntity = 0L;
        long overHalfYear = 0L;
        long overOneYear = 0L;
        long multiRegion = 0L;

        for (Tenant main : mainTenants) {
            String plan = resolveAccountPlan(main);
            if ("upgrade".equals(plan)) {
                upgraded++;
            } else if ("free".equals(plan)) {
                free++;
            } else {
                unknownPlan++;
            }

            RegisterDetail rd = main.getRegisterDetail();
            Subscription.AccountType entityType = rd != null ? rd.getAccountType() : null;
            if (entityType == Subscription.AccountType.Corporate
                    || entityType == Subscription.AccountType.CorporateSubmitted) {
                corporate++;
            } else if (entityType == Subscription.AccountType.Personal) {
                personal++;
            } else {
                unknownEntity++;
            }

            long days = resolveTenantAgeDays(main, rd);
            if (days >= 180L) {
                overHalfYear++;
            }
            if (days >= 365L) {
                overOneYear++;
            }
            if (days < 30L) {
                ageBuckets.merge("lt30d", 1L, Long::sum);
            } else if (days < 180L) {
                ageBuckets.merge("d30To180", 1L, Long::sum);
            } else if (days < 365L) {
                ageBuckets.merge("d180To365", 1L, Long::sum);
            } else {
                ageBuckets.merge("gt365d", 1L, Long::sum);
            }

            long childCount = main.getId() != null ? childCountByParent.getOrDefault(main.getId(), 0L) : 0L;
            long regionCount = 1L + childCount;
            if (regionCount >= 2L) {
                multiRegion++;
            }
            if (regionCount <= 1L) {
                regionBuckets.merge("r1", 1L, Long::sum);
            } else if (regionCount == 2L) {
                regionBuckets.merge("r2", 1L, Long::sum);
            } else {
                regionBuckets.merge("r3Plus", 1L, Long::sum);
            }
        }

        vo.setTotalMainTenants(mainTenants.size());
        vo.setInactiveCount(inactive);
        vo.setUpgradedCount(upgraded);
        vo.setFreeCount(free);
        vo.setUnknownPlanCount(unknownPlan);
        vo.setCorporateCount(corporate);
        vo.setPersonalCount(personal);
        vo.setUnknownEntityCount(unknownEntity);
        vo.setOverHalfYearCount(overHalfYear);
        vo.setOverOneYearCount(overOneYear);
        vo.setMultiRegionCount(multiRegion);
        return vo;
    }

    private static String resolveImportedAccountType(Subscription subscription, TenancyDetail tenancyDetail) {
        if (subscription != null && subscription.getPlanType() != null) {
            if (subscription.getPlanType() == Subscription.PlanType.Payg) {
                return AccountTypeEnum.UPGRADE_ACCOUNT.getType();
            }
            if (subscription.getPlanType() == Subscription.PlanType.FreeTier) {
                return AccountTypeEnum.FREE_ACCOUNT.getType();
            }
        }
        AccountTypeEnum accountTypeEnum = tenancyDetail != null ? tenancyDetail.getAccountTypeEnum() : null;
        return accountTypeEnum != null ? accountTypeEnum.getType() : AccountTypeEnum.UN_KNOW_ACCOUNT.getType();
    }

    private static String resolveAccountPlan(Tenant tenant) {
        RegisterDetail rd = tenant.getRegisterDetail();
        if (rd != null && rd.getPlanType() != null) {
            if (rd.getPlanType() == Subscription.PlanType.Payg) {
                return "upgrade";
            }
            if (rd.getPlanType() == Subscription.PlanType.FreeTier) {
                return "free";
            }
        }
        String raw = tenant.getAccountType();
        if (StringUtils.isNotBlank(raw)) {
            String upper = raw.trim().toUpperCase(Locale.ROOT);
            if ("PAID".equals(upper)
                    || "PAYG".equals(upper)
                    || "UPGRADE_ACCOUNT".equals(upper)
                    || raw.contains("升级")) {
                return "upgrade";
            }
            if (upper.contains("FREE") || upper.contains("TRIAL") || raw.contains("免费") || raw.contains("试用")) {
                return "free";
            }
        }
        String typeName = tenant.getAccountTypeName();
        if (StringUtils.isNotBlank(typeName)) {
            if (typeName.contains("升级")) {
                return "upgrade";
            }
            if (typeName.contains("免费") || typeName.contains("试用")) {
                return "free";
            }
        }
        return "unknown";
    }

    /**
     * 安全解析上传私钥的落盘路径，防止经由 originalFilename 触发路径穿越写入目录外文件
     */
    public static Path resolveSafeKeyFilePath(String baseDir, String originalFilename) {
        if (StringUtils.isBlank(baseDir)) {
            throw new IllegalArgumentException("密钥存储目录未配置");
        }
        String rawName = originalFilename == null ? "" : originalFilename;
        if (rawName.indexOf('\0') >= 0) {
            throw new IllegalArgumentException("非法私钥文件名");
        }
        // 统一剥离 Unix/Windows 路径分隔符，仅保留末段文件名
        int lastSlash = Math.max(rawName.lastIndexOf('/'), rawName.lastIndexOf('\\'));
        String baseName = lastSlash >= 0 ? rawName.substring(lastSlash + 1) : rawName;
        String sanitized = baseName.replaceAll("[^A-Za-z0-9._-]", "_");
        while (sanitized.startsWith(".")) {
            sanitized = sanitized.substring(1);
        }
        if (sanitized.isEmpty() || ".".equals(sanitized) || "..".equals(sanitized)) {
            sanitized = "oci_key.pem";
        }
        if (sanitized.length() > 120) {
            sanitized = sanitized.substring(sanitized.length() - 120);
        }
        String timestamp = LocalDateTime.now().format(java.time.format.DateTimeFormatter.ofPattern("yyyyMMddHHmmssSSS"));
        String uniqueSuffix = UUID.randomUUID().toString().replace("-", "").substring(0, 8);
        String safeFileName = timestamp + "_" + uniqueSuffix + "_" + sanitized;

        Path normalizedBase = Paths.get(baseDir).toAbsolutePath().normalize();
        Path resolved = normalizedBase.resolve(safeFileName).normalize();
        if (!resolved.startsWith(normalizedBase)) {
            throw new IllegalArgumentException("非法私钥文件路径");
        }
        return resolved;
    }

    private static long resolveTenantAgeDays(Tenant tenant, RegisterDetail rd) {
        String activeDays = tenant.getActiveDays();
        if (StringUtils.isNotBlank(activeDays)) {
            String digits = activeDays.replaceAll("[^0-9-]", "").trim();
            if (StringUtils.isNotBlank(digits)) {
                try {
                    return Math.max(0L, Long.parseLong(digits));
                } catch (NumberFormatException ignored) {
                }
            }
        }
        if (rd != null && rd.getRegisterTime() != null) {
            long days = java.time.temporal.ChronoUnit.DAYS.between(
                    rd.getRegisterTime().toInstant(), java.time.Instant.now());
            return Math.max(0L, days);
        }
        if (tenant.getCreatedAt() != null) {
            long days = java.time.temporal.ChronoUnit.DAYS.between(
                    tenant.getCreatedAt(), LocalDateTime.now());
            return Math.max(0L, days);
        }
        return 0L;
    }
}

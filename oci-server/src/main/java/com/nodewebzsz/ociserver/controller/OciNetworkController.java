package com.nodewebzsz.ociserver.controller;

import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.service.oracle.OciNetworkService;
import lombok.extern.slf4j.Slf4j;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import javax.annotation.Resource;
import java.util.Map;

/**
 * OCI 虚拟云网络 (VCN) 管理控制台接口：
 * VCN、子网、路由表、安全列表、互联网/NAT/服务网关、NSG 与保留公网 IP。
 */
@Slf4j
@RestController
@RequestMapping("/api/oci/network")
public class OciNetworkController extends BaseController {

    @Resource
    private OciNetworkService ociNetworkService;

    @GetMapping("/overview")
    public ApiResponse getOverview(
            @RequestParam Long tenantId,
            @RequestParam(value = "refresh", defaultValue = "false") boolean refresh) {
        try {
            return ApiResponse.success(ociNetworkService.getOverview(tenantId, refresh));
        } catch (Exception e) {
            log.warn("查询网络总览失败 tenantId={}: {}", tenantId, e.getMessage());
            return ApiResponse.error(safeMessage(e, "查询网络总览失败"));
        }
    }

    @GetMapping("/vcn-detail")
    public ApiResponse getVcnDetail(
            @RequestParam Long tenantId,
            @RequestParam String vcnId,
            @RequestParam(required = false) String compartmentId,
            @RequestParam(value = "refresh", defaultValue = "false") boolean refresh) {
        try {
            return ApiResponse.success(ociNetworkService.getVcnDetail(tenantId, vcnId, compartmentId, refresh));
        } catch (Exception e) {
            log.warn("查询 VCN 详情失败 tenantId={} vcnId={}: {}", tenantId, vcnId, e.getMessage());
            return ApiResponse.error(safeMessage(e, "查询 VCN 详情失败"));
        }
    }

    @PostMapping("/vcn/create")
    public ApiResponse createVcn(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            Map<String, Object> res = ociNetworkService.createVcn(
                    tenantId,
                    readStr(body, "displayName"),
                    readStr(body, "cidrBlock"),
                    readStr(body, "dnsLabel"),
                    readBool(body, "isIpv6Enabled", false),
                    readBool(body, "quickSetup", true)
            );
            return ApiResponse.success(res);
        } catch (Exception e) {
            log.warn("创建 VCN 失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "创建 VCN 失败"));
        }
    }

    @PostMapping("/vcn/delete")
    public ApiResponse deleteVcn(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            ociNetworkService.deleteVcn(tenantId, readStr(body, "vcnId"));
            return ApiResponse.success("已删除 VCN");
        } catch (Exception e) {
            log.warn("删除 VCN 失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "删除 VCN 失败"));
        }
    }

    @PostMapping("/subnet/create")
    public ApiResponse createSubnet(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            Map<String, Object> res = ociNetworkService.createSubnet(
                    tenantId,
                    readStr(body, "vcnId"),
                    readStr(body, "compartmentId"),
                    readStr(body, "displayName"),
                    readStr(body, "cidrBlock"),
                    readBool(body, "prohibitPublicIpOnVnic", false),
                    readStr(body, "routeTableId"),
                    readStr(body, "securityListId"),
                    readStr(body, "dnsLabel")
            );
            return ApiResponse.success(res);
        } catch (Exception e) {
            log.warn("创建子网失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "创建子网失败"));
        }
    }

    @PostMapping("/subnet/delete")
    public ApiResponse deleteSubnet(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            ociNetworkService.deleteSubnet(tenantId, readStr(body, "subnetId"));
            return ApiResponse.success("已删除子网");
        } catch (Exception e) {
            log.warn("删除子网失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "删除子网失败"));
        }
    }

    @PostMapping("/route-table/rules")
    public ApiResponse mutateRouteRule(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            ociNetworkService.mutateRouteRule(
                    tenantId,
                    readStr(body, "routeTableId"),
                    readStr(body, "action"),
                    readStr(body, "destination"),
                    readStr(body, "destinationType"),
                    readStr(body, "networkEntityId"),
                    readStr(body, "description"),
                    readInt(body, "ruleIndex")
            );
            return ApiResponse.success("路由表已更新");
        } catch (Exception e) {
            log.warn("更新路由表失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "更新路由表失败"));
        }
    }

    @PostMapping("/security-list/rules")
    public ApiResponse mutateSecurityListRule(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            ociNetworkService.mutateSecurityListRule(
                    tenantId,
                    readStr(body, "securityListId"),
                    readStr(body, "direction"),
                    readStr(body, "action"),
                    readStr(body, "cidr"),
                    readStr(body, "protocol"),
                    readInt(body, "portMin"),
                    readInt(body, "portMax"),
                    readBool(body, "isStateless", false),
                    readStr(body, "description"),
                    readInt(body, "ruleIndex")
            );
            return ApiResponse.success("安全列表规则已更新");
        } catch (Exception e) {
            log.warn("更新安全列表规则失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "更新安全列表规则失败"));
        }
    }

    @PostMapping("/internet-gateway/action")
    public ApiResponse mutateInternetGateway(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            Boolean enabled = body != null && body.get("isEnabled") != null
                    ? Boolean.valueOf(String.valueOf(body.get("isEnabled")))
                    : null;
            ociNetworkService.mutateInternetGateway(
                    tenantId,
                    readStr(body, "vcnId"),
                    readStr(body, "compartmentId"),
                    readStr(body, "gatewayId"),
                    readStr(body, "action"),
                    readStr(body, "displayName"),
                    enabled
            );
            return ApiResponse.success("互联网网关操作成功");
        } catch (Exception e) {
            log.warn("互联网网关操作失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "互联网网关操作失败"));
        }
    }

    @PostMapping("/nat-gateway/action")
    public ApiResponse mutateNatGateway(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            ociNetworkService.mutateNatGateway(
                    tenantId,
                    readStr(body, "vcnId"),
                    readStr(body, "compartmentId"),
                    readStr(body, "gatewayId"),
                    readStr(body, "action"),
                    readStr(body, "displayName")
            );
            return ApiResponse.success("NAT 网关操作成功");
        } catch (Exception e) {
            log.warn("NAT 网关操作失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "NAT 网关操作失败"));
        }
    }

    @PostMapping("/public-ip/create")
    public ApiResponse createReservedPublicIp(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            Map<String, Object> res = ociNetworkService.createReservedPublicIp(
                    tenantId,
                    readStr(body, "compartmentId"),
                    readStr(body, "displayName"),
                    readStr(body, "privateIpId")
            );
            return ApiResponse.success(res);
        } catch (Exception e) {
            log.warn("创建保留公网 IP 失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "创建保留公网 IP 失败"));
        }
    }

    @PostMapping("/public-ip/update")
    public ApiResponse updateReservedPublicIp(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            Map<String, Object> res = ociNetworkService.updateReservedPublicIp(
                    tenantId,
                    readStr(body, "publicIpId"),
                    readStr(body, "displayName"),
                    readStr(body, "privateIpId"),
                    readBool(body, "unassign", false)
            );
            return ApiResponse.success(res);
        } catch (Exception e) {
            log.warn("更新保留公网 IP 失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "更新保留公网 IP 失败"));
        }
    }

    @PostMapping("/public-ip/delete")
    public ApiResponse deleteReservedPublicIp(@RequestBody Map<String, Object> body) {
        try {
            Long tenantId = readLong(body, "tenantId");
            ociNetworkService.deleteReservedPublicIp(tenantId, readStr(body, "publicIpId"));
            return ApiResponse.success("已释放保留公网 IP");
        } catch (Exception e) {
            log.warn("释放保留公网 IP 失败: {}", e.getMessage());
            return ApiResponse.error(safeMessage(e, "释放保留公网 IP 失败"));
        }
    }

    private static Long readLong(Map<String, Object> body, String key) {
        if (body == null || body.get(key) == null) return null;
        String val = String.valueOf(body.get(key)).trim();
        if (val.isEmpty()) return null;
        try {
            return Long.valueOf(val);
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException(key + " 格式无效");
        }
    }

    private static Integer readInt(Map<String, Object> body, String key) {
        if (body == null || body.get(key) == null) return null;
        String val = String.valueOf(body.get(key)).trim();
        if (val.isEmpty()) return null;
        try {
            return Integer.valueOf(val);
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException(key + " 必须为整数");
        }
    }

    private static String readStr(Map<String, Object> body, String key) {
        if (body == null || body.get(key) == null) return "";
        return String.valueOf(body.get(key)).trim();
    }

    private static boolean readBool(Map<String, Object> body, String key, boolean fallback) {
        if (body == null || body.get(key) == null) return fallback;
        return Boolean.parseBoolean(String.valueOf(body.get(key)));
    }

    private static String safeMessage(Exception e, String fallback) {
        return e.getMessage() != null && !e.getMessage().trim().isEmpty() ? e.getMessage() : fallback;
    }
}

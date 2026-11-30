package com.nodewebzsz.ociserver.controller;

import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.config.security.ClientIpResolver;
import com.nodewebzsz.ociserver.config.security.IpWhitelistService;
import lombok.Data;
import lombok.extern.slf4j.Slf4j;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import javax.annotation.Resource;
import javax.servlet.http.HttpServletRequest;
import java.util.List;
import java.util.Map;

/**
 * 端口级隐身 IP 访问白名单管理接口
 */
@Slf4j
@RestController
@RequestMapping("/api/security/ip-whitelist")
public class IpWhitelistController extends BaseController {

    @Resource
    private IpWhitelistService ipWhitelistService;

    @Resource
    private ClientIpResolver clientIpResolver;

    /**
     * 获取当前白名单配置、当前客户端 IP 与最近拦截记录
     */
    @GetMapping
    public ApiResponse getConfig(HttpServletRequest request) {
        String clientIp = clientIpResolver.resolve(request);
        return ApiResponse.success(ipWhitelistService.getView(clientIp));
    }

    /**
     * 保存隐身 IP 白名单开关与规则列表
     */
    @PostMapping("/save")
    public ApiResponse saveConfig(@RequestBody SaveRequest body, HttpServletRequest request) {
        try {
            if (body == null) {
                return ApiResponse.error(400, "请求参数不能为空");
            }
            String clientIp = clientIpResolver.resolve(request);
            IpWhitelistService.WhitelistView view = ipWhitelistService.saveConfig(
                    body.isEnabled(),
                    body.getAllowLoopback(),
                    body.getEntries(),
                    clientIp
            );
            return ApiResponse.success(view);
        } catch (IllegalArgumentException e) {
            return ApiResponse.error(400, e.getMessage());
        } catch (Exception e) {
            log.error("保存隐身 IP 白名单配置失败", e);
            return ApiResponse.error("保存失败: " + e.getMessage());
        }
    }

    /**
     * 一键将当前访问 IP 加入白名单
     */
    @PostMapping("/add-current")
    public ApiResponse addCurrentIp(@RequestBody(required = false) Map<String, String> body,
                                    HttpServletRequest request) {
        try {
            String clientIp = clientIpResolver.resolve(request);
            String remark = body != null ? body.get("remark") : null;
            IpWhitelistService.WhitelistView view = ipWhitelistService.addCurrentIp(clientIp, remark);
            return ApiResponse.success(view);
        } catch (IllegalArgumentException e) {
            return ApiResponse.error(400, e.getMessage());
        } catch (Exception e) {
            log.error("添加当前 IP 到白名单失败", e);
            return ApiResponse.error("添加失败: " + e.getMessage());
        }
    }

    /**
     * 清空隐身拦截记录与计数
     */
    @PostMapping("/clear-logs")
    public ApiResponse clearLogs(HttpServletRequest request) {
        ipWhitelistService.clearBlockedLogs();
        String clientIp = clientIpResolver.resolve(request);
        return ApiResponse.success(ipWhitelistService.getView(clientIp));
    }

    @Data
    public static class SaveRequest {
        private boolean enabled;
        private Boolean allowLoopback;
        private List<IpWhitelistService.WhitelistEntry> entries;
    }
}

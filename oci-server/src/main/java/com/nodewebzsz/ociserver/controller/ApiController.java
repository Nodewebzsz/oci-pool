package com.nodewebzsz.ociserver.controller;

import cn.hutool.json.JSONUtil;
import com.nodewebzsz.dao.entity.ServerMetrics;
import com.nodewebzsz.ocicommon.enums.RegionEnum;
import com.nodewebzsz.ocicommon.utils.IpUtils;
import com.nodewebzsz.ociserver.config.exception.RateLimitException;
import com.nodewebzsz.ociserver.pojo.request.MfaConfig;
import com.nodewebzsz.ociserver.pojo.request.ServerMetricsDTO;
import com.nodewebzsz.ociserver.pojo.request.TurnstileConfig;
import com.nodewebzsz.ociserver.pojo.request.UsernameRequest;
import com.nodewebzsz.ociserver.pojo.request.VerificationRequest;
import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ocimonitor.service.ResourceProbeAuthorizationException;
import com.nodewebzsz.ocimonitor.service.ResourceProbeService;
import com.nodewebzsz.ociserver.service.MetricsService;
import com.nodewebzsz.ociserver.service.VerifyService;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.service.login.AuthSecurityService;
import com.nodewebzsz.ociserver.service.mfa.OTPService;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpHeaders;
import org.springframework.http.ResponseEntity;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

import javax.annotation.Resource;
import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpSession;
import javax.validation.Valid;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static com.nodewebzsz.ocicommon.param.ApiResponse.SUCCESS;
import com.nodewebzsz.ociserver.utils.PingUtil;

/**
 * @author nodewebzsz
 * @date 2024:11:16日 19:59
 */
@Slf4j
@RestController
@RequestMapping("/api")
public class ApiController  extends BaseController{



    @Resource
    private MetricsService metricsService;

    @Resource
    private ResourceProbeService resourceProbeService;

    @Resource
    private VerifyService verifyService;

    @Resource
    private AuthSecurityService authSecurityService;

    @Resource
    OTPService otpService;

    @Resource
    SystemConfigService systemConfigService;

    /**
     * 接收服务器上报的监控数据
     */
    @PostMapping("metrics/reportMetrics")
    public ResponseEntity<?> reportMetrics(
            @RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String authorization,
            @RequestBody ServerMetrics metrics) {
        try {
            ServerMetrics savedMetrics = resourceProbeService.acceptReport(authorization, metrics.getServerId(),
                    ResourceProbeService.LEGACY, () -> {
                        if (metrics.getCpuUsage() == null || metrics.getMemoryUsage() == null || metrics.getDiskUsage() == null) {
                            throw new IllegalArgumentException("Incomplete metrics report");
                        }
                        metrics.setId(null);
                        return metricsService.saveMetrics(metrics);
                    }).getResult();
            return ResponseEntity.ok(savedMetrics);
        } catch (ResourceProbeAuthorizationException e) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .header(HttpHeaders.WWW_AUTHENTICATE, "Bearer").body(e.getMessage());
        } catch (IllegalArgumentException e) {
            log.warn("Invalid metrics data received: {}", e.getMessage());
            return ResponseEntity
                    .badRequest()
                    .body(e.getMessage());
        } catch (Exception e) {
            log.error("Error processing metrics", e);
            return ResponseEntity
                    .status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body("Internal server error");
        }
    }


    /**
     * 获取最新监控数据的API接口
     */
    @GetMapping("metrics/status")
    @ResponseBody
    public ResponseEntity<List<ServerMetricsDTO>> getMetricsStatus() {
        List<ServerMetricsDTO> metrics = metricsService.getAllServerMetrics();
        return ResponseEntity.ok(metrics);
    }

    /**
     * 获取单个服务器的监控数据
     */
    @GetMapping("metrics/{serverId}")
    @ResponseBody
    public ResponseEntity<ServerMetrics> getServerMetrics(@PathVariable String serverId) {
        ServerMetrics metrics = metricsService.getServerStatus(serverId);
        return ResponseEntity.ok(metrics);
    }

    //
    @GetMapping("metrics/deleteMetrics")
    @ResponseBody
    public ResponseEntity<Map<String, Object>> deleteMetrics(@RequestParam("serverId") String serverId) {
        metricsService.deleteMetrics(serverId);
        Map<String, Object> response = new HashMap<>();
        response.put("success", true);
        return ResponseEntity.ok(response);
    }

    @GetMapping("/config/message-enabled")
    public boolean isMessageEnabled() {
        return verifyService.isMessageEnabled();
    }

    @GetMapping("/config/mfa-enabled")
    @ResponseBody
    public boolean getMfaEnabled() {
        MfaConfig mfaConfig = verifyService.getMfaConfig();
        return mfaConfig.isEnabled();
    }

    @GetMapping("/config/turnstile")
    @ResponseBody
    public Map<String, Object> getTurnstileConfig() {
        TurnstileConfig config = systemConfigService.getTurnstileConfig();
        Map<String, Object> result = new HashMap<>();
        result.put("enabled", config.isEnabled());
        // 只返回 siteKey（公开的），不返回 secretKey
        result.put("siteKey", config.isEnabled() ? config.getSiteKey() : "");
        return result;
    }

    @PostMapping("/config/verify-mfa-code")
    @ResponseBody
    public ResponseEntity<?> verifyMfaCode(@RequestBody Map<String, String> request, HttpServletRequest httpServletRequest) {
        try {
            String username = request != null ? request.get("username") : null;
            String mfaCode = request != null ? request.get("mfaCode") : null;
            String clientIp = httpServletRequest != null ? IpUtils.getClientIpAddress(httpServletRequest) : "";
            String principal = StringUtils.isNotBlank(username) ? username : resolveCurrentLoginPrincipal();

            authSecurityService.checkMfaLock(clientIp, principal);

            if (StringUtils.isBlank(mfaCode) || !mfaCode.matches("\\d{6}")) {
                String failMsg = authSecurityService.recordMfaFailure(clientIp, principal);
                return ResponseEntity.badRequest().body(Collections.singletonMap("message", failMsg));
            }

            boolean isValid = otpService.verifyMfaCode(mfaCode);

            if (isValid) {
                authSecurityService.clearMfaFailure(clientIp, principal);
                // 在session中标记MFA验证通过
                ServletRequestAttributes attrs = (ServletRequestAttributes) RequestContextHolder.getRequestAttributes();
                HttpServletRequest req = attrs != null ? attrs.getRequest() : httpServletRequest;
                if (req != null && StringUtils.isNotBlank(username)) {
                    HttpSession session = req.getSession();
                    session.setAttribute("mfa_verified_" + username, true);
                }

                return ResponseEntity.ok().build();
            } else {
                String failMsg = authSecurityService.recordMfaFailure(clientIp, principal);
                return ResponseEntity.badRequest().body(Collections.singletonMap("message", failMsg));
            }
        } catch (IllegalStateException e) {
            return ResponseEntity.status(HttpStatus.TOO_MANY_REQUESTS)
                    .body(Collections.singletonMap("message", e.getMessage()));
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(Collections.singletonMap("message", e.getMessage()));
        }
    }

    /**
     * 发送验证码
     * @param request
     * @return
     */
    @PostMapping("/send-verification-code")
    public ResponseEntity<String> sendVerificationCode(@RequestBody @Valid UsernameRequest request, HttpServletRequest  httpServletRequest) {
        try {
            // 前置客户端 IP 60秒限流检查，防止高频刷验证码/告警轰炸
            String clientIp = IpUtils.getClientIpAddress(httpServletRequest);
            authSecurityService.checkAndRecordSendRateLimit(clientIp);

            verifyService.sendVerificationCodeForLogin(request.getUsername(),httpServletRequest);
            return ResponseEntity.ok().build();
        } catch (RateLimitException e) {
            return ResponseEntity.status(HttpStatus.TOO_MANY_REQUESTS)
                    .body(e.getMessage());
        } catch (Exception e) {
            Map<String, String> error = new HashMap<>();
            error.put("message", e.getMessage());
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(JSONUtil.toJsonStr(error));
        }
    }

    /**
     * 验证
     * @param request
     * @return
     */
    @PostMapping("/verify-code-login")
    public ResponseEntity<String> verifyCode(@RequestBody @Valid VerificationRequest request) {
        try {
            verifyService.checkCodeForLogin(request.getUsername(), request.getVerificationCode());
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                    .body(e.getMessage());
        }
    }

    @PostMapping("/system/verifyMfaCode")
    @ResponseBody
    public ApiResponse testVerifyMfaCode(@RequestBody Map<String, String> request, HttpServletRequest httpServletRequest) {
        try {
            String code = request != null ? request.get("code") : null;
            String clientIp = httpServletRequest != null ? IpUtils.getClientIpAddress(httpServletRequest) : "";
            String principal = resolveCurrentLoginPrincipal();

            authSecurityService.checkMfaLock(clientIp, principal);

            if (StringUtils.isBlank(code)) {
                return ApiResponse.error("验证码不能为空");
            }

            if (!code.matches("\\d{6}")) {
                String failMsg = authSecurityService.recordMfaFailure(clientIp, principal);
                return ApiResponse.error(failMsg);
            }

            // 使用当前用户的MFA密钥验证验证码
            boolean isValid = otpService.verifyMfaCode(code);

            if (isValid) {
                authSecurityService.clearMfaFailure(clientIp, principal);
                return ApiResponse.success("验证成功！您的MFA配置工作正常");
            } else {
                String failMsg = authSecurityService.recordMfaFailure(clientIp, principal);
                return ApiResponse.error(failMsg);
            }

        } catch (IllegalStateException e) {
            return ApiResponse.error(e.getMessage());
        } catch (Exception e) {
            log.error("MFA验证码验证失败", e);
            return ApiResponse.error("验证过程中发生错误，请稍后重试");
        }
    }

    private String resolveCurrentLoginPrincipal() {
        try {
            Object loginId = cn.dev33.satoken.stp.StpUtil.getLoginIdDefaultNull();
            return loginId != null ? String.valueOf(loginId) : "system-mfa";
        } catch (Exception ignored) {
            return "system-mfa";
        }
    }

    //获取oracle 端点数据
    @GetMapping("/getOracleEndpoint")
    public ApiResponse getOracleEndpoint() {
         return ApiResponse.success(RegionEnum.getAllRegion());
    }

    //获取当前访问用户的ip
    @GetMapping("/getCurrentIp")
    public ApiResponse getCurrentIp(HttpServletRequest currentRequest) {
        // 取“客户端”真实公网 IP：优先读反代头(X-Forwarded-For/X-Real-IP)，无代理时回退 remoteAddr。
        // 若拿到的是内网/回环地址(如 Docker 网关 192.168.x.x / 172.x.x.x)，说明拿不到真实公网 IP，
        // 返回错误让前端走 ipwho.is / ipify 等第三方服务取浏览器出口 IP(该 IP 会随客户端切换而变化)。
        String clientIp = IpUtils.getClientIpAddress(currentRequest);
        if (StringUtils.isBlank(clientIp) || "unknown".equalsIgnoreCase(clientIp) || PingUtil.isPrivateIP(clientIp)) {
            return ApiResponse.error("client ip is not public");
        }
        String geo = PingUtil.getGeoInfoByIP(clientIp);
        if ("内网地址".equals(geo)) geo = "";
        return ApiResponse.success(SUCCESS, clientIp + "/" + geo);
    }

}

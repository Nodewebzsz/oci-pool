package com.nodewebzsz.ociserver.controller;

import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ocicommon.param.monitor.MonitorReportDTO;
import com.nodewebzsz.ocimonitor.service.MonitorCoreService;
import com.nodewebzsz.ocimonitor.service.MonitorDeployService;
import com.nodewebzsz.ocimonitor.service.ResourceProbeAuthorizationException;
import com.nodewebzsz.ocimonitor.service.ResourceProbeService;
import com.nodewebzsz.ociserver.config.socker.MonitorWebSocketHandler;
import com.nodewebzsz.ociserver.service.AlertService;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import javax.annotation.Resource;

/**
 * @version 1.0.0
 * @ClassName MonitorApiController
 * @Description TODO
 * @Author renyx
 * @Date 2026-02-05 13:43
 */
@RestController
@RequestMapping("/api/monitor")
@Slf4j
public class MonitorApiController extends BaseController{

    @Resource
    private MonitorCoreService monitorCoreService;

    @Resource
    private MonitorDeployService monitorDeployService;

    @Resource
    private MonitorWebSocketHandler monitorWebSocketHandler;

    @Resource
    private ResourceProbeService resourceProbeService;

    @Resource
    AlertService alertService;

    @PostMapping("/install-token")
    public ResponseEntity<ApiResponse> issueInstallTicket(@RequestParam Long vpsId,
                                                        @RequestParam(defaultValue = ResourceProbeService.AGENT) String format) {
        try {
            return ResponseEntity.ok().cacheControl(CacheControl.noStore())
                    .body(ApiResponse.success(resourceProbeService.issueInstallTicket(vpsId, format)));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(ApiResponse.error(400, e.getMessage()));
        }
    }

    @PostMapping("/download")
    public ResponseEntity<?> downloadScript(@RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String authorization) {
        return resourceProbeService.redeemInstallTicket(authorization, (format, instanceId, credential) -> {
            ResponseEntity.BodyBuilder response = ResponseEntity.ok().cacheControl(CacheControl.noStore())
                    .header("X-Content-Type-Options", "nosniff");
            if (ResourceProbeService.LEGACY.equals(format)) {
                return response.contentType(MediaType.APPLICATION_JSON)
                        .body(monitorCoreService.legacyConfig(instanceId, credential));
            }
            return response.contentType(MediaType.parseMediaType("text/x-shellscript;charset=UTF-8"))
                    .body(monitorCoreService.generateInstallScript(instanceId, credential, 5));
        });
    }

    @ExceptionHandler(ResourceProbeAuthorizationException.class)
    public ResponseEntity<ApiResponse> rejectCredential() {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED).cacheControl(CacheControl.noStore())
                .header(HttpHeaders.WWW_AUTHENTICATE, "Bearer")
                .body(ApiResponse.error(401, "Invalid resource probe credential"));
    }

    /**
    * @Description: receiveReport
    * @Param: [com.nodewebzsz.ocicommon.param.monitor.MonitorReportDTO]
    * @return: com.nodewebzsz.ocicommon.param.ApiResponse
    * @Author: renyx
    * @Date: 2/5/26 2:20 PM
    */
    @PostMapping("/report")
    public ResponseEntity<ApiResponse> receiveReport(
            @RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String authorization,
            @RequestBody MonitorReportDTO reportDto) {
        ResourceProbeService.ProbeStatus status;
        try {
            status = resourceProbeService.acceptReport(authorization, reportDto.getToken(), ResourceProbeService.AGENT, () -> {
                if (reportDto.getHost() == null || reportDto.getCpu() == null || reportDto.getCpu().getUsage() == null
                        || reportDto.getMemory() == null || reportDto.getMemory().getTotal() == null
                        || reportDto.getMemory().getUsed() == null) {
                    throw new IllegalArgumentException("Incomplete resource report");
                }
                return null;
            }).getStatus();
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(ApiResponse.error(400, e.getMessage()));
        }
        reportDto.setResourceProbeState(status.getState());
        reportDto.setLastAuthenticatedReportAt(status.getLastAuthenticatedReportAt());
        monitorWebSocketHandler.broadcast(reportDto);
        alertService.sendAlertAsync(reportDto);
        return ResponseEntity.ok(ApiResponse.success("ok"));
    }

    /**
     * [管理端] 一键安装监控
     * 前端点击 "开启监控" 按钮时调用
     */
    @PostMapping("/install")
    public ApiResponse installAgent(@RequestParam String vpsId) {
        log.info("接收到安装请求, vpsId: {}", vpsId);
        try {
            return monitorDeployService.installAgent(vpsId);
        } catch (Exception e) {
            log.error("安装探针失败", e);
            return ApiResponse.error("安装失败: " + e.getMessage());
        }
    }

    /**
     * [管理端] 一键卸载监控
     * 前端点击 "关闭监控" 按钮时调用
     */
    @PostMapping("/uninstall")
    public ApiResponse uninstallAgent(@RequestParam String vpsId) {
        try {
            String result = monitorDeployService.uninstallAgent(vpsId);
            return ApiResponse.success(result);
        } catch (Exception e) {
            log.error("卸载探针失败", e);
            return ApiResponse.error("卸载失败: " + e.getMessage());
        }
    }

    @PostMapping("/revoke")
    public ApiResponse revokeManualAgent(@RequestParam Long vpsId) {
        resourceProbeService.revoke(vpsId);
        return ApiResponse.success();
    }

    @GetMapping("/status")
    public ResponseEntity<ApiResponse> getProbeStatus(@RequestParam Long vpsId) {
        try {
            return ResponseEntity.ok().cacheControl(CacheControl.noStore())
                    .body(ApiResponse.success(resourceProbeService.statusFor(vpsId)));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(ApiResponse.error(404, e.getMessage()));
        }
    }
}

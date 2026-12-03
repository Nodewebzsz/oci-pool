package com.nodewebzsz.ociserver.controller;

import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.pojo.response.IpReputationRes;
import com.nodewebzsz.ociserver.service.IpReputationService;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import javax.annotation.Resource;

/**
 * 统一公网 IP 纯净度与风险体检接口（供 Web / Mac / iOS 三端复用）
 */
@Slf4j
@RestController
@RequestMapping("/api/oci")
public class IpReputationController extends BaseController {

    @Resource
    private IpReputationService ipReputationService;

    @GetMapping("/ip-reputation")
    public ResponseEntity<ApiResponse> inspectIp(
            @RequestParam("ip") String ip,
            @RequestParam(value = "refresh", defaultValue = "false") boolean refresh) {
        try {
            IpReputationRes result = ipReputationService.inspectIp(ip, refresh);
            return ResponseEntity.ok(ApiResponse.success(result));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(ApiResponse.error(400, e.getMessage()));
        } catch (Exception e) {
            log.warn("查询 IP 纯净度失败 ip={}: {}", ip, e.getMessage());
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(ApiResponse.error(500, "查询 IP 纯净度失败，请稍后重试"));
        }
    }
}

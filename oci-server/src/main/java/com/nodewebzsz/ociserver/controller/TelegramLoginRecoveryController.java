package com.nodewebzsz.ociserver.controller;

import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.nodewebzsz.ociserver.service.login.TelegramLoginRecoveryService;
import lombok.Data;
import lombok.extern.slf4j.Slf4j;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import javax.annotation.Resource;

/**
 * Telegram 私聊登录恢复码管理接口
 */
@Slf4j
@RestController
@RequestMapping("/api/security/telegram-recovery")
public class TelegramLoginRecoveryController extends BaseController {

    @Resource
    private TelegramLoginRecoveryService recoveryService;

    /**
     * 获取当前私聊登录恢复绑定状态与恢复码状态
     */
    @GetMapping("/status")
    public ApiResponse status() {
        return ApiResponse.success(recoveryService.getStatus());
    }

    /**
     * 生成/轮换一次性恢复码（明文仅本次返回与私聊下发，服务端只存加盐摘要）
     */
    @PostMapping("/rotate")
    public ApiResponse rotate(@RequestBody(required = false) RotateRequest body) {
        try {
            boolean sendToTelegram = body == null || body.getSendToTelegram() == null || body.getSendToTelegram();
            TelegramLoginRecoveryService.IssueResult result = recoveryService.rotateRecoveryCode(sendToTelegram, "manual");
            return ApiResponse.success(result);
        } catch (IllegalStateException e) {
            return ApiResponse.error(400, e.getMessage());
        } catch (Exception e) {
            log.warn("生成 Telegram 登录恢复码失败，异常类型：{}", e.getClass().getSimpleName());
            return ApiResponse.error("生成恢复码失败，请稍后重试");
        }
    }

    /**
     * 吊销当前有效恢复码
     */
    @PostMapping("/revoke")
    public ApiResponse revoke() {
        try {
            return ApiResponse.success(recoveryService.revokeRecoveryCode());
        } catch (Exception e) {
            log.warn("吊销 Telegram 登录恢复码失败，异常类型：{}", e.getClass().getSimpleName());
            return ApiResponse.error("吊销恢复码失败，请稍后重试");
        }
    }

    @Data
    public static class RotateRequest {
        private Boolean sendToTelegram;
    }
}

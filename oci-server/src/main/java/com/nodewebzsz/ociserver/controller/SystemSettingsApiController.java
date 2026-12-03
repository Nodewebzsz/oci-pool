package com.nodewebzsz.ociserver.controller;

import com.nodewebzsz.ociserver.pojo.request.ApiTokenConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.CloudflareConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.EdgeOneConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.FeishuConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.GoogleConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.MfaConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.ProxyConfigRequest;
import com.nodewebzsz.ociserver.pojo.response.ApiTokenResponse;
import com.nodewebzsz.ociserver.service.login.LoginUserService;
import com.nodewebzsz.ociserver.pojo.request.BarkConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.DingTalkConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.GithubConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.IpCheckConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.IpReputationConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.PasswordUpdateRequest;
import com.nodewebzsz.ociserver.pojo.request.TaskConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.TelegramConfigRequest;
import com.nodewebzsz.ociserver.pojo.request.TurnstileConfigRequest;
import com.nodewebzsz.ociserver.config.context.UserContext;
import com.nodewebzsz.ociserver.config.telegram.TelegramBotConfig;
import com.nodewebzsz.ociserver.service.IpReputationService;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.third.dns.CloudflareService;
import com.nodewebzsz.ociserver.utils.EdgeUtils;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import javax.annotation.Resource;
import javax.servlet.http.HttpServletRequest;
import java.time.LocalDateTime;
import java.util.concurrent.CompletableFuture;
import java.util.HashMap;
import java.util.Map;

/**
 * @version 1.0.0
 * @ClassName SystemSettingsApiController
 * @Description TODO
 * @Author nodewebzsz
 * @Date 2024-11-21 12:55
 */
@RestController
@RequestMapping("/api/system")
@Slf4j
public class SystemSettingsApiController  extends BaseController{

    @Resource
    private LoginUserService loginUserService;

    @Resource
    private SystemConfigService systemConfigService;

    @Resource
    private CloudflareService cloudflareService;

    @Resource
    private TelegramBotConfig telegramBotConfig;

    @Resource
    private IpReputationService ipReputationService;

    @PostMapping("/updatePassword")
    public ResponseEntity<?> updatePassword(@RequestBody PasswordUpdateRequest request, HttpServletRequest httpServletRequest) {
        try {
            loginUserService.updatePassword(request, httpServletRequest);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    /**
     * 聚合返回通知渠道配置（Mac / 原生客户端加载表单用）
     */
    @GetMapping("/notifyConfigs")
    public ResponseEntity<?> notifyConfigs() {
        try {
            Map<String, Object> data = new HashMap<>();
            data.put("task", systemConfigService.getTaskConfig());
            data.put("telegram", systemConfigService.getTelegramConfig());
            data.put("proxy", systemConfigService.getProxyConfig());
            data.put("dingTalk", systemConfigService.getDingTalkConfig());
            data.put("bark", systemConfigService.getBarkConfig());
            data.put("feishu", systemConfigService.getFeishuConfig());
            Map<String, Object> body = new HashMap<>();
            body.put("success", true);
            body.put("data", data);
            return ResponseEntity.ok(body);
        } catch (Exception e) {
            log.error("获取通知配置失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(e.getMessage());
        }
    }

    @PostMapping("/updateTelegramConfig")
    public ResponseEntity<?> updateTelegramConfig(@RequestBody TelegramConfigRequest request) {
        try {
            systemConfigService.updateTelegramConfig(request);
            // 异步重启：配置保存立即返回，bot 在后台重新注册（避免网络重试阻塞保存接口）
            CompletableFuture.runAsync(() -> telegramBotConfig.restartBot());
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/updateGithubConfig")
    public ResponseEntity<?> updateGithubConfig(@RequestBody GithubConfigRequest request) {
        try {
            systemConfigService.updateGithubConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    /**
     * 更新 Google OAuth 配置
     */
    @PostMapping("/updateGoogleConfig")
    public ResponseEntity<?> updateGoogleConfig(@RequestBody GoogleConfigRequest request) {
        try {
            systemConfigService.updateGoogleConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("更新 Google 配置失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/updateDingTalkConfig")
    public ResponseEntity<Void> updateDingTalkConfig(@RequestBody DingTalkConfigRequest request) {
        try {
            systemConfigService.updateDingTalkConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("更新钉钉配置失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .build();
        }
    }

    /**
     * @Description: 测试钉钉消息发送
     * @Param: []
     * @return: org.springframework.http.ResponseEntity<java.lang.Void>
     * @Author: nodewebzsz
     * @Date: 12/14/24 4:10 PM
     */
    @PostMapping("/testDingTalk")
    public ResponseEntity<Void> testDingTalk() {
        try {
            systemConfigService.sendDingTalkMessage("这是一条测试消息 - " + LocalDateTime.now());
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("发送钉钉测试消息失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .build();
        }
    }

    /**
    * @Description: 测试tg消息发送
    * @Param: []
    * @return: org.springframework.http.ResponseEntity<java.lang.Void>
    * @Author: nodewebzsz
    * @Date: 12/14/24 4:10 PM
    */
    @PostMapping("/testTgTalk")
    public ResponseEntity<Void> testTgTalk() {
        try {
            systemConfigService.testTgTalk("这是一条测试消息 - " + LocalDateTime.now());
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("发送钉钉测试消息失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .build();
        }
    }


    /**
    * @Description: 通知定时任务,账号测活,抢机统计
    * @Param: [int]
    * @return: org.springframework.http.ResponseEntity<java.lang.String>
    * @Author nodewebzsz
    * @Date: 1/3/25 9:05 PM
    */
    @PostMapping("/updateTaskConfig")
    public ResponseEntity<?> updateTaskConfig(@RequestBody TaskConfigRequest request) {
        try {
            systemConfigService.updateTaskConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    /**
     * 聚合返回 IP 质量检测配置（Mac / 原生客户端加载表单用）
     */
    @GetMapping("/ipSettingsConfigs")
    public ResponseEntity<?> ipSettingsConfigs() {
        try {
            Map<String, Object> data = new HashMap<>();
            data.put("ipCheck", systemConfigService.getIpCheckConfig());
            data.put("ipReputation", systemConfigService.getIpReputationConfig());
            data.put("telecom", systemConfigService.getVPSConfig("telecom"));
            data.put("unicom", systemConfigService.getVPSConfig("unicom"));
            data.put("mobile", systemConfigService.getVPSConfig("mobile"));
            Map<String, Object> body = new HashMap<>();
            body.put("success", true);
            body.put("data", data);
            return ResponseEntity.ok(body);
        } catch (Exception e) {
            log.error("获取 IP 质量检测配置失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(e.getMessage());
        }
    }

    /**
     * 聚合返回安全管理页配置（Mac / 原生客户端加载表单用，对齐 /system/settings）
     */
    @GetMapping("/securitySettingsConfigs")
    public ResponseEntity<?> securitySettingsConfigs() {
        try {
            Map<String, Object> data = new HashMap<>();
            data.put("currentUsername", UserContext.getUsername());
            data.put("siteLogoName", systemConfigService.getSiteLogoName());
            data.put("github", systemConfigService.getGithubConfig());
            data.put("google", systemConfigService.getGoogleConfig());
            data.put("mfa", systemConfigService.getMfaConfig());
            data.put("turnstile", systemConfigService.getTurnstileConfig());
            data.put("channelNotifyEnabled", systemConfigService.getChannelNotifyEnabled());
            Map<String, Object> body = new HashMap<>();
            body.put("success", true);
            body.put("data", data);
            return ResponseEntity.ok(body);
        } catch (Exception e) {
            log.error("获取安全管理配置失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(e.getMessage());
        }
    }

    /**
    * ip质量检测的开关
    */
    @PostMapping("/updateIpCheckConfig")
    public ResponseEntity<?> updateIpCheckConfig(@RequestBody IpCheckConfigRequest request) {
        try {
            systemConfigService.updateIpCheckConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    /**
     * 更新 IP 纯净度数据源与 API Key 配置，保存后自动清空评分内存缓存
     */
    @PostMapping("/updateIpReputationConfig")
    public ResponseEntity<?> updateIpReputationConfig(@RequestBody IpReputationConfigRequest request) {
        try {
            systemConfigService.updateIpReputationConfig(request);
            ipReputationService.clearCache();
            Map<String, Object> body = new HashMap<>();
            body.put("success", true);
            body.put("message", "IP 纯净度数据源与 API Key 已保存并刷新缓存");
            body.put("data", systemConfigService.getIpReputationConfig());
            return ResponseEntity.ok(body);
        } catch (IllegalArgumentException e) {
            Map<String, Object> body = new HashMap<>();
            body.put("success", false);
            body.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(body);
        } catch (Exception e) {
            log.error("更新 IP 纯净度配置失败", e);
            Map<String, Object> body = new HashMap<>();
            body.put("success", false);
            body.put("message", "保存配置失败：" + e.getMessage());
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body(body);
        }
    }

    @PostMapping("/updateBarkConfig")
    public ResponseEntity<?> updateBarkConfig(@RequestBody BarkConfigRequest request) {
        try {
            systemConfigService.updateBarkConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/testBark")
    public ResponseEntity<Void> testBark() {
        try {
            systemConfigService.testBark("这是一条测试消息 - " + LocalDateTime.now());
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("发送Bark测试消息失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .build();
        }
    }

    /**
     * 聚合返回域名服务商密钥配置（Mac / 原生客户端加载表单用）
     */
    @GetMapping("/domainProviderConfigs")
    public ResponseEntity<?> domainProviderConfigs() {
        try {
            Map<String, Object> data = new HashMap<>();
            data.put("cloudflare", systemConfigService.getCloudflareConfig());
            data.put("edgeOne", systemConfigService.getEdgeOneConfig());
            Map<String, Object> body = new HashMap<>();
            body.put("success", true);
            body.put("data", data);
            return ResponseEntity.ok(body);
        } catch (Exception e) {
            log.error("获取域名服务商配置失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(e.getMessage());
        }
    }

    @PostMapping("/updateCloudflareConfig")
    public ResponseEntity<?> updateCloudflareConfig(@RequestBody CloudflareConfigRequest request) {
        try {
            systemConfigService.updateCloudflareConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("更新Cloudflare配置失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/testCloudflareConnection")
    public ResponseEntity<?> testCloudflareConnection(@RequestBody CloudflareConfigRequest request) {
        try {
            Map<String, Object> result = cloudflareService.testCloudflareConnection(request);
            return ResponseEntity.ok(result);
        } catch (Exception e) {
            log.error("测试Cloudflare连接失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/updateEdgeOneConfig")
    public ResponseEntity<?> updateEdgeOneConfig(@RequestBody EdgeOneConfigRequest request) {
        try {
            systemConfigService.updateEdgeOneConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("更新腾讯云EdgeOne配置失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/testEdgeOneConnection")
    public ResponseEntity<?> testEdgeOneConnection(@RequestBody EdgeOneConfigRequest request) {
        try {
            Map<String, Object> result = EdgeUtils.testEdgeOneConnection(request);
            return ResponseEntity.ok(result);
        } catch (Exception e) {
            log.error("测试腾讯云EdgeOne连接失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/updateMfaConfig")
    public ResponseEntity<?> updateMfaConfig(@RequestBody MfaConfigRequest request) {
        try {
            systemConfigService.updateMfaConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/regenerateMfaSecret")
    public ResponseEntity<?> regenerateMfaSecret() {
        try {
            systemConfigService.regenerateMfaSecret();
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @DeleteMapping("/deleteMfaConfig")
    public ResponseEntity<?> deleteMfaConfig() {
        try {
            systemConfigService.deleteMfaConfig();
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/updateFeishuConfig")
    public ResponseEntity<Void> updateFeishuConfig(@RequestBody FeishuConfigRequest request) {
        try {
            systemConfigService.updateFeishuConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("更新飞书配置失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .build();
        }
    }

    @PostMapping("/testFeishu")
    public ResponseEntity<Void> testFeishu() {
        try {
            systemConfigService.sendFeishuMessage("这是一条测试消息 - " + LocalDateTime.now());
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("发送飞书测试消息失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .build();
        }
    }

    @PostMapping("/updateProxyConfig")
    public ResponseEntity<?> updateProxyConfig(@RequestBody ProxyConfigRequest request) {
        try {
            systemConfigService.updateProxyConfig(request);
            // 代理变更后异步重启 Telegram 机器人，确保立即热加载最新代理选项
            CompletableFuture.runAsync(() -> telegramBotConfig.restartBot());
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("更新代理配置失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/testProxyConnection")
    public ResponseEntity<?> testProxyConnection(@RequestBody ProxyConfigRequest request) {
        try {
            boolean success = systemConfigService.testProxyConnection(request);
            Map<String, Object> response = new HashMap<>();
            response.put("success", success);
            response.put("message", success ? "代理连接测试成功" : "代理连接测试失败");
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            log.error("测试代理连接失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    /**
     * 生成新的API Token
     */
    @PostMapping("/generateApiToken")
    public ResponseEntity<?> generateApiToken(@RequestBody ApiTokenConfigRequest request) {
        try {
            ApiTokenResponse response = systemConfigService.updateApiTokenConfig(request);
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            log.error("生成API Token失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    /**
     * 获取Token状态信息
     */
    @GetMapping("/apiTokenStatus")
    public ResponseEntity<?> getApiTokenStatus() {
        try {
            Map<String, Object> status = systemConfigService.getApiTokenStatus();
            return ResponseEntity.ok(status);
        } catch (Exception e) {
            log.error("获取API Token状态失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    /**
     * 聚合返回 API Token 配置 + 状态（Mac / 原生客户端加载表单用）
     */
    @GetMapping("/apiTokenConfigs")
    public ResponseEntity<?> apiTokenConfigs() {
        try {
            Map<String, Object> data = new HashMap<>();
            data.put("config", systemConfigService.getApiTokenConfig());
            data.put("status", systemConfigService.getApiTokenStatus());
            Map<String, Object> body = new HashMap<>();
            body.put("success", true);
            body.put("data", data);
            return ResponseEntity.ok(body);
        } catch (Exception e) {
            log.error("获取 API Token 配置失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(e.getMessage());
        }
    }

    /**
     * 撤销API Token
     */
    @PostMapping("/revokeApiToken")
    public ResponseEntity<?> revokeApiToken() {
        try {
            systemConfigService.revokeApiToken();
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("撤销API Token失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    /**
     * 验证API Token
     */
    @PostMapping("/validateApiToken")
    public ResponseEntity<?> validateApiToken(@RequestBody Map<String, String> request) {
        try {
            String token = request.get("token");
            boolean isValid = systemConfigService.validateApiToken(token);

            Map<String, Object> response = new HashMap<>();
            response.put("valid", isValid);
            response.put("message", isValid ? "Token有效" : "Token无效或已过期");

            return ResponseEntity.ok(response);
        } catch (Exception e) {
            log.error("验证API Token失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/updateChannelNotifyConfig")
    public ResponseEntity<?> updateChannelNotifyConfig(@RequestBody Map<String, Boolean> request) {
        try {
            Boolean enabled = request.get("enabled");
            if (enabled == null) {
                return ResponseEntity.badRequest().body("enabled参数不能为空");
            }
            systemConfigService.updateChannelNotifyConfig(enabled);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("更新频道通知配置失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/updateTurnstileConfig")
    public ResponseEntity<?> updateTurnstileConfig(@RequestBody TurnstileConfigRequest request) {
        try {
            systemConfigService.updateTurnstileConfig(request);
            return ResponseEntity.ok().build();
        } catch (Exception e) {
            log.error("更新 Turnstile 配置失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }

    @PostMapping("/settings/logo")
    public ResponseEntity<?> updateLogoName(@RequestParam String logoName) {
        try {
            systemConfigService.updateSiteLogoName(logoName);
            Map<String, Object> response = new HashMap<>();
            response.put("code", 200);
            response.put("msg", "success");
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            log.error("更新Logo名称失败", e);
            return ResponseEntity.badRequest().body(e.getMessage());
        }
    }
}

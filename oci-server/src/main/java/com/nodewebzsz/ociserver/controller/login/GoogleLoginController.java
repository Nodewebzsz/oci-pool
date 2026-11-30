package com.nodewebzsz.ociserver.controller.login;

import com.nodewebzsz.dao.entity.LoginUser;
import com.nodewebzsz.ocicommon.enums.LoginTypeEnum;
import com.nodewebzsz.ociserver.config.AuthSessionHelper;
import com.nodewebzsz.ociserver.config.task.VersionCheckTask;
import com.nodewebzsz.ociserver.controller.BaseController;
import com.nodewebzsz.ociserver.pojo.request.GoogleConfig;
import com.nodewebzsz.ociserver.pojo.request.GoogleUser;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import com.nodewebzsz.ociserver.service.login.LoginUserService;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import cn.dev33.satoken.stp.StpUtil;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Controller;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseBody;
import org.springframework.web.client.RestTemplate;

import javax.annotation.Resource;
import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;
import java.io.IOException;

import static com.nodewebzsz.ociserver.utils.DesktopUtils.isMobileRequest;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * @version 1.0.0
 * @ClassName GoogleLoginController
 * @Description TODO
 * @Author nodewebzsz
 * @Date 2026-01-19 13:30
 */
@Controller
@Slf4j
public class GoogleLoginController extends BaseController {

    @Resource
    private SystemConfigService systemConfigService;

    @Resource
    VersionCheckTask versionCheckTask;

    @Resource
    RestTemplate restTemplate;

    @Resource
    LoginUserService loginUserService;

    private static final int MAX_STATE_CACHE_SIZE = 1024;
    private static final long STATE_TTL_MS = 5 * 60 * 1000L;
    private static final Map<String, StateInfo> STATE_CACHE = new ConcurrentHashMap<>();

    private final SecureRandom secureRandom = new SecureRandom();

    static final class StateInfo {
        final long expireTime;
        final boolean rememberMe;

        StateInfo(long expireTime, boolean rememberMe) {
            this.expireTime = expireTime;
            this.rememberMe = rememberMe;
        }
    }

    private static boolean parseRememberMe(String value) {
        if (StringUtils.isBlank(value)) {
            return false;
        }
        String v = value.trim().toLowerCase();
        return "on".equals(v) || "true".equals(v) || "1".equals(v) || "yes".equals(v);
    }

    String issueState(boolean rememberMe) {
        cleanExpiredStates();
        if (STATE_CACHE.size() >= MAX_STATE_CACHE_SIZE) {
            STATE_CACHE.clear();
        }
        byte[] bytes = new byte[32];
        secureRandom.nextBytes(bytes);
        String state = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
        STATE_CACHE.put(state, new StateInfo(System.currentTimeMillis() + STATE_TTL_MS, rememberMe));
        return state;
    }

    /**
     * 原子消费 OAuth state，防止并发重放同一回调请求
     */
    StateInfo consumeState(String state) {
        if (StringUtils.isBlank(state)) {
            return null;
        }
        StateInfo stateInfo = STATE_CACHE.remove(state);
        if (stateInfo == null || System.currentTimeMillis() > stateInfo.expireTime) {
            return null;
        }
        return stateInfo;
    }

    /**
     * 获取 Google 登录授权 URL
     */
    @GetMapping("/api/google/login/url")
    @ResponseBody
    public ResponseEntity<String> getGoogleLoginUrl(@RequestParam(name = "remember-me",required = false) String rememberMe) {
        try {
            GoogleConfig config = systemConfigService.getGoogleConfig();
            if (!config.isEnabled()) {
                return ResponseEntity.badRequest().body("Google Sign-in is not enabled.");
            }

            boolean isRememberMe = parseRememberMe(rememberMe);
            String state = issueState(isRememberMe);
            String url = String.format(
                    "https://accounts.google.com/o/oauth2/v2/auth?client_id=%s&redirect_uri=%s&response_type=code&scope=openid%%20email%%20profile&state=%s",
                    config.getClientId(),
                    URLEncoder.encode(config.getRedirectUri(), StandardCharsets.UTF_8.name()),
                    URLEncoder.encode(state, StandardCharsets.UTF_8.name())
            );
            versionCheckTask.checkVersion();
            return ResponseEntity.ok(url);
        } catch (Exception e) {
            log.error("获取Google登录URL失败", e);
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body("获取Google登录URL失败: " + e.getMessage());
        }
    }

    /**
     * Google 登录回调处理
     */
    @GetMapping("/api/google/callback")
    public void googleCallback(@RequestParam String code,
                               @RequestParam String state,
                               HttpServletRequest request,
                               HttpServletResponse response) throws IOException {
        try {
            log.info("Receiving Google callback. Code len: {}", code.length());
            StateInfo stateInfo = consumeState(state);
            if (stateInfo == null) {
                log.warn("非法登录请求：Google OAuth State 无效、已过期或已被消费");
                throw new RuntimeException("Invalid request or the page has expired. Please refresh and try again.");
            }
            GoogleConfig config = systemConfigService.getGoogleConfig();
            if (!config.isEnabled()) {
                throw new RuntimeException("Google Sign-in is not enabled.");
            }
            String accessToken = getGoogleAccessToken(code, config);
            GoogleUser googleUser = getGoogleUserInfo(accessToken);

            String allowedEmail = config.getEmail();
            if (StringUtils.isBlank(allowedEmail)) {
                throw new RuntimeException("Access denied: No administrator email has been configured for login.");
            }
            if (!allowedEmail.equalsIgnoreCase(googleUser.getEmail())) {
                log.warn("非授权 Google 账号尝试登录: {}", googleUser.getEmail());
                throw new RuntimeException("your email " + googleUser.getEmail() + " Unauthorized access to this system");
            }

            String usernamePrefix = googleUser.getName() != null ? googleUser.getName() : googleUser.getEmail().split("@")[0];
            LoginUser localUser = loginUserService.registerThirdPartyUser(
                    googleUser.getEmail(),
                    usernamePrefix,
                    LoginTypeEnum.GOOGLE
            );

            AuthSessionHelper.login(localUser.getUsername(), stateInfo.rememberMe);
            log.info("Google login success, user={}, rememberMe={}", localUser.getUsername(), stateInfo.rememberMe);

            String redirectUrl = isMobileRequest(request) ? "/m/tenants" : "/index";
            response.sendRedirect(redirectUrl);

        } catch (Exception e) {
            log.error("Google Login Fail", e);
            String loginUrl = isMobileRequest(request) ? "/m/login" : "/login";
            response.sendRedirect(loginUrl + "?error=" + URLEncoder.encode(e.getMessage(), StandardCharsets.UTF_8.name()));
        }
    }

    private void cleanExpiredStates() {
        long now = System.currentTimeMillis();
        STATE_CACHE.entrySet().removeIf(entry -> now > entry.getValue().expireTime);
    }

    /**
     * 换取 Access Token
     */
    private String getGoogleAccessToken(String code, GoogleConfig config) {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_FORM_URLENCODED);
        MultiValueMap<String, String> map = new LinkedMultiValueMap<>();
        map.add("client_id", config.getClientId());
        map.add("client_secret", config.getClientSecret());
        map.add("code", code);
        map.add("grant_type", "authorization_code");
        map.add("redirect_uri", config.getRedirectUri());

        HttpEntity<MultiValueMap<String, String>> request = new HttpEntity<>(map, headers);
        try {
            ResponseEntity<Map> response = restTemplate.postForEntity(
                    "https://oauth2.googleapis.com/token",
                    request,
                    Map.class
            );
            Map body = response.getBody();
            if (body != null && body.containsKey("access_token")) {
                return (String) body.get("access_token");
            } else {
                throw new RuntimeException("Failed to obtain Google Access Token.");
            }
        } catch (Exception e) {
            log.error("Google Token 交换失败", e);
            throw new RuntimeException("Google authorization failed. Please check your Client Secret or callback URL configuration.");
        }
    }

    /**
     * 获取用户信息
     */
    private GoogleUser getGoogleUserInfo(String accessToken) {
        HttpHeaders headers = new HttpHeaders();
        headers.setBearerAuth(accessToken);
        HttpEntity<String> request = new HttpEntity<>(headers);
        try {
            ResponseEntity<GoogleUser> response = restTemplate.exchange(
                    "https://www.googleapis.com/oauth2/v3/userinfo",
                    HttpMethod.GET,
                    request,
                    GoogleUser.class
            );
            return response.getBody();
        } catch (Exception e) {
            log.error("获取 Google 用户信息失败", e);
            throw new RuntimeException("获取用户信息失败");
        }
    }

    /**
     * 创建 Spring Security 认证对象
     */
    /*private Authentication createAuthentication(GoogleUser googleUser) {
        List<GrantedAuthority> authorities = Collections.singletonList(
                new SimpleGrantedAuthority("ROLE_USER")
        );
        return new UsernamePasswordAuthenticationToken(
                googleUser.getName() != null ? googleUser.getName() : googleUser.getEmail(),
                "",
                authorities
        );
    }*/

}

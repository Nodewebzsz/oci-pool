package com.nodewebzsz.ociserver.config.security;

import lombok.extern.slf4j.Slf4j;
import org.apache.catalina.connector.Request;
import org.apache.catalina.connector.Response;
import org.apache.catalina.valves.ValveBase;
import org.apache.coyote.ActionCode;

import javax.servlet.ServletException;
import java.io.IOException;

/**
 * Tomcat 入口层隐身 IP 白名单阀门：
 * - 在请求进入 Servlet / Filter / WebSocket 之前基于可信 ClientIpResolver 校验来源 IP
 * - 非白名单来源直接通过 Coyote ActionCode.CLOSE_NOW 静默断连，不输出任何 HTTP 状态页或应用指纹
 */
@Slf4j
public class IpWhitelistStealthValve extends ValveBase {

    private final IpWhitelistService whitelistService;
    private final ClientIpResolver clientIpResolver;

    public IpWhitelistStealthValve(IpWhitelistService whitelistService, ClientIpResolver clientIpResolver) {
        super(true);
        this.whitelistService = whitelistService;
        this.clientIpResolver = clientIpResolver;
    }

    @Override
    public void invoke(Request request, Response response) throws IOException, ServletException {
        if (!whitelistService.isEnabled()) {
            getNext().invoke(request, response);
            return;
        }

        String clientIp = clientIpResolver.resolve(request);
        if (whitelistService.isRequestAllowed(clientIp)) {
            getNext().invoke(request, response);
            return;
        }

        whitelistService.recordBlocked(clientIp, request.getMethod(), request.getRequestURI());
        log.debug("隐身 IP 白名单已静默拦截请求: ip={}, method={}, uri={}",
                clientIp, request.getMethod(), request.getRequestURI());

        closeConnectionStealthily(request, response);
    }

    void closeConnectionStealthily(Request request, Response response) {
        try {
            if (request != null && request.getCoyoteRequest() != null) {
                request.getCoyoteRequest().action(ActionCode.CLOSE_NOW, null);
                return;
            }
        } catch (Exception e) {
            log.debug("Coyote CLOSE_NOW 执行失败，回退静默结束响应: {}", e.getMessage());
        }
        if (response != null) {
            response.setHeader("Connection", "close");
            response.setStatus(444);
        }
    }
}

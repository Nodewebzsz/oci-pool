package com.nodewebzsz.ociserver.config.context;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ociserver.controller.TenantController;
import org.springframework.web.context.request.RequestAttributes;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.method.HandlerMethod;

import java.util.Objects;

/** Passes the quota authorization lookup to its controller within the same HTTP request. */
public final class QuotaRequestTenant {
    private static final String ATTRIBUTE = QuotaRequestTenant.class.getName() + ".authorizedTenant";

    private QuotaRequestTenant() {
    }

    public static boolean isQuotaHandler(Object handler) {
        if (!(handler instanceof HandlerMethod)) {
            return false;
        }
        HandlerMethod method = (HandlerMethod) handler;
        return isQuotaMethod(method.getBeanType(), method.getMethod().getName());
    }

    public static boolean isQuotaMethod(Class<?> type, String methodName) {
        return TenantController.class.isAssignableFrom(type) && ("getTenantQuota".equals(methodName)
                || "getTenantAlwaysFreeSummary".equals(methodName));
    }

    public static void setAuthorizedTenant(Tenant tenant) {
        RequestAttributes attributes = RequestContextHolder.getRequestAttributes();
        if (attributes != null) {
            attributes.setAttribute(ATTRIBUTE, tenant, RequestAttributes.SCOPE_REQUEST);
        }
    }

    public static Tenant getAuthorizedTenant(Long tenantId) {
        RequestAttributes attributes = RequestContextHolder.getRequestAttributes();
        if (attributes == null) {
            return null;
        }
        Tenant tenant = (Tenant) attributes.getAttribute(ATTRIBUTE, RequestAttributes.SCOPE_REQUEST);
        return tenant != null && Objects.equals(tenant.getId(), tenantId) ? tenant : null;
    }
}

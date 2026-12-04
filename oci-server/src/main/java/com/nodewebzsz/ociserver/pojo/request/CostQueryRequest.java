package com.nodewebzsz.ociserver.pojo.request;

import lombok.Data;

/**
 * @version 1.0.0
 * @ClassName CostQueryRequest
 * @Description TODO
 * @Author nodewebzsz
 * @Date 2025-11-30 10:09
 */
@Data
public class CostQueryRequest {

    private String tenantId;

    private String startDate;  // 开始日期
    private String endDate;    // 结束日期
    /** 是否绕过 L2 缓存强制刷新每日花费 */
    private Boolean refresh;
}

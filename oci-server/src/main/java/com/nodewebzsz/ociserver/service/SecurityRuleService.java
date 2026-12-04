package com.nodewebzsz.ociserver.service;

import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.ociserver.pojo.request.SecurityRuleDTO;
import com.nodewebzsz.ocicommon.param.ApiResponse;

import java.util.List;

public interface SecurityRuleService {

    /**
     * 获取规则列表
     * @param tenantId
     * @param type
     * @return
     */
    public List<SecurityRuleDTO> getSecurityRules(String tenantId, String type);

    default List<SecurityRuleDTO> getSecurityRules(String tenantId, String type, boolean refresh) {
        return getSecurityRules(tenantId, type);
    }


    /**
     * 添加规则
     * @param ruleDTO
     * @return
     */
    public SecurityRuleDTO addSecurityRule(SecurityRuleDTO ruleDTO);


    /**
     * 删除规则
     * @param
     * @return
     */
    public void deleteSecurityRule(String id);

    /**
    * 批量开启icmp协议
    */
    ApiResponse batchAllSecurityRule(String protocol);

    /**
    * @Description: 检查并开启所有相关协议
    * @Param: [com.nodewebzsz.ociserver.domain.Tenant]
    * @return: com.nodewebzsz.ociserver.response.ApiResponse
    * @Author nodewebzsz
    * @Date: 5/3/25 11:09 AM
    */
    ApiResponse checkAndEnableRule(Tenant tenant);

    ApiResponse singleSecurityAllRule(Tenant tenant);
    ApiResponse singleIpv6Rule(Tenant tenant);


    public void addSecurityBaseRule(Tenant tenant, SecurityRuleDTO ruleDTO);

    /**
    * 开启所有协议
    */
    ApiResponse enableAllForAllTenants();

}

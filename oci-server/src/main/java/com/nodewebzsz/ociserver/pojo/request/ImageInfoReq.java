package com.nodewebzsz.ociserver.pojo.request;

import com.nodewebzsz.dao.entity.Tenant;
import lombok.Data;

import javax.validation.constraints.NotBlank;

/**
 * @version 1.0.0
 * @ClassName ImageInfoReq
 * @Description TODO
 * @Author nodewebzsz
 * @Date 2025-10-29 09:28
 */
@Data
public class ImageInfoReq {
    //租户id,实例类型
    @NotBlank(message = "租户id不能为空")
    String tenantId;
    @NotBlank(message = "实例类型不能为空")
    String shapeType;
    /** 是否绕过缓存强制刷新官方系统镜像列表 */
    Boolean refresh;
}

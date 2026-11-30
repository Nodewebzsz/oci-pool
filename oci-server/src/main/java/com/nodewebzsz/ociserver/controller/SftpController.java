package com.nodewebzsz.ociserver.controller;

import com.nodewebzsz.ocicommon.param.ApiResponse;
import com.jcraft.jsch.ChannelSftp;
import com.jcraft.jsch.JSch;
import com.jcraft.jsch.Session;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Controller;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import javax.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.net.URLEncoder;
import java.util.Map;
import java.util.Properties;

@Slf4j
@Controller
@RequestMapping("/oci/sftp")
public class SftpController extends BaseController {

    @PostMapping("/upload")
    @ResponseBody
    public ApiResponse upload(
            @RequestParam("host") String host,
            @RequestParam("port") int port,
            @RequestParam("username") String username,
            @RequestParam("password") String password,
            @RequestParam("remotePath") String remotePath,
            @RequestParam("file") MultipartFile file) {

        if (file.isEmpty()) {
            return ApiResponse.error("文件不能为空");
        }

        final String remoteFilePath;
        try {
            remoteFilePath = resolveRemoteUploadPath(remotePath, file.getOriginalFilename());
        } catch (IllegalArgumentException e) {
            return ApiResponse.error(e.getMessage());
        }

        Session session = null;
        ChannelSftp channel = null;
        try {
            session = createSession(host, port, username, password);
            channel = (ChannelSftp) session.openChannel("sftp");
            channel.connect(5000);

            channel.put(file.getInputStream(), remoteFilePath);
            return ApiResponse.success("上传成功: " + remoteFilePath);
        } catch (Exception e) {
            log.warn("SFTP upload failed: {}", e.getMessage());
            return ApiResponse.error("上传失败: " + e.getMessage());
        } finally {
            disconnectSilently(channel, session);
        }
    }

    @PostMapping(value = "/download", produces = MediaType.APPLICATION_OCTET_STREAM_VALUE)
    public void download(@RequestBody Map<String, Object> req, HttpServletResponse response) throws IOException {
        String host = (String) req.get("host");
        int port = req.get("port") instanceof Integer ? (Integer) req.get("port") : Integer.parseInt(req.get("port").toString());
        String username = (String) req.get("username");
        String password = (String) req.get("password");
        String remotePath = (String) req.get("remotePath");

        Session session = null;
        ChannelSftp channel = null;
        try {
            session = createSession(host, port, username, password);
            channel = (ChannelSftp) session.openChannel("sftp");
            channel.connect(5000);

            String filename = sanitizeDownloadFilename(remotePath);

            String encodedName = URLEncoder.encode(filename, "UTF-8").replace("+", "%20");
            response.setContentType("application/octet-stream");
            response.setHeader("Content-Disposition", "attachment; filename*=UTF-8''" + encodedName);

            channel.get(remotePath, response.getOutputStream());
            response.getOutputStream().flush();
        } catch (Exception e) {
            log.warn("SFTP download failed: {}", e.getMessage());
            response.sendError(HttpServletResponse.SC_INTERNAL_SERVER_ERROR, "下载失败: " + e.getMessage());
        } finally {
            disconnectSilently(channel, session);
        }
    }

    /**
     * 安全拼接 SFTP 上传目标路径，禁止文件名包含路径分隔符、相对路径段（..）或控制字符
     */
    static String resolveRemoteUploadPath(String remotePath, String originalFilename) {
        if (remotePath == null || remotePath.trim().isEmpty()) {
            throw new IllegalArgumentException("远端路径不能为空");
        }
        if (containsControlChar(remotePath)) {
            throw new IllegalArgumentException("远端路径包含非法控制字符");
        }
        if (!remotePath.endsWith("/")) {
            return remotePath;
        }
        if (originalFilename == null || originalFilename.trim().isEmpty()) {
            throw new IllegalArgumentException("上传文件名不能为空");
        }
        if (containsControlChar(originalFilename)) {
            throw new IllegalArgumentException("上传文件名包含非法控制字符");
        }
        // 如果客户端传入了路径分隔符或相对目录穿越段，直接拒绝，防止越权写入其他远端目录
        if (originalFilename.contains("/") || originalFilename.contains("\\")
                || ".".equals(originalFilename.trim()) || "..".equals(originalFilename.trim())
                || originalFilename.contains("..")) {
            throw new IllegalArgumentException("非法上传文件名，禁止包含路径穿越字符");
        }
        return remotePath + originalFilename.trim();
    }

    static String sanitizeDownloadFilename(String remotePath) {
        if (remotePath == null || remotePath.trim().isEmpty() || containsControlChar(remotePath)) {
            throw new IllegalArgumentException("非法下载路径");
        }
        int idx = Math.max(remotePath.lastIndexOf('/'), remotePath.lastIndexOf('\\'));
        String candidate = idx >= 0 ? remotePath.substring(idx + 1) : remotePath;
        candidate = candidate.replaceAll("[\\r\\n\\u0000]", "").trim();
        if (candidate.isEmpty() || ".".equals(candidate) || "..".equals(candidate)) {
            return "download";
        }
        return candidate;
    }

    private static boolean containsControlChar(String s) {
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c < 0x20 || c == 0x7F) {
                return true;
            }
        }
        return false;
    }

    private Session createSession(String host, int port, String username, String password) throws Exception {
        JSch jsch = new JSch();
        Session session = jsch.getSession(username, host, port);
        session.setPassword(password);
        Properties config = new Properties();
        config.put("StrictHostKeyChecking", "no");
        session.setConfig(config);
        session.connect(15000);
        return session;
    }

    private void disconnectSilently(ChannelSftp channel, Session session) {
        try { if (channel != null) channel.disconnect(); } catch (Exception ignored) {}
        try { if (session != null) session.disconnect(); } catch (Exception ignored) {}
    }
}

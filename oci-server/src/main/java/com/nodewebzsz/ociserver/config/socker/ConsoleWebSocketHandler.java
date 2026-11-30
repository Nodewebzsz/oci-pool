package com.nodewebzsz.ociserver.config.socker;

import com.nodewebzsz.dao.entity.ConsoleConnection;
import com.nodewebzsz.dao.entity.InstanceDetails;
import com.nodewebzsz.dao.entity.Tenant;
import com.nodewebzsz.dao.repository.ConsoleConnectionRepository;
import com.nodewebzsz.dao.repository.TenantRepository;
import com.nodewebzsz.ociserver.config.socket.PanelWebSocketHandshake;
import com.nodewebzsz.ociserver.config.socket.VncRelayWebSocketConfig;
import com.nodewebzsz.ociserver.config.socket.VncSessions;
import com.nodewebzsz.ociserver.config.socket.WebSocketSessionGuard;
import com.nodewebzsz.ociserver.config.socket.WebsockifyConfig;
import com.nodewebzsz.ociserver.service.oracle.OciNetBootService;
import com.nodewebzsz.ociserver.service.oracle.OracleInstanceService;
import com.nodewebzsz.ociserver.service.permissions.OciPermissions;
import com.nodewebzsz.ociserver.utils.oracle.OciConsoleUtils;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.jcraft.jsch.Session;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.TextWebSocketHandler;

import javax.annotation.PostConstruct;
import javax.annotation.PreDestroy;
import javax.annotation.Resource;
import java.io.BufferedReader;
import java.io.File;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.attribute.PosixFilePermission;
import java.util.Arrays;
import java.util.List;
import java.util.stream.Collectors;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

import static com.nodewebzsz.ociserver.service.oracle.OciNetBootService.ROOT_PASSWORD;

@Slf4j
@Component("consoleWebSocketHandler")
@Qualifier("consoleWebSocketHandler")
public class ConsoleWebSocketHandler extends TextWebSocketHandler {

    @Value("${baseFile.filePath}")
    private String baseFilePath;

    @Resource
    private TenantRepository tenantRepository;

    @Resource
    private OracleInstanceService oracleInstanceService;

    @Resource
    private WebsockifyConfig websockifyService;

    @Resource
    private VncSessions vncSessions;

    @Resource
    private ConsoleConnectionRepository consoleConnectionRepository;

    @Resource
    private OciNetBootService ociNetBootService;

    @Autowired(required = false)
    private WebSocketSessionGuard sessionGuard;

    private final Map<String, Session> sshSessions = new ConcurrentHashMap<>();
    private final Map<String, OutputStream> outputStreams = new ConcurrentHashMap<>();
    private final Map<String, String> connectionIds = new ConcurrentHashMap<>();
    private final ObjectMapper objectMapper = new ObjectMapper();
    private final Map<String, Object> sessionLocks = new ConcurrentHashMap<>();
    private final Map<String, SshTunnelProcess> sshTunnelProcesses = new ConcurrentHashMap<>();
    private final Map<String, Thread> netbootThreads = new ConcurrentHashMap<>();

    private static class SshTunnelProcess {
        final Process process;
        final Thread stdoutReader;
        final Thread stderrReader;
        final int port;

        SshTunnelProcess(Process process, Thread stdoutReader, Thread stderrReader, int port) {
            this.process = process;
            this.stdoutReader = stdoutReader;
            this.stderrReader = stderrReader;
            this.port = port;
        }

        void destroy() {
            if (stdoutReader != null) stdoutReader.interrupt();
            if (stderrReader != null) stderrReader.interrupt();
            if (process != null) process.destroyForcibly();
        }
    }

    @PostConstruct
    private void initializeBasePath() {
        if (baseFilePath != null) {
            try {
                File baseFile = new File(baseFilePath);
                String canonicalPath = baseFile.getCanonicalPath();
                if (!canonicalPath.endsWith("/")) {
                    canonicalPath += "/";
                }

                log.debug("baseFilePath 格式化: {} -> {}", baseFilePath, canonicalPath);
                this.baseFilePath = canonicalPath;
            } catch (IOException e) {
                log.error("格式化 baseFilePath 失败", e);
            }
        }
    }

    @Override
    public void afterConnectionEstablished(WebSocketSession session) {
        if (sessionGuard != null && !sessionGuard.registerAndVerify(session)) {
            return;
        }
        log.info("New Console WebSocket connection established: {}", session.getId());
        sessionLocks.put(session.getId(), new Object());
        vncSessions.open(session.getId(), PanelWebSocketHandshake.sessionToken(session),
                () -> session.isOpen() && PanelWebSocketHandshake.isSessionValid(session),
                () -> closeExpiredSession(session));
        if (!PanelWebSocketHandshake.isSessionValid(session)) {
            closeExpiredSession(session);
        }
    }

    @Override
    protected void handleTextMessage(WebSocketSession session, TextMessage message) throws Exception {
        if ((sessionGuard != null && !sessionGuard.verifyActive(session))
                || !PanelWebSocketHandshake.isSessionValid(session)) {
            closeExpiredSession(session);
            return;
        }
        Map<String, Object> request = objectMapper.readValue(message.getPayload(), Map.class);
        String type = (String) request.get("type");

        switch (type) {
            case "create_connection":
                cleanupVnc(session.getId());
                handleCreateAndConnect(session, (Map<String, Object>) request.get("data"));
                break;
            case "refresh_vnc":
                sendVncReadyMessage(session, null);
                break;
            case "input":
                handleUserInput(session, (String) request.get("data"));
                break;
            case "disconnect":
                handleDisconnect(session);
                break;
            case "heartbeat":
                // 响应心跳
                Map<String, Object> heartbeatResponse = new HashMap<>();
                heartbeatResponse.put("type", "heartbeat_response");
                heartbeatResponse.put("timestamp", System.currentTimeMillis());
                sendResponse(session, heartbeatResponse);
                break;
            case "heartbeat_response":
                // 客户端心跳响应，只记录日志
                log.debug("收到客户端心跳响应");
                break;
            case "ping":
                // 保活ping，发送pong响应
                Map<String, Object> pongResponse = new HashMap<>();
                pongResponse.put("type", "pong");
                pongResponse.put("timestamp", System.currentTimeMillis());
                sendResponse(session, pongResponse);
                break;
            case "auto_netboot":
                handleAutoNetBoot(session, (Map<String, Object>) request.get("data"));
                break;
            default:
                log.warn("Unknown message type: {}", type);
        }
    }

    /**
     * 处理创建控制台连接请求
     */
    private void handleCreateAndConnect(WebSocketSession webSocketSession, Map<String, Object> data) {
        try {
            String instanceDetailsId = (String) data.get("instanceId");
            Long tenantId = Long.valueOf(data.get("tenantId").toString());
            String displayName = (String) data.get("displayName");

            // 1. 获取实例和租户信息（强校验实例归属与 OCI 租户类型）
            InstanceDetails instanceDetails = oracleInstanceService.getInstanceById(Long.valueOf(instanceDetailsId));
            if (instanceDetails == null || instanceDetails.getCloudType() != 1
                    || (instanceDetails.getTenantId() > 0 && instanceDetails.getTenantId() != tenantId.longValue())
                    || instanceDetails.getInstanceId() == null
                    || !instanceDetails.getInstanceId().startsWith("ocid1.instance.")) {
                sendError(webSocketSession, "实例与 OCI 租户信息不匹配");
                return;
            }
            String instanceId = instanceDetails.getInstanceId();
            Long effectiveTenantId = instanceDetails.getTenantId() > 0 ? instanceDetails.getTenantId() : tenantId;
            Optional<Tenant> tenantOpt = tenantRepository.findById(effectiveTenantId);

            if (!tenantOpt.isPresent()) {
                sendError(webSocketSession, "未找到租户信息");
                return;
            }

            Tenant tenant = tenantOpt.get();
            if (tenant.getCloudType() != 1) {
                sendError(webSocketSession, "当前租户不是 OCI 账号");
                return;
            }
            OciPermissions.require(tenant, "INSTANCE_REINSTALL");

            // 2. 获取或创建控制台连接
            sendMessage(webSocketSession, "🔍 检查控制台连接...\r\n");
            //ConsoleConnection connection = getOrCreateConsoleConnection(tenant, instanceId, tenantId, displayName);
            ConsoleConnection connection = createNewConsoleConnection(tenant, instanceId, effectiveTenantId, displayName);

            // 3. 保存连接信息到会话
            connectionIds.put(webSocketSession.getId(), connection.getConnectionId());

            sendMessage(webSocketSession, "控制台连接就绪: " + connection.getConnectionId() + "\r\n");
            sendMessage(webSocketSession, "密钥文件: " + connection.getPrivateKeyPath() + "\r\n");

            // 4. 获取连接字符串并建立VNC连接
            sendMessage(webSocketSession, "获取连接字符串...\r\n");
            String connectionString = OciConsoleUtils.getConsoleConnectionString(tenant, connection.getConnectionId());

            if (connectionString != null) {
                establishVncConnectionWithStoredKey(webSocketSession, connectionString, connection.getPrivateKeyPath());
            } else {
                sendError(webSocketSession, "控制台连接尚未激活，请稍后重试");
            }

        } catch (Exception e) {
            log.error("Create and connect error", e);
            sendError(webSocketSession, "创建连接失败: " + e.getMessage());
        }
    }

    /**
     * 获取或创建连接信息 - 数据库版本
     */
    private ConsoleConnection getOrCreateConsoleConnection(Tenant tenant, String instanceId, Long tenantId, String displayName) {
        try {
            // 1. 先查询数据库中是否有记录
            Optional<ConsoleConnection> existingOpt = consoleConnectionRepository.findByInstanceIdAndTenantId(instanceId, tenantId);

            if (existingOpt.isPresent()) {
                ConsoleConnection existing = existingOpt.get();

                // 2. 验证Oracle控制台连接是否还存在
                if (OciConsoleUtils.validateConsoleConnection(tenant, existing.getConnectionId())) {
                    log.info("使用现有的控制台连接: {}", existing.getConnectionId());

                    // 验证密钥文件是否还存在
                    File keyFile = new File(existing.getPrivateKeyPath());
                    if (keyFile.exists() && keyFile.canRead()) {
                        return existing;
                    } else {
                        log.warn("密钥文件丢失，重新创建连接");
                        consoleConnectionRepository.delete(existing);
                    }
                } else {
                    log.warn("Oracle控制台连接已失效，重新创建");
                    cleanupOldConnection(existing);
                }
            }

            // 3. 创建新的连接
            return createNewConsoleConnection(tenant, instanceId, tenantId, displayName);

        } catch (Exception e) {
            log.error("获取或创建控制台连接失败", e);
            throw new RuntimeException("获取控制台连接失败: " + e.getMessage(), e);
        }
    }

    /**
     * 创建新的控制台连接 - 数据库版本
     */
    private ConsoleConnection createNewConsoleConnection(Tenant tenant, String instanceId, Long tenantId, String displayName) {
        try {
            log.info("创建新的控制台连接...");

            // 1. 创建密钥存储目录
            String keyDir = createKeyDirectory(instanceId);
            log.info("密钥存储目录: {}", keyDir);

            // 2. 调用OCI API创建控制台连接（自动生成密钥）
            OciConsoleUtils.ConsoleConnectionResult result =
                    OciConsoleUtils.createConsoleConnectionWithAutoKey(tenant, instanceId, displayName);

            if (result == null || result.getKeyPair() == null) {
                throw new RuntimeException("创建控制台连接或生成密钥失败");
            }

            log.info("控制台连接创建成功，ID: {}", result.getConnectionId());

            // 3. 验证密钥内容
            String privateKeyContent = result.getKeyPair().getPrivateKey();
            if (privateKeyContent == null || privateKeyContent.trim().isEmpty()) {
                throw new RuntimeException("私钥内容为空");
            }

            // 4. 保存私钥文件
            String privateKeyPath = savePrivateKey(keyDir, instanceId, privateKeyContent);
            log.info("私钥文件已保存: {}", privateKeyPath);

            // 5. 验证文件保存成功
            File keyFile = new File(privateKeyPath);
            if (!keyFile.exists() || !keyFile.canRead()) {
                throw new RuntimeException("私钥文件保存失败或无法读取: " + privateKeyPath);
            }

            // 6. 保存到数据库
            ConsoleConnection connection = ConsoleConnection.builder()
                    .instanceId(instanceId)
                    .tenantId(tenantId)
                    .connectionId(result.getConnectionId())
                    .privateKeyPath(privateKeyPath)
                    .build();

            ConsoleConnection savedConnection = consoleConnectionRepository.save(connection);
            log.info("控制台连接已保存到数据库，连接ID: {}", savedConnection.getConnectionId());

            return savedConnection;

        } catch (Exception e) {
            log.error("创建控制台连接失败", e);
            throw new RuntimeException("创建控制台连接失败: " + e.getMessage(), e);
        }
    }

    /**
     * 清理旧的连接信息
     */
    private void cleanupOldConnection(ConsoleConnection connection) {
        try {
            // 1. 删除密钥文件
            if (connection.getPrivateKeyPath() != null) {
                File keyFile = new File(connection.getPrivateKeyPath());
                if (keyFile.exists() && keyFile.delete()) {
                    log.info("已删除旧密钥文件: {}", connection.getPrivateKeyPath());
                }
            }

            // 2. 删除数据库记录
            consoleConnectionRepository.delete(connection);
            log.info("已删除数据库记录: {}", connection.getConnectionId());

        } catch (Exception e) {
            log.error("清理旧连接信息失败", e);
        }
    }

    /**
     * 创建密钥存储目录
     */
    private String createKeyDirectory(String instanceId) {
        try {
            Path keyDirPath = Paths.get(baseFilePath, "console-keys", instanceId);

            log.info("创建密钥目录: {}", keyDirPath);

            // 确保目录存在
            if (!Files.exists(keyDirPath)) {
                Files.createDirectories(keyDirPath);
            }

            // 获取规范化的绝对路径
            File keyDirFile = keyDirPath.toFile();
            String absolutePath = keyDirFile.getAbsolutePath();

            // 验证目录
            if (!keyDirFile.exists() || !keyDirFile.isDirectory() || !keyDirFile.canWrite()) {
                throw new RuntimeException("密钥目录创建失败或无写入权限: " + absolutePath);
            }

            log.info("密钥目录创建成功: {}", absolutePath);
            return absolutePath;

        } catch (Exception e) {
            log.error("创建密钥目录失败", e);
            throw new RuntimeException("创建密钥目录失败: " + e.getMessage(), e);
        }
    }

    /**
     * 保存私钥文件 - 增强版
     */
    private String savePrivateKey(String keyDir, String instanceId, String privateKey) {
        if (privateKey == null || privateKey.trim().isEmpty()) {
            throw new RuntimeException("私钥内容为空，无法保存");
        }

        try {
            Path keyFilePath = Files.createTempFile(Paths.get(keyDir), "console-key-" + instanceId + "-", ".pem");

            log.info("正在保存私钥到: {}", keyFilePath);

            // 保存文件
            Files.write(keyFilePath, privateKey.getBytes());

            // 获取文件对象并验证
            File keyFile = keyFilePath.toFile();
            if (!keyFile.exists() || keyFile.length() == 0) {
                throw new RuntimeException("文件创建失败或内容为空: " + keyFilePath);
            }

            // 设置权限
            setSecureFilePermissions(keyFile);

            // 返回绝对路径
            String absolutePath = keyFile.getAbsolutePath();
            log.info("私钥文件保存成功: {}, 大小: {} 字节", absolutePath, keyFile.length());

            return absolutePath;

        } catch (IOException e) {
            log.error("保存私钥文件失败", e);
            throw new RuntimeException("保存私钥文件失败: " + e.getMessage(), e);
        }
    }

    /**
     * 使用存储的密钥建立VNC连接
     */
    private void establishVncConnectionWithStoredKey(WebSocketSession webSocketSession,
                                                     String connectionString,
                                                     String privateKeyPath) {
        try {
            sendMessage(webSocketSession, "正在解析VNC连接字符串...\r\n");

            // 验证密钥文件
            File keyFile = new File(privateKeyPath);
            if (!keyFile.exists() || !keyFile.canRead()) {
                sendError(webSocketSession, "密钥文件不存在或无法读取: " + privateKeyPath);
                return;
            }

            // 解析SSH连接字符串
            Map<String, String> sshConfig = parseConnectionString(connectionString);
            if (sshConfig.isEmpty()) {
                sendError(webSocketSession, "无法解析控制台连接字符串");
                return;
            }

            sendMessage(webSocketSession, "正在建立VNC隧道连接…\r\n");
            establishVncTunnel(webSocketSession, sshConfig, keyFile.getAbsolutePath());
        } catch (IOException e) {
            log.warn("Failed to establish the VNC tunnel for session {}", webSocketSession.getId());
            sendVncError(webSocketSession, "vnc_unavailable", "无法建立 VNC 隧道，请重试");
        }
    }

    private void establishVncTunnel(WebSocketSession session, Map<String, String> sshConfig, String keyFilePath)
            throws IOException {
        String target = sshConfig.get("target");
        String proxyCommand = sshConfig.get("proxyCommand");
        String connectionId = extractConnectionId(proxyCommand);
        String proxyHost = extractProxyHost(proxyCommand);

        if (!isSshName(target) || !isSshName(connectionId) || !isSshName(proxyHost)) {
            sendVncError(session, "vnc_unavailable", "无法解析 VNC 隧道连接信息");
            return;
        }

        String id = session.getId();
        int vncPort = websockifyService.allocateLocalVncPort();
        if (vncPort < 0) {
            sendVncError(session, "vnc_unavailable", "无法分配 VNC 隧道端口，请重试");
            return;
        }

        String proxy = "ssh -i " + shellQuote(keyFilePath) + " -o StrictHostKeyChecking=no "
                + "-o PubkeyAcceptedKeyTypes=+ssh-rsa -o HostKeyAlgorithms=+ssh-rsa "
                + "-W %h:%p -p 443 " + connectionId + "@" + proxyHost;
        List<String> command = Arrays.asList("ssh", "-i", keyFilePath, "-o", "StrictHostKeyChecking=no",
                "-o", "PubkeyAcceptedKeyTypes=+ssh-rsa", "-o", "HostKeyAlgorithms=+ssh-rsa",
                "-o", "ExitOnForwardFailure=yes", "-o", "ProxyCommand=" + proxy,
                "-N", "-L", "127.0.0.1:" + vncPort + ":localhost:5900", target);
        Process ssh = null;
        boolean registered = false;
        boolean ready = false;
        try {
            if (!session.isOpen()) {
                return;
            }
            ssh = new ProcessBuilder(command).directory(new File("/")).start();
            Thread[] readers = readProcessOutput(session, ssh);
            sshTunnelProcesses.put(id, new SshTunnelProcess(ssh, readers[1], readers[0], vncPort));
            registered = true;

            if (!waitForSshTunnel(session, ssh, vncPort)) {
                sendVncError(session, "vnc_unavailable", "VNC 隧道尚未就绪，请重试");
                return;
            }
            sendMessage(session, "VNC 隧道已建立\r\n");

            int relayPort = websockifyService.startWebsockifyProxy(id, vncPort);
            if (relayPort < 0) {
                sendVncError(session, "websockify_unavailable", "websockify 启动失败，请检查服务端安装后重试");
                return;
            }

            Process process = ssh;
            if (vncSessions.setTarget(id, relayPort, () -> process.isAlive() && websockifyService.isWebsockifyRunning(id))) {
                ready = sendVncReadyMessage(session, command.stream().map(ConsoleWebSocketHandler::shellQuote)
                        .collect(Collectors.joining(" ")));
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } finally {
            if (!ready) {
                cleanupVnc(id);
                if (!registered) {
                    if (ssh != null) {
                        ssh.destroyForcibly();
                    }
                    websockifyService.releaseLocalVncPort(vncPort);
                }
            }
        }
    }

    private boolean waitForSshTunnel(WebSocketSession session, Process process, int port) throws InterruptedException {
        for (int attempt = 0; attempt < 40 && session.isOpen() && process.isAlive(); attempt++) {
            Thread.sleep(300);
            if (process.isAlive() && websockifyService.isPortConnectable("127.0.0.1", port)) {
                return true;
            }
        }
        return false;
    }

    private static boolean isSshName(String name) {
        return name != null && name.matches("[A-Za-z0-9][A-Za-z0-9._-]*");
    }

    private static String shellQuote(String value) {
        return "'" + value.replace("'", "'\\''") + "'";
    }

    /**
     * 读取进程输出和错误流，返回两个 reader 线程的引用以便后续清理
     */
    private Thread[] readProcessOutput(WebSocketSession webSocketSession, Process process) {
        // 读取错误输出
        Thread errorReader = new Thread(() -> {
            try {
                BufferedReader reader = new BufferedReader(new InputStreamReader(process.getErrorStream()));
                String line;
                while ((line = reader.readLine()) != null) {
                    sendMessage(webSocketSession, "SSH: " + line + "\r\n");
                    log.info("SSH: {}", line);
                }
            } catch (Exception ignored) {
            }
        });
        errorReader.setName("ssh-stderr-" + webSocketSession.getId());
        errorReader.setDaemon(true);
        errorReader.start();

        // 读取标准输出
        Thread outputReader = new Thread(() -> {
            try {
                BufferedReader reader = new BufferedReader(new InputStreamReader(process.getInputStream()));
                String line;
                while ((line = reader.readLine()) != null) {
                    sendMessage(webSocketSession, "SSH输出: " + line + "\r\n");
                    log.info("SSH输出: {}", line);
                }
            } catch (Exception ignored) {
            }
        });
        outputReader.setName("ssh-stdout-" + webSocketSession.getId());
        outputReader.setDaemon(true);
        outputReader.start();

        return new Thread[]{errorReader, outputReader};
    }

    private boolean sendVncReadyMessage(WebSocketSession session, String command) {
        String ticket = vncSessions.issue(session.getId());
        if (ticket == null) {
            cleanupVnc(session.getId());
            sendVncError(session, "vnc_unavailable", "VNC 会话已失效，请重试");
            return false;
        }
        Map<String, Object> response = new HashMap<>();
        response.put("type", "vnc_ready");
        response.put("vncUrl", VncRelayWebSocketConfig.PATH + "?ticket=" + ticket);
        if (command != null) {
            response.put("command", command);
        }
        return sendResponse(session, response);
    }

    private void sendVncError(WebSocketSession session, String code, String message) {
        Map<String, Object> response = new HashMap<>();
        response.put("type", "error");
        response.put("code", code);
        response.put("message", message);
        sendResponse(session, response);
    }

    /**
     * 解析控制台连接字符串
     */
    private Map<String, String> parseConnectionString(String connectionString) {
        Map<String, String> config = new HashMap<>();
        try {
            log.info("解析连接字符串: {}", connectionString);

            if (connectionString.contains("ProxyCommand")) {
                // 提取完整的代理命令
                int proxyStart = connectionString.indexOf("ProxyCommand=") + 13;
                char quoteChar = connectionString.charAt(proxyStart);
                if (quoteChar == '\'' || quoteChar == '"') {
                    proxyStart++;
                    int proxyEnd = connectionString.indexOf(quoteChar, proxyStart);
                    if (proxyEnd > proxyStart) {
                        String proxyCommand = connectionString.substring(proxyStart, proxyEnd);
                        config.put("proxyCommand", proxyCommand);
                    }
                }

                // 提取目标实例OCID
                String[] cmdParts = connectionString.trim().split("\\s+");
                String target = cmdParts[cmdParts.length - 1];
                config.put("target", target);
                config.put("username", target);
                config.put("port", "22");

                log.info("解析得到配置: {}", config);
            }
        } catch (Exception e) {
            log.error("Error parsing connection string: {}", connectionString, e);
        }
        return config;
    }
    private String extractConnectionId(String proxyCommand) {
        if (proxyCommand == null || proxyCommand.isEmpty()) {
            return null;
        }

        try {
            String[] parts = proxyCommand.split("\\s+");
            for (String part : parts) {
                if (part.startsWith("ocid1.instanceconsoleconnection")) {
                    return part.split("@")[0];
                }
            }
        } catch (Exception e) {
            log.debug("提取连接ID失败: {}", e.getMessage());
        }
        return null;
    }
    /**
     * 从代理命令中提取代理主机
     */
    private String extractProxyHost(String proxyCommand) {
        if (proxyCommand == null || proxyCommand.isEmpty()) {
            return null;
        }

        try {
            String[] parts = proxyCommand.split("\\s+");
            for (String part : parts) {
                if (part.contains("@instance-console") && part.contains(".oci.oraclecloud.com")) {
                    String[] hostParts = part.split("@");
                    if (hostParts.length == 2) {
                        return hostParts[1];
                    }
                }
            }

            for (String part : parts) {
                if (part.contains("ocid1.instanceconsoleconnection")) {
                    String[] ocidParts = part.split("\\.");
                    if (ocidParts.length >= 4) {
                        String region = ocidParts[3];
                        return "instance-console." + region + ".oci.oraclecloud.com";
                    }
                }
            }
        } catch (Exception e) {
            log.debug("提取代理主机失败: {}", e.getMessage());
        }
        return null;
    }

    /**
     * 设置安全的文件权限
     */
    private boolean setSecureFilePermissions(File file) {
        try {
            if (isPosixSupported()) {
                Path path = file.toPath();
                Set<PosixFilePermission> permissions = EnumSet.of(
                        PosixFilePermission.OWNER_READ,
                        PosixFilePermission.OWNER_WRITE
                );
                Files.setPosixFilePermissions(path, permissions);
                return true;
            }

            // 兼容性方法
            boolean success = true;
            success &= file.setReadable(false, false);
            success &= file.setWritable(false, false);
            success &= file.setExecutable(false, false);
            success &= file.setReadable(true, true);
            success &= file.setWritable(true, true);

            return success;
        } catch (Exception e) {
            log.error("设置文件权限失败: {}", file.getAbsolutePath(), e);
            return false;
        }
    }

    private boolean isPosixSupported() {
        try {
            return Files.getFileStore(Paths.get(".")).supportsFileAttributeView("posix");
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * 处理用户输入的命令
     */
    private void handleUserInput(WebSocketSession webSocketSession, String input) {
        try {
            OutputStream outputStream = outputStreams.get(webSocketSession.getId());
            if (outputStream != null) {
                outputStream.write(input.getBytes("UTF-8"));
                outputStream.flush();
                log.debug("用户输入发送成功: {}", input.replace("\r", "\\r").replace("\n", "\\n"));
            } else {
                sendError(webSocketSession, "SSH连接未建立，无法发送输入");
            }
        } catch (IOException e) {
            log.error("发送用户输入失败", e);
            sendError(webSocketSession, "发送输入失败: " + e.getMessage());
        }
    }

    /**
     * 处理断开连接请求
     */
    private void handleDisconnect(WebSocketSession webSocketSession) {
        String sessionId = webSocketSession.getId();

        cleanupVnc(sessionId);

        // 停止 netboot 线程
        cleanupNetbootThread(sessionId);

        // 清理连接信息（数据库记录保留以便重用）
        String connectionId = connectionIds.remove(sessionId);
        if (connectionId != null) {
            log.info("Console connection {} retained for reuse", connectionId);
        }

        cleanupSshSession(sessionId);
        sendMessage(webSocketSession, "控制台连接已断开\r\n");
    }

    /**
     * 清理SSH会话资源
     */
    private void cleanupSshSession(String sessionId) {
        Session sshSession = sshSessions.remove(sessionId);
        if (sshSession != null) {
            sshSession.disconnect();
        }

        Session proxySession = sshSessions.remove(sessionId + "_proxy");
        if (proxySession != null) {
            proxySession.disconnect();
        }

        OutputStream outputStream = outputStreams.remove(sessionId);
        if (outputStream != null) {
            try {
                outputStream.close();
            } catch (IOException e) {
                log.error("Error closing output stream", e);
            }
        }
    }

    /**
     * 清理 SSH 隧道进程及其 reader 线程
     */
    private void cleanupSshTunnelProcess(String sessionId) {
        SshTunnelProcess tunnel = sshTunnelProcesses.remove(sessionId);
        if (tunnel != null) {
            tunnel.destroy();
            websockifyService.releaseLocalVncPort(tunnel.port);
            log.debug("SSH tunnel process and reader threads cleaned up: {}", sessionId);
        }
    }

    /**
     * 清理 netboot 异步线程
     */
    private void cleanupNetbootThread(String sessionId) {
        Thread thread = netbootThreads.remove(sessionId);
        if (thread != null && thread.isAlive()) {
            thread.interrupt();
            log.debug("Netboot thread interrupted: {}", sessionId);
        }
    }

    private void sendMessage(WebSocketSession session, String message) {
        Map<String, Object> response = new HashMap<>();
        response.put("type", "output");
        response.put("data", message);
        sendResponse(session, response);
    }

    private void sendError(WebSocketSession session, String error) {
        Map<String, Object> response = new HashMap<>();
        response.put("type", "error");
        response.put("message", error);
        sendResponse(session, response);
    }

    private boolean sendResponse(WebSocketSession session, Map<String, Object> response) {
        Object lock = sessionLocks.get(session.getId());
        if (lock == null) {
            return false;
        }
        synchronized (lock) {
            try {
                if (session.isOpen()) {
                    session.sendMessage(new TextMessage(objectMapper.writeValueAsString(response)));
                    return true;
                }
            } catch (IOException | IllegalStateException e) {
                log.debug("Unable to send a response to console session {}", session.getId());
            }
        }
        return false;
    }

    private void cleanupVnc(String sessionId) {
        vncSessions.clearTarget(sessionId);
        websockifyService.stopWebsockifyProxy(sessionId);
        cleanupSshTunnelProcess(sessionId);
    }

    private void closeExpiredSession(WebSocketSession session) {
        closeControl(session, CloseStatus.POLICY_VIOLATION.withReason("session_expired"));
    }

    @Override
    public void handleTransportError(WebSocketSession session, Throwable exception) {
        closeControl(session, CloseStatus.SERVER_ERROR);
    }

    private void closeControl(WebSocketSession session, CloseStatus status) {
        vncSessions.close(session.getId());
        cleanupVnc(session.getId());
        try {
            session.close(status);
        } catch (IOException | IllegalStateException e) {
            log.debug("Unable to close console session {}", session.getId());
        }
    }

    /**
     * WebSocket连接关闭时的清理工作
     */
    @Override
    public void afterConnectionClosed(WebSocketSession session, CloseStatus status) {
        if (sessionGuard != null) {
            sessionGuard.unregister(session);
        }
        String sessionId = session.getId();

        vncSessions.close(sessionId);
        cleanupVnc(sessionId);

        // 停止 netboot 线程
        cleanupNetbootThread(sessionId);

        // 清理会话资源（不删除数据库记录）
        sessionLocks.remove(sessionId);
        cleanupSshSession(sessionId);
        connectionIds.remove(sessionId);

        log.info("Console WebSocket connection closed and cleaned up: {}", sessionId);
    }

    /**
     * 应用关闭时的资源清理
     */
    @PreDestroy
    public void destroy() {
        // 停止所有 SSH 隧道进程和 reader 线程
        sshTunnelProcesses.keySet().forEach(this::cleanupVnc);

        // 中断所有 netboot 线程
        netbootThreads.values().forEach(thread -> {
            if (thread.isAlive()) thread.interrupt();
        });
        netbootThreads.clear();

        // 关闭所有SSH会话
        sshSessions.values().forEach(Session::disconnect);

        // 关闭所有输出流
        outputStreams.values().forEach(outputStream -> {
            try {
                outputStream.close();
            } catch (IOException e) {
                log.error("Error closing output stream", e);
            }
        });

        // 清理所有集合
        sessionLocks.clear();
        sshSessions.clear();
        outputStreams.clear();
        connectionIds.clear();

        log.debug("Console WebSocket handler destroyed and all resources cleaned up");
    }

    /**
     * 处理自动化 Netboot (网络引导劫持) 请求
     */
    private void handleAutoNetBoot(WebSocketSession webSocketSession, Map<String, Object> data) {
        try {
            sendMessage(webSocketSession, "🛠️ 开始初始化全自动 Netboot 救援流程...\r\n");

            // 1. 提取请求参数 (与 create_connection 逻辑一致)
            String instanceDetailsId = (String) data.get("instanceId");
            Long tenantId = Long.valueOf(data.get("tenantId").toString());
            String displayName = (String) data.get("displayName");
            // 用户可选自建 TFTP；空则后端直接 HTTP 公网
            String tftpHost = null;
            if (data.get("tftpHost") != null) {
                tftpHost = data.get("tftpHost").toString().trim();
                if (tftpHost.isEmpty()) {
                    tftpHost = null;
                }
            }
            if (tftpHost != null) {
                sendMessage(webSocketSession, "📡 将优先使用您指定的 TFTP 节点: " + tftpHost + "\r\n");
            } else {
                sendMessage(webSocketSession, "📡 未指定 TFTP，将使用公网 HTTP 下载 netboot.xyz\r\n");
            }

            // 2. 获取实例和租户信息（强校验归属关系与租户权限）
            InstanceDetails instanceDetails = oracleInstanceService.getInstanceById(Long.valueOf(instanceDetailsId));
            if (instanceDetails == null || instanceDetails.getCloudType() != 1
                    || (instanceDetails.getTenantId() > 0 && instanceDetails.getTenantId() != tenantId.longValue())
                    || instanceDetails.getInstanceId() == null
                    || !instanceDetails.getInstanceId().startsWith("ocid1.instance.")) {
                sendError(webSocketSession, "实例与 OCI 租户信息不匹配");
                return;
            }
            String instanceId = instanceDetails.getInstanceId();
            Long effectiveTenantId = instanceDetails.getTenantId() > 0 ? instanceDetails.getTenantId() : tenantId;
            Optional<Tenant> tenantOpt = tenantRepository.findById(effectiveTenantId);

            if (!tenantOpt.isPresent()) {
                sendError(webSocketSession, "未找到租户信息");
                return;
            }
            Tenant tenant = tenantOpt.get();
            if (tenant.getCloudType() != 1) {
                sendError(webSocketSession, "当前租户不是 OCI 账号");
                return;
            }
            OciPermissions.require(tenant, "INSTANCE_REINSTALL");
            OciPermissions.require(tenant, "INSTANCE_POWER");

            sendMessage(webSocketSession, "🔍 正在准备底层串口控制台通道...\r\n");

            // 3. 获取或创建控制台连接 (复用你现有的稳健逻辑)
            //ConsoleConnection connection = getOrCreateConsoleConnection(tenant, instanceId, tenantId, displayName);
            ConsoleConnection connection = createNewConsoleConnection(tenant, instanceId, effectiveTenantId, displayName);
            connectionIds.put(webSocketSession.getId(), connection.getConnectionId());

            // 4. 获取连接字符串并解析出 SSH 代理配置
            String connectionString = OciConsoleUtils.getConsoleConnectionString(tenant, connection.getConnectionId());
            if (connectionString == null) {
                sendError(webSocketSession, "控制台连接尚未激活，无法发起劫持，请稍后重试");
                return;
            }

            Map<String, String> sshConfig = parseConnectionString(connectionString);
            if (sshConfig.isEmpty()) {
                sendError(webSocketSession, "无法解析控制台连接字符串，终止任务");
                return;
            }

            sendMessage(webSocketSession, "🔌 系统重置已就绪！\r\n");
            sendMessage(webSocketSession, "🔄 正在向 OCI 发送硬重启 (RESET) 指令...\r\n");
            sendMessage(webSocketSession, "⏳ 正在执行中,请耐心等待，不要关闭窗口...\r\n");

            final String finalTftpHost = tftpHost;
            Thread netbootThread = new Thread(() -> {
                try {
                    boolean success = ociNetBootService.executeAutoNetBoot(
                            tenant,
                            instanceDetails,
                            sshConfig,
                            connection.getPrivateKeyPath(),
                            instanceDetails.getArchitecture(),
                            finalTftpHost
                    );

                    if (success) {
                        sendMessage(webSocketSession, "\r\n🎉 [成功] 🎯 恭喜你,你的系统已经重置成功！\r\n");
                        sendMessage(webSocketSession, "\r\n请根据如下登录信息登录验证\r\n");
                        sendMessage(webSocketSession, "\r\n账户名: root\r\n");
                        sendMessage(webSocketSession, "\r\n密码: \r\n"+ROOT_PASSWORD);

                    } else {
                        sendMessage(webSocketSession, "\r\n❌ [失败] 截获启动流超时或失败。实例可能未成功重启，或错过了进入 iPXE 的时间窗口。\r\n");
                        sendMessage(webSocketSession, "💡 建议：您可以再次点击尝试，或者前往控制台查看详细日志。\r\n");
                    }
                } catch (Exception e) {
                    if (!Thread.currentThread().isInterrupted()) {
                        log.error("Netboot 异步执行异常", e);
                        sendError(webSocketSession, "Netboot 异步任务执行中断: " + e.getMessage());
                    }
                } finally {
                    netbootThreads.remove(webSocketSession.getId());
                }
            });
            netbootThread.setName("netboot-" + webSocketSession.getId());
            netbootThread.setDaemon(true);
            netbootThreads.put(webSocketSession.getId(), netbootThread);
            netbootThread.start();

        } catch (Exception e) {
            log.error("Netboot 初始化任务崩溃", e);
            sendError(webSocketSession, "Netboot 任务初始化失败: " + e.getMessage());
        }
    }
}

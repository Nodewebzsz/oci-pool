package com.nodewebzsz.ociserver.config.socket;

import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import javax.annotation.PreDestroy;
import java.io.BufferedReader;
import java.io.File;
import java.io.InputStreamReader;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.TimeUnit;

/** Starts loopback-only Websockify relays for the application VNC WebSocket. */
@Slf4j
@Service
public class WebsockifyConfig {

    private static final String LOOPBACK = "127.0.0.1";

    private final Map<String, RunningProxy> websockifyProcesses = new ConcurrentHashMap<>();
    private final Set<Integer> reservedPorts = ConcurrentHashMap.newKeySet();

    public int startWebsockifyProxy(String sessionId, int vncPort) {
        String binary = resolveWebsockifyBinary();
        if (binary == null) {
            return -1;
        }
        int proxyPort = allocateLocalVncPort();
        if (proxyPort < 0) {
            return -1;
        }

        String command = String.format("exec %s %s:%d %s:%d",
                shellQuote(binary), LOOPBACK, proxyPort, LOOPBACK, vncPort);
        RunningProxy proxy = null;
        boolean ready = false;
        try {
            ProcessBuilder builder = new ProcessBuilder("bash", "-c", command);
            builder.redirectErrorStream(true);
            enrichPath(builder);
            Process process = builder.start();
            proxy = new RunningProxy(proxyPort, process);
            RunningProxy previous = websockifyProcesses.putIfAbsent(sessionId, proxy);
            if (previous != null) {
                return -1;
            }
            readProcessOutput(sessionId, process);

            for (int attempt = 0; attempt < 20 && process.isAlive(); attempt++) {
                Thread.sleep(250);
                if (process.isAlive() && isPortConnectable(LOOPBACK, proxyPort)) {
                    ready = true;
                    return proxyPort;
                }
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (Exception e) {
            log.warn("Unable to start the local VNC relay for session {}", sessionId, e);
        } finally {
            if (!ready) {
                if (proxy == null) {
                    releaseLocalVncPort(proxyPort);
                } else {
                    websockifyProcesses.remove(sessionId, proxy);
                    proxy.close();
                }
            }
        }
        return -1;
    }

    private void readProcessOutput(String sessionId, Process process) {
        Thread reader = new Thread(() -> {
            try (BufferedReader lines = new BufferedReader(new InputStreamReader(process.getInputStream()))) {
                String line;
                while ((line = lines.readLine()) != null) {
                    log.debug("Websockify[{}]: {}", sessionId, line);
                }
            } catch (Exception e) {
                log.debug("Websockify output closed for session {}", sessionId);
            }
        }, "websockify-out-" + sessionId);
        reader.setDaemon(true);
        reader.start();
    }

    /** 本机是否已安装可用的 websockify。 */
    public boolean isWebsockifyAvailable() {
        return resolveWebsockifyBinary() != null;
    }

    /** 当前解析到的启动命令（可能为 {@code python3 -m websockify}）。 */
    public String getResolvedBinary() {
        return resolveWebsockifyBinary();
    }

    /**
     * 在本机自动安装 websockify（供 Mac 本地 / 服务器一键安装）。
     * 优先 pip --user，无需 sudo；失败再尝试 brew（macOS）。
     *
     * @return success / message / installed / binary / log
     */
    public Map<String, Object> installWebsockify() {
        Map<String, Object> result = new LinkedHashMap<>();
        StringBuilder logBuf = new StringBuilder();

        String existing = resolveWebsockifyBinary();
        if (existing != null) {
            result.put("success", true);
            result.put("installed", true);
            result.put("alreadyInstalled", true);
            result.put("binary", existing);
            result.put("message", "websockify 已安装: " + existing);
            result.put("log", "");
            return result;
        }

        List<String[]> attempts = new ArrayList<>();
        // 不依赖 sudo 的安装路径（Mac 本地 + 普通 Linux 用户）
        attempts.add(new String[]{"python3 -m pip install --user websockify", "python3 -m pip install --user websockify"});
        attempts.add(new String[]{"pip3 install --user websockify", "pip3 install --user websockify"});
        attempts.add(new String[]{"python -m pip install --user websockify", "python -m pip install --user websockify"});
        // macOS Homebrew（若已装 brew）
        if (commandExists("brew") || new File("/opt/homebrew/bin/brew").isFile()
                || new File("/usr/local/bin/brew").isFile()) {
            attempts.add(new String[]{"brew install websockify", "brew install websockify"});
        }
        // 有 root 时偶发可用（容器 / 已配 NOPASSWD）；失败可忽略
        if (isRootUser()) {
            attempts.add(new String[]{"apt-get install -y websockify",
                    "command -v apt-get >/dev/null 2>&1 && DEBIAN_FRONTEND=noninteractive apt-get install -y websockify"});
            attempts.add(new String[]{"yum install -y python3-websockify",
                    "command -v yum >/dev/null 2>&1 && yum install -y python3-websockify || yum install -y websockify"});
        }

        String lastError = "未找到可用的安装方式（需要 python3/pip3 或 brew）";
        for (String[] attempt : attempts) {
            String label = attempt[0];
            String cmd = attempt[1];
            log.info("尝试安装 websockify: {}", label);
            logBuf.append("▶ ").append(label).append('\n');
            CmdResult cr = runShell(cmd, 180);
            if (cr.output != null && !cr.output.isEmpty()) {
                logBuf.append(cr.output);
                if (!cr.output.endsWith("\n")) {
                    logBuf.append('\n');
                }
            }
            logBuf.append("  exit=").append(cr.exitCode).append('\n');

            // 安装后重新探测
            String binary = resolveWebsockifyBinary();
            if (binary != null) {
                result.put("success", true);
                result.put("installed", true);
                result.put("alreadyInstalled", false);
                result.put("binary", binary);
                result.put("message", "websockify 安装成功: " + binary);
                result.put("log", trimLog(logBuf.toString()));
                log.info("✅ websockify 安装成功: {}", binary);
                return result;
            }
            if (cr.exitCode != 0) {
                lastError = "「" + label + "」失败 (exit " + cr.exitCode + ")";
            }
        }

        result.put("success", false);
        result.put("installed", false);
        result.put("alreadyInstalled", false);
        result.put("binary", null);
        result.put("message", lastError + "。请手动执行: pip3 install --user websockify");
        result.put("log", trimLog(logBuf.toString()));
        log.error("❌ websockify 自动安装失败: {}", lastError);
        return result;
    }

    /**
     * 解析 websockify 可执行文件；优先 PATH，再常见绝对路径，最后 python -m。
     */
    private String resolveWebsockifyBinary() {
        String[] candidates = {
                "websockify",
                "/opt/homebrew/bin/websockify",
                "/usr/local/bin/websockify",
                "/usr/bin/websockify",
                "/usr/local/bin/websockify.py"
        };
        for (String c : candidates) {
            if ("websockify".equals(c)) {
                if (commandExists("websockify")) {
                    return "websockify";
                }
                continue;
            }
            File f = new File(c);
            if (f.isFile() && f.canExecute()) {
                return c;
            }
        }
        // pip --user 常见脚本路径
        String home = System.getProperty("user.home");
        if (home != null) {
            String[] userBins = {
                    home + "/.local/bin/websockify",
                    home + "/Library/Python/3.12/bin/websockify",
                    home + "/Library/Python/3.11/bin/websockify",
                    home + "/Library/Python/3.10/bin/websockify",
                    home + "/Library/Python/3.9/bin/websockify"
            };
            for (String p : userBins) {
                File f = new File(p);
                if (f.isFile() && f.canExecute()) {
                    return p;
                }
            }
            // 扫描 Library/Python/*/bin/websockify
            File pyRoot = new File(home, "Library/Python");
            if (pyRoot.isDirectory()) {
                File[] vers = pyRoot.listFiles();
                if (vers != null) {
                    for (File ver : vers) {
                        File bin = new File(ver, "bin/websockify");
                        if (bin.isFile() && bin.canExecute()) {
                            return bin.getAbsolutePath();
                        }
                    }
                }
            }
        }
        // python3 -m websockify
        if (commandExists("python3") && moduleExists("python3", "websockify")) {
            return "python3 -m websockify";
        }
        if (commandExists("python") && moduleExists("python", "websockify")) {
            return "python -m websockify";
        }
        return null;
    }

    /** 扩充 PATH，覆盖 GUI/嵌入式 JVM 常见缺失路径（Homebrew、pip --user）。 */
    private void enrichPath(ProcessBuilder pb) {
        String path = pb.environment().get("PATH");
        if (path == null) {
            path = "/usr/bin:/bin";
        }
        String home = System.getProperty("user.home");
        StringBuilder extra = new StringBuilder();
        String[] prefixes = {
                "/opt/homebrew/bin",
                "/usr/local/bin",
                home != null ? home + "/.local/bin" : null,
                home != null ? home + "/Library/Python/3.12/bin" : null,
                home != null ? home + "/Library/Python/3.11/bin" : null,
                home != null ? home + "/Library/Python/3.10/bin" : null,
                home != null ? home + "/Library/Python/3.9/bin" : null
        };
        for (String p : prefixes) {
            if (p != null && !path.contains(p)) {
                extra.append(p).append(':');
            }
        }
        pb.environment().put("PATH", extra + path);
    }

    private boolean isRootUser() {
        try {
            String name = System.getProperty("user.name");
            return "root".equals(name);
        } catch (Exception e) {
            return false;
        }
    }

    private static class CmdResult {
        final int exitCode;
        final String output;

        CmdResult(int exitCode, String output) {
            this.exitCode = exitCode;
            this.output = output;
        }
    }

    private CmdResult runShell(String command, int timeoutSec) {
        try {
            ProcessBuilder pb = new ProcessBuilder("bash", "-c", command);
            pb.redirectErrorStream(true);
            enrichPath(pb);
            // 避免 pip 交互；保证用户级可写
            pb.environment().put("PIP_DISABLE_PIP_VERSION_CHECK", "1");
            pb.environment().put("PYTHONUNBUFFERED", "1");
            Process process = pb.start();
            StringBuilder out = new StringBuilder();
            Thread reader = new Thread(() -> {
                try (BufferedReader br = new BufferedReader(new InputStreamReader(process.getInputStream()))) {
                    String line;
                    while ((line = br.readLine()) != null) {
                        if (out.length() < 4000) {
                            out.append(line).append('\n');
                        }
                        log.info("install-websockify: {}", line);
                    }
                } catch (Exception ignored) {
                    // ignore
                }
            }, "websockify-install");
            reader.setDaemon(true);
            reader.start();
            boolean finished = process.waitFor(timeoutSec, TimeUnit.SECONDS);
            if (!finished) {
                process.destroyForcibly();
                return new CmdResult(-1, out + "\n(超时 " + timeoutSec + "s，已终止)\n");
            }
            reader.join(2000);
            return new CmdResult(process.exitValue(), out.toString());
        } catch (Exception e) {
            log.error("执行安装命令失败: {}", e.getMessage());
            return new CmdResult(-1, e.getMessage());
        }
    }

    private static String trimLog(String s) {
        if (s == null) {
            return "";
        }
        if (s.length() <= 3500) {
            return s;
        }
        return s.substring(s.length() - 3500);
    }

    private boolean commandExists(String cmd) {
        try {
            ProcessBuilder pb = new ProcessBuilder("bash", "-c", "command -v " + cmd);
            enrichPath(pb);
            Process p = pb.start();
            if (!p.waitFor(3, TimeUnit.SECONDS)) {
                p.destroyForcibly();
                return false;
            }
            return p.exitValue() == 0;
        } catch (Exception e) {
            return false;
        }
    }

    private boolean moduleExists(String python, String module) {
        try {
            ProcessBuilder pb = new ProcessBuilder("bash", "-c",
                    shellQuote(python) + " -c " + shellQuote("import " + module));
            enrichPath(pb);
            Process p = pb.start();
            if (!p.waitFor(5, TimeUnit.SECONDS)) {
                p.destroyForcibly();
                return false;
            }
            return p.exitValue() == 0;
        } catch (Exception e) {
            return false;
        }
    }

    private static String shellQuote(String s) {
        if (s == null) {
            return "''";
        }
        // 含空格时（如 python3 -m websockify）不要整体 quote
        if (s.contains(" ") && !s.startsWith("/")) {
            return s;
        }
        if (s.matches("^[A-Za-z0-9_./=-]+$")) {
            return s;
        }
        return "'" + s.replace("'", "'\\''") + "'";
    }

    public boolean isPortConnectable(String host, int port) {
        try (Socket socket = new Socket()) {
            socket.connect(new InetSocketAddress(host, port), 500);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    /** Lets the OS select an available loopback port for a new listener. */
    public int allocateLocalVncPort() {
        for (int attempt = 0; attempt < 20; attempt++) {
            try (ServerSocket socket = new ServerSocket()) {
                socket.bind(new InetSocketAddress(LOOPBACK, 0));
                int port = socket.getLocalPort();
                if (reservedPorts.add(port)) {
                    return port;
                }
            } catch (Exception e) {
                return -1;
            }
        }
        return -1;
    }

    public void releaseLocalVncPort(int port) {
        reservedPorts.remove(port);
    }

    public void stopWebsockifyProxy(String sessionId) {
        RunningProxy proxy = websockifyProcesses.remove(sessionId);
        if (proxy != null) {
            proxy.close();
        }
    }

    @PreDestroy
    public void cleanup() {
        websockifyProcesses.keySet().forEach(this::stopWebsockifyProxy);
    }

    public boolean isWebsockifyRunning(String sessionId) {
        RunningProxy proxy = websockifyProcesses.get(sessionId);
        return proxy != null && proxy.process.isAlive();
    }

    private final class RunningProxy {
        private final int port;
        private final Process process;
        private boolean closed;

        private RunningProxy(int port, Process process) {
            this.port = port;
            this.process = process;
        }

        private synchronized void close() {
            if (!closed) {
                closed = true;
                process.destroyForcibly();
                releaseLocalVncPort(port);
            }
        }
    }
}

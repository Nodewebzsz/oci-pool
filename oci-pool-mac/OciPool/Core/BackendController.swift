import Foundation
import Combine

enum BackendState: Equatable {
    case idle
    case starting
    case ready
    case failed(String)
}

/// Optional embedded Spring Boot. Dev: external :9856 counts as ready.
final class BackendController: ObservableObject {
    static let shared = BackendController()

    @Published private(set) var state: BackendState = .idle

    private var process: Process?
    private let processLock = NSLock()
    private let defaultPort = 9856

    private init() {}

    /// Incremented by `stop()` so an in-flight `start()` loop exits cleanly (mode switch).
    private var startEpoch: UInt64 = 0

    @MainActor
    func start() async {
        if case .ready = state { return }
        if case .starting = state { return }
        state = .starting
        startEpoch &+= 1
        let epoch = startEpoch

        let probeURL = URL(string: "http://127.0.0.1:\(defaultPort)/login")!

        // Already running (previous launch / manual)
        if await ping(probeURL) {
            guard epoch == startEpoch else { return }
            state = .ready
            appendBackendLog("port \(defaultPort) already up → ready")
            return
        }

        guard let javaURL = resolveJava(),
              let jarURL = resolveServerJar() else {
            guard epoch == startEpoch else { return }
            state = .failed("未找到本机服务运行组件（Java 或 server.jar），且 9856 端口没有可连接的服务。请使用完整客户端，或切换到「远程」连接已有服务。")
            appendBackendLog("no embedded jre/jar and port \(defaultPort) unavailable → failed")
            return
        }

        // Use ~/.ocipool (no spaces). "Application Support" breaks H2/JDBC and
        // caused: IllegalStateException: Unable to detect database type.
        let dataDir = appDataDir()
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let uploadDir = dataDir.appendingPathComponent("upload", isDirectory: true)
        try? FileManager.default.createDirectory(at: uploadDir, withIntermediateDirectories: true)

        let dbFile = dataDir.appendingPathComponent("vps_db").path
        let dbURL = "jdbc:h2:file:\(dbFile);DB_CLOSE_ON_EXIT=FALSE;MODE=MySQL"

        // 强力兜底清理：清理占用 9856 端口或独占持有数据库文件的孤儿 Java 进程
        killOrphanBackendsOnPort(defaultPort)
        killOrphanProcessesHoldingFile(dataDir.appendingPathComponent("vps_db.mv.db").path)

        // 清理残留锁文件
        let lockFiles = [
            dataDir.appendingPathComponent("vps_db.lock.db"),
            dataDir.appendingPathComponent("vps_db.mv.db.lock")
        ]
        for lock in lockFiles {
            if FileManager.default.fileExists(atPath: lock.path) {
                try? FileManager.default.removeItem(at: lock)
                appendBackendLog("removed orphan H2 lock file: \(lock.lastPathComponent)")
            }
        }

        let logFile = dataDir.appendingPathComponent("backend.log")
        if !FileManager.default.fileExists(atPath: logFile.path) {
            FileManager.default.createFile(atPath: logFile.path, contents: nil)
        }

        let proc = Process()
        proc.executableURL = javaURL
        proc.arguments = [
            "-Xmx512m",
            "-Dfile.encoding=UTF-8",
            "-Dserver.port=\(defaultPort)",
            "-Dspring.datasource.url=\(dbURL)",
            "-Dspring.datasource.driver-class-name=org.h2.Driver",
            "-DbaseFile.filePath=\(uploadDir.path)/",
            "-jar", jarURL.path
        ]
        proc.currentDirectoryURL = dataDir

        // Capture stdout/stderr to file so failures are diagnosable
        if let outHandle = try? FileHandle(forWritingTo: logFile) {
            outHandle.seekToEndOfFile()
            let header = "\n---- start \(Date()) ----\n".data(using: .utf8) ?? Data()
            outHandle.write(header)
            proc.standardOutput = outHandle
            proc.standardError = outHandle
        }

        do {
            try proc.run()
            appendBackendLog("spawned java pid=\(proc.processIdentifier) jar=\(jarURL.lastPathComponent)")
        } catch {
            guard epoch == startEpoch else { return }
            state = .failed(AppI18n.shared.isEnglish
                ? "Failed to launch Java: \(error.localizedDescription)"
                : "启动 Java 失败：\(error.localizedDescription)")
            appendBackendLog("spawn failed: \(error)")
            return
        }
        // NOTE: 在局部同步函数内加锁写入进程句柄，既满足 Swift 6 async 上下文并发检查，又保持 start 方法自包含
        func storeProcess(_ p: Process) {
            processLock.lock()
            defer { processLock.unlock() }
            process = p
        }
        storeProcess(proc)

        for i in 0..<90 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if epoch != startEpoch {
                appendBackendLog("start cancelled (epoch mismatch) after \(i + 1)s")
                return
            }
            if await ping(probeURL) {
                guard epoch == startEpoch else { return }
                state = .ready
                appendBackendLog("ready after \(i + 1)s")
                return
            }
            if !proc.isRunning {
                guard epoch == startEpoch else { return }
                let code = proc.terminationStatus
                state = .failed(AppI18n.shared.isEnglish
                    ? "Backend process exited (code=\(code)); see ~/.ocipool/backend.log"
                    : "后端进程退出 (code=\(code))，见 ~/.ocipool/backend.log")
                appendBackendLog("java exited code=\(code)")
                return
            }
        }
        guard epoch == startEpoch else { return }
        state = .failed(AppI18n.shared.isEnglish
            ? "Backend startup timed out (90s); see backend.log"
            : "后端启动超时（90 秒），见 backend.log")
        appendBackendLog("timeout 90s")
    }

    /// Start embedded backend if needed and wait until it reaches `.ready` or `.failed`.
    @MainActor
    func ensureStartedAndWait() async -> Bool {
        switch state {
        case .ready:
            return true
        case .idle, .failed:
            await start()
            return state == .ready
        case .starting:
            while case .starting = state {
                if Task.isCancelled { return false }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            return state == .ready
        }
    }

    /// Stop embedded backend. Call on app quit (menu / Dock / Cmd+Q) or when switching to remote mode.
    /// Also cleans up orphan Java on :9856 left from a previous crash.
    func stop() {
        appendBackendLog("stop requested")
        // Invalidate any in-flight start() wait loop.
        if Thread.isMainThread {
            startEpoch &+= 1
        } else {
            DispatchQueue.main.sync { self.startEpoch &+= 1 }
        }
        processLock.lock()
        let proc = process
        process = nil
        processLock.unlock()

        if let proc = proc {
            let pid = proc.processIdentifier
            if proc.isRunning {
                appendBackendLog("terminating tracked java pid=\(pid)")
                // SIGTERM first (Spring Boot hooks DB close)
                proc.terminate()
                kill(pid, SIGTERM)
                let deadline = Date().addingTimeInterval(2.5)
                while proc.isRunning && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                if proc.isRunning {
                    appendBackendLog("SIGKILL tracked java pid=\(pid)")
                    kill(pid, SIGKILL)
                    // Process.terminate is soft; force via kill already done
                }
            } else {
                appendBackendLog("tracked process already exited pid=\(pid)")
            }
        } else {
            appendBackendLog("no tracked process — will still scan port \(defaultPort)")
        }

        // Always sweep listeners on our port (covers “port already up” start path)
        killOrphanBackendsOnPort(defaultPort)

        // Reset so next launch always re-enters start() (not stuck on .ready)
        DispatchQueue.main.async {
            self.state = .idle
        }
        appendBackendLog("stop finished → state=idle")
    }

    /// Login UI: only allow credential entry when backend answers.
    var isReadyForLogin: Bool {
        if case .ready = state { return true }
        return false
    }

    /// Prefer `~/.ocipool/server.jar` (optional override), then bundled `server.jar`.
    private func resolveServerJar() -> URL? {
        let upgraded = appDataDir().appendingPathComponent("server.jar")
        let bundled = Bundle.main.url(forResource: "server", withExtension: "jar")
        if FileManager.default.fileExists(atPath: upgraded.path) {
            if let bundled = bundled,
               let upAttr = try? FileManager.default.attributesOfItem(atPath: upgraded.path),
               let bAttr = try? FileManager.default.attributesOfItem(atPath: bundled.path),
               let upDate = upAttr[.modificationDate] as? Date,
               let bDate = bAttr[.modificationDate] as? Date,
               bDate > upDate {
                try? FileManager.default.removeItem(at: upgraded)
                try? FileManager.default.copyItem(at: bundled, to: upgraded)
            }
            return upgraded
        }
        return bundled
    }

    /// Kill java processes locking a file (e.g. vps_db.mv.db) if cmdline looks like our server.jar.
    private func killOrphanProcessesHoldingFile(_ filePath: String) {
        let pids = fileHolderPIDs(filePath)
        guard !pids.isEmpty else { return }
        for pid in pids {
            let cmd = processCommandLine(pid: pid)
            let isOurs = cmd.contains("server.jar") || cmd.contains("OciPool")
            guard isOurs else { continue }
            appendBackendLog("file-holder pid=\(pid) holding=\(filePath) → terminating")
            kill(pid, SIGTERM)
            Thread.sleep(forTimeInterval: 0.3)
            if kill(pid, 0) == 0 {
                kill(pid, SIGKILL)
                appendBackendLog("SIGKILL file-holder pid=\(pid)")
            }
        }
    }

    private func fileHolderPIDs(_ path: String) -> [pid_t] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-t", path]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        return text
            .split(whereSeparator: { $0.isNewline || $0.isWhitespace })
            .compactMap { Int32($0) }
    }

    /// Kill java processes listening on `port` if cmdline looks like our server.jar.
    private func killOrphanBackendsOnPort(_ port: Int) {
        let pids = listeningPIDs(on: port)
        guard !pids.isEmpty else {
            appendBackendLog("no listeners on :\(port)")
            return
        }
        // Only kill processes that look like our packaged server.jar
        // (don't kill a developer's unrelated service on 9856).
        for pid in pids {
            let cmd = processCommandLine(pid: pid)
            let isOurs = cmd.contains("server.jar")
                || (cmd.contains("java") && cmd.contains("oci-pool"))
                || (cmd.contains("java") && cmd.contains("-Dserver.port=\(port)") && cmd.contains(".jar"))
            appendBackendLog("listener pid=\(pid) ours=\(isOurs) cmd=\(String(cmd.prefix(180)))")
            guard isOurs else { continue }
            kill(pid, SIGTERM)
            Thread.sleep(forTimeInterval: 0.4)
            if kill(pid, 0) == 0 {
                kill(pid, SIGKILL)
                appendBackendLog("SIGKILL orphan pid=\(pid)")
            } else {
                appendBackendLog("orphan pid=\(pid) exited after SIGTERM")
            }
        }
    }

    private func listeningPIDs(on port: Int) -> [pid_t] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            appendBackendLog("lsof failed: \(error.localizedDescription)")
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        return text
            .split(whereSeparator: { $0.isNewline || $0.isWhitespace })
            .compactMap { Int32($0) }
    }

    private func processCommandLine(pid: pid_t) -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-p", "\(pid)", "-o", "command="]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            return ""
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func ping(_ url: URL) async -> Bool {
        var req = URLRequest(url: url)
        req.timeoutInterval = 2
        do {
            let (_, response) = try await URLSession.shared.compatData(for: req)
            return (response as? HTTPURLResponse) != nil
        } catch {
            return false
        }
    }

    private func resolveJava() -> URL? {
        let arch = Self.unameMachine()
        let jreName = arch.contains("arm64") ? "jre-arm64" : "jre-x86_64"
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent(jreName).appendingPathComponent("bin/java"),
            Bundle.main.builtInPlugInsURL?.appendingPathComponent(jreName).appendingPathComponent("bin/java")
        ]
        for case let url? in candidates {
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    /// Runtime data + DB (no spaces in path).
    private func appDataDir() -> URL {
        // UI previews must not migrate or start tasks from the installed app's database.
        if Bundle.main.bundleIdentifier == "com.nodewebzsz.ocipool.ui-dev",
           let path = Bundle.main.object(forInfoDictionaryKey: "OciPoolPreviewDataDirectory") as? String,
           !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".ocipool", isDirectory: true)
    }

    /// UI logs still under Application Support for easy discovery.
    private func appSupportLogDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("OciPool", isDirectory: true)
    }

    private func appendBackendLog(_ msg: String) {
        let dir = appSupportLogDir()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("backend-controller.log")
        let line = "\(Date())  \(msg)\n"
        guard let data = line.data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: file.path),
           let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: file)
        }
        // Also mirror into data dir
        let dataDir = appDataDir()
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let mirror = dataDir.appendingPathComponent("backend-controller.log")
        if FileManager.default.fileExists(atPath: mirror.path),
           let h = try? FileHandle(forWritingTo: mirror) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: mirror)
        }
    }

    private static func unameMachine() -> String {
        var sysinfo = utsname()
        uname(&sysinfo)
        return withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(cString: $0)
            }
        }
    }
}

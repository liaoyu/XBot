import Darwin
import Foundation
import XBotCore

enum OpenCodeService {
    private static let port = 18765
    private static let lock = NSLock()
    private static var child: Process?
    private static var logHandle: FileHandle?

    static func resolve() async throws -> OpenCodeEndpoint {
        guard let binary = findBinary() else {
            throw OpenCodeError(message: "未找到本机 OpenCode。请先安装 CLI（~/.opencode/bin/opencode）。")
        }

        let password = standalonePassword()
        let endpoint = OpenCodeEndpoint(
            url: URL(string: "http://127.0.0.1:\(port)")!,
            username: "opencode",
            password: password
        )
        if await ping(endpoint) {
            return endpoint
        }

        try await reclaimStandalonePort()
        try startStandalone(binary: binary, password: password)
        for _ in 0..<24 {
            try await pause(0.25)
            if let process = currentChild(), !process.isRunning {
                throw OpenCodeError(message: startupFailureMessage())
            }
            if await ping(endpoint) {
                return endpoint
            }
        }
        throw OpenCodeError(message: startupFailureMessage())
    }

    static func findBinary() -> String? {
        let preferred = NSHomeDirectory() + "/.opencode/bin/opencode"
        if isLaunchable(preferred) {
            return preferred
        }
        let extras = [
            "/opt/homebrew/bin",
            "/usr/local/bin"
        ]
        if let path = run("/bin/zsh", ["-lc", "command -v opencode"], extraPATH: extras) {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            if isLaunchable(trimmed),
               !trimmed.contains("OpenCode.app"),
               !trimmed.contains("ai.opencode.desktop") {
                return trimmed
            }
        }
        return extras
            .map { $0 + "/opencode" }
            .first { isLaunchable($0) }
    }

    private static func startStandalone(binary: String, password: String) throws {
        stopTrackedChild()
        let logURL = logURL
        try FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: Data(), attributes: nil)
        }
        guard let log = FileHandle(forWritingAtPath: logURL.path) else {
            throw OpenCodeError(message: "无法写入独立 OpenCode 日志。")
        }
        _ = try? log.seekToEnd()
        replaceLogHandle(log)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = [
            "serve",
            "--hostname", "127.0.0.1",
            "--port", "\(port)"
        ]
        process.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        var env = ProcessInfo.processInfo.environment
        env["OPENCODE_PASSWORD"] = password
        let extras = [
            NSHomeDirectory() + "/.opencode/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin"
        ].joined(separator: ":")
        if let path = env["PATH"], !path.isEmpty {
            env["PATH"] = extras + ":" + path
        } else {
            env["PATH"] = extras
        }
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = log
        process.standardError = log
        process.terminationHandler = { finished in
            lock.lock()
            if child === finished {
                child = nil
            }
            lock.unlock()
        }
        try process.run()
        setChild(process)
    }

    private static func reclaimStandalonePort() async throws {
        guard let pid = listenerPID(port: port) else { return }
        guard isOurStandaloneServe(pid) else {
            throw OpenCodeError(message: "无法启动独立 OpenCode 服务。端口 \(port) 已被其他进程占用。")
        }
        terminatePID(pid)
        for _ in 0..<20 {
            try await pause(0.05)
            if listenerPID(port: port) == nil { return }
        }
        throw OpenCodeError(message: "无法释放独立 OpenCode 端口 \(port)。")
    }

    private static func listenerPID(port: Int) -> Int32? {
        guard let raw = run("/usr/sbin/lsof", ["-nP", "-t", "-iTCP:\(port)", "-sTCP:LISTEN"]) else {
            return nil
        }
        return raw
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .first { $0 > 1 }
    }

    private static func isOurStandaloneServe(_ pid: Int32) -> Bool {
        guard let raw = run("/bin/ps", ["-p", "\(pid)", "-www", "-o", "args="]) else { return false }
        let args = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !args.isEmpty,
              !args.contains("OpenCode.app"),
              !args.contains("ai.opencode.desktop"),
              args.contains("serve"),
              args.contains("127.0.0.1"),
              args.contains("\(port)") else {
            return false
        }
        return true
    }

    private static func terminatePID(_ pid: Int32) {
        guard pid > 1 else { return }
        kill(pid, SIGTERM)
        for _ in 0..<30 {
            if !isProcessAlive(pid) { return }
            usleep(50_000)
        }
        kill(pid, SIGKILL)
        for _ in 0..<10 {
            if !isProcessAlive(pid) { return }
            usleep(50_000)
        }
    }

    private static func isProcessAlive(_ pid: Int32) -> Bool {
        if kill(pid, 0) == 0 { return true }
        return errno != ESRCH
    }

    private static func stopTrackedChild() {
        let existing = currentChild()
        if let existing, existing.isRunning {
            existing.terminate()
            existing.waitUntilExit()
        }
        setChild(nil)
    }

    private static func currentChild() -> Process? {
        lock.lock()
        defer { lock.unlock() }
        return child
    }

    private static func setChild(_ process: Process?) {
        lock.lock()
        child = process
        lock.unlock()
    }

    private static func replaceLogHandle(_ next: FileHandle) {
        lock.lock()
        let previous = logHandle
        logHandle = next
        lock.unlock()
        try? previous?.close()
    }

    private static func startupFailureMessage() -> String {
        let detail = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
        if detail.contains("in use") || detail.contains("EADDRINUSE") {
            return "无法启动独立 OpenCode 服务。端口 \(port) 已被占用。"
        }
        let cause = detail
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { line in
                (line.contains("Error") || line.contains("error")) && !line.hasPrefix("at ")
            }
        if let cause, !cause.isEmpty {
            return "无法启动独立 OpenCode 服务。\(cause)"
        }
        return "无法启动独立 OpenCode 服务。"
    }

    private static func standalonePassword() -> String {
        if let existing = loadPassword(), !existing.isEmpty {
            return existing
        }
        let password = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        savePassword(password)
        return password
    }

    private static var supportRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("app.xbot", isDirectory: true)
    }

    private static var stateURL: URL {
        supportRoot.appendingPathComponent("standalone.json")
    }

    private static var logURL: URL {
        supportRoot.appendingPathComponent("standalone.log")
    }

    private static func loadPassword() -> String? {
        guard let data = try? Data(contentsOf: stateURL),
              let json = JSONValue.object(data) else {
            return nil
        }
        return JSONValue.string(json, "password")
    }

    private static func savePassword(_ password: String) {
        try? FileManager.default.createDirectory(at: supportRoot, withIntermediateDirectories: true)
        let payload = ["password": password]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }

    private static func ping(_ endpoint: OpenCodeEndpoint) async -> Bool {
        var request = URLRequest(url: endpoint.url.appending(path: "api/info"))
        request.timeoutInterval = 3
        request.setValue(endpoint.basicAuthHeader, forHTTPHeaderField: "Authorization")
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    private static func isLaunchable(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue else { return false }
        return FileManager.default.isExecutableFile(atPath: path)
    }

    private static func run(_ launchPath: String, _ arguments: [String], extraPATH: [String] = []) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        let extra = extraPATH.joined(separator: ":")
        if let path = env["PATH"], !extra.isEmpty {
            env["PATH"] = extra + ":" + path
        } else if !extra.isEmpty {
            env["PATH"] = extra
        }
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }

    private static func pause(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

extension OpenCodeEndpoint {
    var basicAuthHeader: String {
        let raw = "\(username):\(password)"
        return "Basic \(Data(raw.utf8).base64EncodedString())"
    }
}

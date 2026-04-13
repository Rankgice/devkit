import Foundation

/// Manages starting, stopping, and monitoring service processes.
@Observable
final class ProcessManager {
    private let appState: AppState
    private let logWriteQueue = DispatchQueue(label: "com.ecs.devkit.logs")

    init(appState: AppState) {
        self.appState = appState
    }

    // MARK: - Launch All

    func launchAll() async {
        await MainActor.run {
            appState.isLaunching = true
            appState.lastError = nil
        }
        defer { Task { @MainActor in appState.isLaunching = false } }

        let allocated = appState.allocatePorts()

        // 1. Check port conflicts
        let conflicts = PortAllocator.checkConflicts(services: allocated)
        if !conflicts.isEmpty {
            for conflict in conflicts {
                log("⚠️ Port conflict: \(conflict)")
            }
        }

        // 2. Generate backend config
        let backendNames = appState.runtimeBackendServices.map(\.name)
        do {
            try ConfigGenerator.generateBackendConfig(
                polarisRoot: appState.polarisRoot,
                services: backendNames
            )
            log("✓ Backend config generated")
        } catch {
            let msg = "Config generation failed: \(error.localizedDescription)"
            log("✗ \(msg)")
            await MainActor.run { appState.lastError = msg }
            return
        }

        // 3. Load debug env
        let debugEnv: [String: String]
        do {
            debugEnv = try ConfigGenerator.loadDebugEnv(polarisRoot: appState.polarisRoot)
        } catch {
            let msg = "Failed to load debug.env: \(error.localizedDescription)"
            log("✗ \(msg)")
            await MainActor.run { appState.lastError = msg }
            return
        }

        // 4. Start backend services
        for svc in appState.runtimeBackendServices {
            guard let config = allocated[svc.id] else { continue }
            await startBackendService(config: config, debugEnv: debugEnv)
        }

        // 5. Generate VS Code attach launch.json for dlv mode
        if appState.runMode == .dlvDebug {
            generateVSCodeAttachConfig(allocated: allocated)
        }

        // 6. Write frontend env and start frontend
        let portalHTTPPort = appState.portalHTTPPort
        for svc in appState.selectedFrontendServices {
            guard let frontendRoot = appState.frontendRoot(for: svc.id) else { continue }
            do {
                try ConfigGenerator.writeFrontendEnv(
                    frontendRoot: frontendRoot,
                    portalHTTPPort: portalHTTPPort
                )
            } catch {
                log("✗ Failed to write \(svc.id) .env: \(error.localizedDescription)")
            }
            await startFrontendService(svc: svc, frontendRoot: frontendRoot)
        }
    }

    // MARK: - Stop All

    func stopAll() async {
        await MainActor.run { appState.isStopping = true }
        defer { Task { @MainActor in appState.isStopping = false } }

        let states = Array(appState.serviceStates.values)
        await withTaskGroup(of: Void.self) { group in
            for state in states {
                group.addTask { [self] in
                    await self.stopProcessAsync(state)
                }
            }
        }
        log("All services stopped")
    }

    // MARK: - Single service control

    func stopService(_ serviceID: String) {
        let runtimeServiceID = appState.runtimeServiceID(for: serviceID)
        guard let state = appState.serviceStates[runtimeServiceID] else { return }
        Task { await stopProcessAsync(state) }
    }

    func restartService(_ serviceID: String) async {
        let runtimeServiceID = appState.runtimeServiceID(for: serviceID)
        if let state = appState.serviceStates[runtimeServiceID] {
            await stopProcessAsync(state)
        }
        try? await Task.sleep(for: .milliseconds(500))

        let allocated = appState.allocatePorts()
        let svc = appState.runtimeService(for: serviceID)
        guard let svc else { return }

        if svc.kind == .backend {
            let debugEnv = (try? ConfigGenerator.loadDebugEnv(polarisRoot: appState.polarisRoot)) ?? [:]
            if let config = allocated[svc.id] {
                await startBackendService(config: config, debugEnv: debugEnv)
            }
        } else {
            guard let root = appState.frontendRoot(for: svc.id) else { return }
            await startFrontendService(svc: svc, frontendRoot: root)
        }
    }

    // MARK: - Private

    private func startBackendService(config: ServiceConfig, debugEnv: [String: String]) async {
        let state = await MainActor.run { getOrCreateState(config.id) }
        let logFileURL = serviceLogFileURL(for: config.id)
        await MainActor.run {
            state.status = .starting
            state.httpPort = config.httpPort
            state.grpcPort = config.grpcPort
            state.logFileURL = logFileURL
        }
        startLogSession(serviceID: config.id, logFileURL: logFileURL)

        var env = ShellRunner.enrichedEnvironment
        for (k, v) in debugEnv { env[k] = v }
        env["GOWORK"] = "\(appState.polarisRoot)/go.work"

        let cwd = "\(appState.polarisRoot)/\(config.name)"
        let logWriteQueue = self.logWriteQueue

        do {
            let process: Process
            switch appState.runMode {
            case .dlvDebug:
                guard let dlvPath = ShellRunner.which("dlv") else {
                    await MainActor.run {
                        state.status = .error
                        appendServiceLog(state, "✗ dlv not found in PATH")
                    }
                    return
                }
                await MainActor.run { state.dlvPort = config.dlvPort }
                process = try ShellRunner.startStreaming(
                    executable: dlvPath,
                    arguments: [
                        "debug", "./cmd/\(config.name)",
                        "--headless",
                        "--continue",
                        "--listen=:\(config.dlvPort)",
                        "--api-version=2",
                        "--accept-multiclient",
                    ],
                    cwd: cwd,
                    environment: env,
                    onStdout: { [weak state, logWriteQueue] line in
                        DispatchQueue.main.async {
                            guard let state else { return }
                            state.appendLog(line)
                            guard let logFileURL = state.logFileURL else { return }
                            Self.appendLogLine(line, to: logFileURL, using: logWriteQueue)
                        }
                    },
                    onStderr: { [weak state, logWriteQueue] line in
                        DispatchQueue.main.async {
                            guard let state else { return }
                            state.appendLog(line)
                            guard let logFileURL = state.logFileURL else { return }
                            Self.appendLogLine(line, to: logFileURL, using: logWriteQueue)
                        }
                    },
                    onExit: { [weak state] code in
                        DispatchQueue.main.async {
                            state?.status = code == 0 ? .stopped : .error
                            state?.pid = nil
                        }
                    }
                )
            case .goRun:
                guard let goPath = ShellRunner.which("go") else {
                    await MainActor.run {
                        state.status = .error
                        appendServiceLog(state, "✗ go not found in PATH")
                    }
                    return
                }
                process = try ShellRunner.startStreaming(
                    executable: goPath,
                    arguments: ["run", "./cmd/\(config.name)"],
                    cwd: cwd,
                    environment: env,
                    onStdout: { [weak state, logWriteQueue] line in
                        DispatchQueue.main.async {
                            guard let state else { return }
                            state.appendLog(line)
                            guard let logFileURL = state.logFileURL else { return }
                            Self.appendLogLine(line, to: logFileURL, using: logWriteQueue)
                        }
                    },
                    onStderr: { [weak state, logWriteQueue] line in
                        DispatchQueue.main.async {
                            guard let state else { return }
                            state.appendLog(line)
                            guard let logFileURL = state.logFileURL else { return }
                            Self.appendLogLine(line, to: logFileURL, using: logWriteQueue)
                        }
                    },
                    onExit: { [weak state] code in
                        DispatchQueue.main.async {
                            state?.status = code == 0 ? .stopped : .error
                            state?.pid = nil
                        }
                    }
                )
            }

            await MainActor.run {
                state.process = process
                state.pid = process.processIdentifier
                state.status = .running
                appendServiceLog(state, "▶ Started \(config.name) (pid: \(process.processIdentifier))")
                if appState.runMode == .dlvDebug {
                    appendServiceLog(state, "  dlv listening on :\(config.dlvPort) — attach in VS Code")
                }
                appendServiceLog(state, "  HTTP: \(config.httpPort)  gRPC: \(config.grpcPort)")
            }
            log("▶ \(config.name) started (pid: \(process.processIdentifier))")
        } catch {
            await MainActor.run {
                state.status = .error
                appendServiceLog(state, "✗ Failed to start: \(error.localizedDescription)")
            }
            log("✗ \(config.name) failed: \(error.localizedDescription)")
        }
    }

    private func startFrontendService(svc: ServiceConfig, frontendRoot: String) async {
        let state = await MainActor.run { getOrCreateState(svc.id) }
        let logFileURL = serviceLogFileURL(for: svc.id)
        await MainActor.run {
            state.status = .starting
            state.devPort = svc.devPort
            state.logFileURL = logFileURL
        }
        startLogSession(serviceID: svc.id, logFileURL: logFileURL)

        guard let pnpmPath = ShellRunner.which("pnpm") else {
            await MainActor.run {
                state.status = .error
                appendServiceLog(state, "✗ pnpm not found in PATH")
            }
            return
        }

        let env = ShellRunner.enrichedEnvironment
        let logWriteQueue = self.logWriteQueue

        do {
            let process = try ShellRunner.startStreaming(
                executable: pnpmPath,
                arguments: ["dev", "--port", "\(svc.devPort)"],
                cwd: frontendRoot,
                environment: env,
                onStdout: { [weak state, logWriteQueue] line in
                    DispatchQueue.main.async {
                        guard let state else { return }
                        state.appendLog(line)
                        guard let logFileURL = state.logFileURL else { return }
                        Self.appendLogLine(line, to: logFileURL, using: logWriteQueue)
                    }
                },
                onStderr: { [weak state, logWriteQueue] line in
                    DispatchQueue.main.async {
                        guard let state else { return }
                        state.appendLog(line)
                        guard let logFileURL = state.logFileURL else { return }
                        Self.appendLogLine(line, to: logFileURL, using: logWriteQueue)
                    }
                },
                onExit: { [weak state] code in
                    DispatchQueue.main.async {
                        state?.status = code == 0 ? .stopped : .error
                        state?.pid = nil
                    }
                }
            )
            await MainActor.run {
                state.process = process
                state.pid = process.processIdentifier
                state.status = .running
                appendServiceLog(state, "▶ \(svc.name) dev server on http://localhost:\(svc.devPort)")
            }
            log("▶ \(svc.name) started on port \(svc.devPort)")
        } catch {
            await MainActor.run {
                state.status = .error
                appendServiceLog(state, "✗ Failed: \(error.localizedDescription)")
            }
        }
    }

    private func stopProcessAsync(_ state: ServiceProcessState) async {
        guard let process = state.process, process.isRunning else {
            await MainActor.run {
                state.status = .stopped
                state.process = nil
            }
            return
        }

        await MainActor.run { state.status = .stopping }

        let pid = process.processIdentifier

        // Recursively find and kill all child processes (dlv spawns a compiled Go binary)
        let childPids = Self.findAllDescendants(of: pid)

        // Kill the entire process tree
        kill(-pid, SIGTERM)           // try process group
        process.terminate()           // SIGTERM to dlv itself
        for child in childPids {
            kill(child, SIGTERM)      // SIGTERM each child directly
        }

        // Wait on background thread, force kill if needed
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let deadline = Date().addingTimeInterval(3)
                while process.isRunning && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.1)
                }
                // Force kill anything still alive
                if process.isRunning {
                    kill(-pid, SIGKILL)
                    process.interrupt()
                }
                for child in childPids {
                    kill(child, SIGKILL)
                }
                process.waitUntilExit()
                continuation.resume()
            }
        }

        await MainActor.run {
            state.process = nil
            state.pid = nil
            state.status = .stopped
            appendServiceLog(state, "■ Stopped")
        }
    }

    /// Use pgrep to find all descendant PIDs of a given process.
    private static func findAllDescendants(of pid: Int32) -> [Int32] {
        // pgrep -P <pid> returns direct children; recurse to get all descendants
        var allPids: [Int32] = []
        var queue: [Int32] = [pid]

        while !queue.isEmpty {
            let parent = queue.removeFirst()
            guard let result = try? ShellRunner.run(
                executable: "/usr/bin/pgrep",
                arguments: ["-P", "\(parent)"]
            ), result.exitCode == 0 else { continue }

            let children = result.stdout
                .split(separator: "\n")
                .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }

            allPids.append(contentsOf: children)
            queue.append(contentsOf: children)
        }
        return allPids
    }

    private func getOrCreateState(_ serviceID: String) -> ServiceProcessState {
        if let existing = appState.serviceStates[serviceID] {
            return existing
        }
        let state = ServiceProcessState(serviceID: serviceID)
        state.logFileURL = serviceLogFileURL(for: serviceID)
        appState.serviceStates[serviceID] = state
        return state
    }

    private func serviceLogFileURL(for serviceID: String) -> URL {
        URL(fileURLWithPath: appState.polarisRoot)
            .appendingPathComponent(".local-debug/logs", isDirectory: true)
            .appendingPathComponent("\(serviceID).log", isDirectory: false)
    }

    private func startLogSession(serviceID: String, logFileURL: URL) {
        let ts = ISO8601DateFormatter().string(from: Date())
        Self.appendLogLine("\n=== [\(ts)] Starting \(serviceID) ===", to: logFileURL, using: logWriteQueue)
    }

    private func appendServiceLog(_ state: ServiceProcessState, _ line: String) {
        state.appendLog(line)
        guard let logFileURL = state.logFileURL else { return }
        Self.appendLogLine(line, to: logFileURL, using: logWriteQueue)
    }

    private static func appendLogLine(_ line: String, to url: URL, using queue: DispatchQueue) {
        let text = line.hasSuffix("\n") ? line : line + "\n"
        queue.async {
            do {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let data = Data(text.utf8)
                if FileManager.default.fileExists(atPath: url.path) {
                    let handle = try FileHandle(forWritingTo: url)
                    defer { try? handle.close() }
                    try handle.seekToEnd()
                    try handle.write(contentsOf: data)
                } else {
                    try data.write(to: url, options: .atomic)
                }
            } catch {
                print("[ECS DevKit] ✗ Failed to write log file at \(url.path): \(error.localizedDescription)")
            }
        }
    }

    // MARK: - VS Code launch.json generation

    /// Generate .vscode/launch.json with attach configs for all running dlv services.
    private func generateVSCodeAttachConfig(allocated: [String: ServiceConfig]) {
        let backendServices = appState.runtimeBackendServices
        var configurations: [[String: Any]] = []
        var compoundNames: [String] = []

        for svc in backendServices {
            guard let config = allocated[svc.id] else { continue }
            let name = "Attach: \(svc.name) (dlv:\(config.dlvPort))"
            compoundNames.append(name)
            configurations.append([
                "name": name,
                "type": "go",
                "request": "attach",
                "mode": "remote",
                "remotePath": "\(appState.polarisRoot)/\(svc.name)",
                "port": config.dlvPort,
                "host": "127.0.0.1",
                "cwd": "\(appState.polarisRoot)/\(svc.name)",
            ])
        }

        var launch: [String: Any] = [
            "version": "0.2.0",
            "configurations": configurations,
        ]

        if compoundNames.count > 1 {
            launch["compounds"] = [[
                "name": "Attach: All services",
                "configurations": compoundNames,
            ]]
        }

        do {
            let data = try JSONSerialization.data(withJSONObject: launch, options: [.prettyPrinted, .sortedKeys])
            let launchPath = "\(appState.polarisRoot)/.vscode/launch.json"
            try FileManager.default.createDirectory(
                atPath: "\(appState.polarisRoot)/.vscode",
                withIntermediateDirectories: true
            )
            try data.write(to: URL(fileURLWithPath: launchPath))
            log("✓ VS Code launch.json generated with attach configs")
        } catch {
            log("✗ Failed to write launch.json: \(error.localizedDescription)")
        }
    }

    private func log(_ message: String) {
        print("[ECS DevKit] \(message)")
    }
}

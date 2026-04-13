import Foundation

/// Low-level wrapper around Foundation.Process with stdout/stderr streaming.
enum ShellRunner {

    struct Result {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    /// Cached user shell PATH (resolved once on first use).
    private static let userPATH: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        // Try multiple strategies to get the user's full PATH
        let strategies: [(String, [String])] = [
            // Interactive shell sources .zshrc (where nvm/pyenv/etc are configured)
            ("/bin/zsh", ["-ic", "echo $PATH"]),
            // Login shell sources .zprofile
            ("/bin/zsh", ["-lc", "echo $PATH"]),
            // macOS path_helper
            ("/usr/libexec/path_helper", ["-s"]),
        ]

        for (exe, args) in strategies {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: exe)
            process.arguments = args
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { continue }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                var output = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                // path_helper outputs: PATH="..."; export PATH;
                if output.hasPrefix("PATH=\"") {
                    output = String(output.dropFirst(6).prefix(while: { $0 != "\"" }))
                }

                // Take only the last line (skip any shell startup messages)
                if let lastLine = output.split(separator: "\n").last {
                    output = String(lastLine)
                }

                if !output.isEmpty && output.contains("/bin") {
                    // Append common tool directories that might be missing
                    let extras = [
                        "\(home)/go/bin",
                        "\(home)/.local/bin",
                        "/opt/homebrew/bin",
                        "/usr/local/go/bin",
                        "/usr/local/bin",
                    ]
                    let existing = Set(output.split(separator: ":").map(String.init))
                    for extra in extras where !existing.contains(extra) {
                        if FileManager.default.fileExists(atPath: extra) {
                            output += ":\(extra)"
                        }
                    }
                    return output
                }
            } catch { continue }
        }

        // Last resort: manually construct from known locations + glob for nvm
        var paths = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/local/go/bin",
            "\(home)/go/bin",
            "\(home)/.local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]

        // Try to find nvm node path
        let nvmDir = "\(home)/.nvm/versions/node"
        if let nodes = try? FileManager.default.contentsOfDirectory(atPath: nvmDir) {
            if let latest = nodes.sorted().last {
                paths.insert("\(nvmDir)/\(latest)/bin", at: 0)
            }
        }

        return paths.filter { FileManager.default.fileExists(atPath: $0) }.joined(separator: ":")
    }()

    /// Full environment with user PATH merged in.
    static var enrichedEnvironment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = userPATH
        return env
    }

    /// Run a command synchronously and return the result.
    static func run(
        executable: String,
        arguments: [String] = [],
        cwd: String? = nil,
        environment: [String: String]? = nil
    ) throws -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        process.environment = environment ?? enrichedEnvironment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        process.waitUntilExit()

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()

        return Result(
            exitCode: process.terminationStatus,
            stdout: String(data: stdoutData, encoding: .utf8) ?? "",
            stderr: String(data: stderrData, encoding: .utf8) ?? ""
        )
    }

    /// Resolve the full path of a command using the user's PATH.
    static func which(_ command: String) -> String? {
        // Search directly in PATH directories (faster and works without shell)
        for dir in userPATH.split(separator: ":") {
            let path = "\(dir)/\(command)"
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    /// Start a long-running process with streaming output.
    static func startStreaming(
        executable: String,
        arguments: [String] = [],
        cwd: String? = nil,
        environment: [String: String]? = nil,
        onStdout: @escaping (String) -> Void,
        onStderr: @escaping (String) -> Void,
        onExit: @escaping (Int32) -> Void
    ) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        // Always merge user PATH into the environment
        var env = environment ?? enrichedEnvironment
        if env["PATH"] == nil || env["PATH"] == ProcessInfo.processInfo.environment["PATH"] {
            env["PATH"] = userPATH
        }
        process.environment = env

        process.qualityOfService = .userInitiated

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else { return }
            onStdout(line)
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else { return }
            onStderr(line)
        }

        process.terminationHandler = { proc in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            onExit(proc.terminationStatus)
        }

        try process.run()
        setpgid(process.processIdentifier, process.processIdentifier)

        return process
    }
}

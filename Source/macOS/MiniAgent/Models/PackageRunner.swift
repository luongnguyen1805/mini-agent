import Foundation

enum PackageRunner: String, CaseIterable, Sendable {
    case claude
    case codex

    var title: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }

    var unavailableMessage: String {
        "\(title) is not available. Install it and sign in to run this agent."
    }
}

/// What a run gives the package in its workspace INPUT/.
enum RunInput: Sendable {
    /// Folder Interface: the files of the user INPUT folder.
    case userFolder
    /// Text Editor Interface: the entered text, written as "{yyyy-MM-dd}.txt".
    case text(String)
}

/// One run of an installed package (Folder or Text Editor Interface):
/// Prepare Input → Run Agent → Return Output.
struct FolderRun {
    /// Package files in OUTPUT/ that are for the App, never returned to the user.
    static let internalOutputs: Set<String> = ["workflow.html", "workflow.log"]

    let workspace: URL
    let userFolder: UserFolder
    let runner: PackageRunner
    let source: RunInput

    init(package: AgentPackage, runner: PackageRunner, source: RunInput) {
        self.runner = runner
        self.source = source
        workspace = package.workspace
        userFolder = UserFolder(package: package)
    }

    var input: URL { workspace.appending(path: "INPUT", directoryHint: .isDirectory) }
    var output: URL { workspace.appending(path: "OUTPUT", directoryHint: .isDirectory) }
    var workflowLog: URL { output.appending(path: "workflow.log", directoryHint: .notDirectory) }

    /// The app runner has no terminal. Codex uses the same prompt as the terminal script.
    var command: String {
        switch runner {
        case .claude:
            "exec /bin/bash \"$PWD/claude.sh\" -p"
        case .codex:
            """
            exec codex -c 'approval_policy="never"' exec --sandbox workspace-write --skip-git-repo-check \
                'Follow instructions in Plan.md and AGENTS.md.'
            """
        }
    }

    /// Step 1: empties INPUT/ and OUTPUT/, then fills INPUT/ with the files of the user INPUT folder
    /// (Folder Interface) or with the entered text as "{yyyy-MM-dd}.txt", date of Start in local time
    /// (Text Editor Interface).
    func prepareInput() async throws {
        let fileManager = FileManager.default
        let requiredFile = runner == .claude ? "claude.sh" : "Plan.md"
        guard fileManager.fileExists(atPath: workspace.appending(path: requiredFile).path) else {
            throw RunError.missingPackageFile(requiredFile)
        }
        var files: [URL] = []
        switch source {
        case .userFolder:
            try userFolder.create()
            files = Self.items(in: userFolder.input, filesOnly: true)
            guard !files.isEmpty else { throw RunError.noInput }
        case .text(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw RunError.noText }
        }

        for folder in [input, output] {
            if fileManager.fileExists(atPath: folder.path) {
                try fileManager.removeItem(at: folder)
            }
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        switch source {
        case .userFolder:
            for file in files {
                try fileManager.copyItem(at: file, to: input.appending(path: file.lastPathComponent))
            }
        case .text(let text):
            let file = input.appending(path: "\(Self.dayStamp(for: Date())).txt", directoryHint: .notDirectory)
            try Data(text.utf8).write(to: file, options: .atomic)
        }
    }

    /// Outputs of a finished runner: success needs exit code 0 and `STATUS: Success` in
    /// OUTPUT/workflow.log; the Folder Interface also needs at least one Output.
    func outputs(exitCode: Int32, log: URL) throws -> [URL] {
        guard exitCode == 0 else { throw RunError.runnerFailed(exitCode, log: log) }
        let status = workflowStatus()
        guard status?.caseInsensitiveCompare("Success") == .orderedSame else {
            throw RunError.workflowFailed(status)
        }
        let outputs = Self.items(in: output, filesOnly: false)
            .filter { !Self.internalOutputs.contains($0.lastPathComponent) }
        if case .userFolder = source, outputs.isEmpty { throw RunError.noOutput }
        return outputs
    }

    /// Step 3: copies the Outputs into the user OUTPUT folder; a name clash keeps both ("report 2.docx").
    /// Without Outputs nothing is copied and no user folder is created.
    func returnOutput(_ outputs: [URL]) async throws {
        guard !outputs.isEmpty else { return }
        try userFolder.create()
        for item in outputs {
            try FileManager.default.copyItem(at: item, to: Self.uniqueDestination(for: item.lastPathComponent, in: userFolder.output))
        }
    }

    /// Value of the `STATUS:` line in OUTPUT/workflow.log.
    func workflowStatus() -> String? {
        guard let text = try? String(contentsOf: workflowLog, encoding: .utf8) else { return nil }
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.uppercased().hasPrefix("STATUS:") {
                return trimmed.dropFirst("STATUS:".count).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    /// "yyyy-MM-dd" of `date` in the current time zone, Gregorian calendar.
    static func dayStamp(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// Visible items directly in a folder, by name.
    private static func items(in folder: URL, filesOnly: Bool) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls
            .filter { !filesOnly || (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func uniqueDestination(for name: String, in folder: URL) -> URL {
        let first = folder.appending(path: name)
        guard FileManager.default.fileExists(atPath: first.path) else { return first }
        let base = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        var number = 2
        while true {
            let candidate = pathExtension.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(pathExtension)"
            let url = folder.appending(path: candidate)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            number += 1
        }
    }
}

enum RunError: LocalizedError {
    case missingPackageFile(String)
    case noInput
    case noText
    case runnerFailed(Int32, log: URL)
    case workflowFailed(String?)
    case noOutput

    var errorDescription: String? {
        switch self {
        case .missingPackageFile(let name): "The package has no \(name)."
        case .noInput: "The INPUT folder has no files."
        case .noText: "Enter text to run."
        case .runnerFailed(let code, let log):
            runnerFailureMessage(code: code, log: log)
        case .workflowFailed(let status): status.map { "The workflow reported \($0)." } ?? "The workflow reported no status."
        case .noOutput: "The workflow produced no output files."
        }
    }

    private func runnerFailureMessage(code: Int32, log: URL) -> String {
        let summary = "The agent exited with code \(code)."
        let logLocation = "Log: \(log.path)"
        guard let handle = try? FileHandle(forReadingFrom: log) else { return summary }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4096),
              let error = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
                .first(where: { $0.lowercased().hasPrefix("error:") }) else {
            return "\(summary)\n\(logLocation)"
        }
        return "\(summary) \(error)\n\(logLocation)"
    }
}

/// A runner started in its own process group, so Stop ends the agent and its child processes.
final class RunnerProcess: @unchecked Sendable {
    private static let codexConfigLock = NSLock()
    private static let claudeConfigLock = NSLock()
    let pid: pid_t

    private init(pid: pid_t) {
        self.pid = pid
    }

    /// Environment for a login shell launched from a GUI app: PATH also covers the usual
    /// install places of platform agents (Claude Code, Homebrew).
    static var environment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        environment["PATH"] = ([environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"] + extra).joined(separator: ":")
        return environment
    }

    /// Whether `agent` (e.g. "claude") can be found by a login shell.
    static func isAvailable(_ agent: String) async -> Bool {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(filePath: "/bin/zsh")
            process.arguments = ["-l", "-c", "command -v \(agent)"]
            process.environment = environment
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: false)
            }
        }
    }

    /// Use Codex's config writer so existing TOML tables and settings are preserved.
    static func trustCodexWorkspace(_ workspace: URL) async throws {
        try await Task.detached(priority: .utility) {
            codexConfigLock.lock()
            defer { codexConfigLock.unlock() }

            struct ConfigError: LocalizedError {
                let reason: String
                var errorDescription: String? { "Could not save Codex folder trust: \(reason)" }
            }

            let process = Process()
            let input = Pipe()
            let output = Pipe()
            process.executableURL = URL(filePath: "/bin/zsh")
            process.arguments = ["-l", "-c", "exec codex app-server"]
            process.environment = environment
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            defer {
                try? input.fileHandleForWriting.close()
                if process.isRunning { process.terminate() }
            }

            func send(_ message: [String: Any]) throws {
                var data = try JSONSerialization.data(withJSONObject: message)
                data.append(0x0A)
                try input.fileHandleForWriting.write(contentsOf: data)
            }

            var pending = Data()
            func receive(id: Int) throws {
                let handle = output.fileHandleForReading
                let deadline = ProcessInfo.processInfo.systemUptime + 10
                while ProcessInfo.processInfo.systemUptime < deadline {
                    while let newline = pending.firstIndex(of: 0x0A) {
                        let line = Data(pending[..<newline])
                        pending.removeSubrange(...newline)
                        guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                              message["id"] as? Int == id else { continue }
                        if let error = message["error"] as? [String: Any] {
                            throw ConfigError(reason: error["message"] as? String ?? "Codex rejected the request.")
                        }
                        guard message["result"] != nil else {
                            throw ConfigError(reason: "Codex returned an invalid response.")
                        }
                        return
                    }
                    var descriptor = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
                    let ready = poll(&descriptor, 1, 250)
                    if ready < 0 && errno == EINTR { continue }
                    guard ready >= 0 else { throw ConfigError(reason: "Could not read the Codex response.") }
                    guard ready > 0 else { continue }
                    let chunk = handle.availableData
                    guard !chunk.isEmpty else { throw ConfigError(reason: "Codex app-server exited.") }
                    pending.append(chunk)
                }
                throw ConfigError(reason: "Codex app-server did not respond in time.")
            }

            try send([
                "id": 1, "method": "initialize",
                "params": ["clientInfo": ["name": "mini_agent", "version": "1.0"]]
            ])
            try receive(id: 1)
            try send(["method": "initialized"])
            let projectPath = workspace.resolvingSymlinksInPath().path
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            try send([
                "id": 2, "method": "config/value/write",
                "params": [
                    "keyPath": "projects.\"\(projectPath)\".trust_level",
                    "mergeStrategy": "replace",
                    "value": "trusted"
                ]
            ])
            try receive(id: 2)
        }.value
    }

    /// Marks the workspace as trusted in Claude Code's user config (`.claude.json`), keeping every
    /// other setting. Claude Code has no config writer, so the file is edited directly: nothing is
    /// written when the folder is already trusted, otherwise the file is replaced atomically.
    static func trustClaudeWorkspace(_ workspace: URL) async throws {
        try await Task.detached(priority: .utility) {
            claudeConfigLock.lock()
            defer { claudeConfigLock.unlock() }

            struct ConfigError: LocalizedError {
                let reason: String
                var errorDescription: String? { "Could not save Claude Code folder trust: \(reason)" }
            }

            let fileManager = FileManager.default
            let configDirectory = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"]
                .map { URL(filePath: $0, directoryHint: .isDirectory) }
                ?? fileManager.homeDirectoryForCurrentUser
            // A symlinked config (dotfiles) is updated at its target, not replaced by a regular file.
            let configFile = configDirectory
                .appending(path: ".claude.json", directoryHint: .notDirectory)
                .resolvingSymlinksInPath()
            let projectPath = workspace.resolvingSymlinksInPath().path

            var config: [String: Any] = [:]
            var permissions = 0o600
            if fileManager.fileExists(atPath: configFile.path) {
                let data = try Data(contentsOf: configFile)
                guard let object = try? JSONSerialization.jsonObject(with: data),
                      let dictionary = object as? [String: Any] else {
                    throw ConfigError(reason: "\(configFile.path) is not a JSON object.")
                }
                config = dictionary
                if let mode = try fileManager.attributesOfItem(atPath: configFile.path)[.posixPermissions] as? Int {
                    permissions = mode
                }
            }

            var projects = config["projects"] as? [String: Any] ?? [:]
            var project = projects[projectPath] as? [String: Any] ?? [:]
            if project["hasTrustDialogAccepted"] as? Bool == true { return }
            project["hasTrustDialogAccepted"] = true
            projects[projectPath] = project
            config["projects"] = projects

            let data = try JSONSerialization.data(
                withJSONObject: config,
                options: [.prettyPrinted, .withoutEscapingSlashes]
            )
            let temporary = configFile.deletingLastPathComponent()
                .appending(path: ".claude.json.mini-agent-\(UUID().uuidString)", directoryHint: .notDirectory)
            guard fileManager.createFile(
                atPath: temporary.path,
                contents: data,
                attributes: [.posixPermissions: permissions]
            ) else {
                throw ConfigError(reason: "Could not write next to \(configFile.path).")
            }
            guard rename(temporary.path, configFile.path) == 0 else {
                let reason = String(cString: strerror(errno))
                try? fileManager.removeItem(at: temporary)
                throw ConfigError(reason: reason)
            }
        }.value
    }

    /// Runs `command` with a login zsh in `workingDirectory`; stdout and stderr go to `log`.
    static func launch(_ command: String, in workingDirectory: URL, log: URL) throws -> RunnerProcess {
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        posix_spawn_file_actions_addchdir_np(&fileActions, workingDirectory.path)
        posix_spawn_file_actions_addopen(&fileActions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&fileActions, 1, log.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        posix_spawn_file_actions_adddup2(&fileActions, 1, 2)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // New process group (pgid = pid); no other descriptors of the app leak into the runner.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)

        // Typed String arrays first; inferring the literal from strdup's parameter fails to compile.
        let argumentStrings: [String] = ["/bin/zsh", "-l", "-c", command]
        let environmentStrings: [String] = Self.environment.map { "\($0.key)=\($0.value)" }
        let arguments: [UnsafeMutablePointer<CChar>?] = argumentStrings.map { strdup($0) } + [nil]
        let environment: [UnsafeMutablePointer<CChar>?] = environmentStrings.map { strdup($0) } + [nil]
        defer {
            arguments.forEach { free($0) }
            environment.forEach { free($0) }
        }

        var pid: pid_t = 0
        let result = posix_spawn(&pid, "/bin/zsh", &fileActions, &attributes, arguments, environment)
        guard result == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: result) ?? .EIO)
        }
        return RunnerProcess(pid: pid)
    }

    /// Waits for the runner to exit; returns its exit code, or 128 + signal when it was killed.
    func waitForExit() async -> Int32 {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { [pid] in
                var status: Int32 = 0
                while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
                let signal = status & 0x7f
                continuation.resume(returning: signal == 0 ? (status >> 8) & 0xff : 128 + signal)
            }
        }
    }

    /// Ends the runner CLI and every descendant, also those that moved to another process group:
    /// SIGTERM now, SIGKILL after 2 seconds. The tree is captured before signalling because
    /// orphaned processes are re-parented to launchd once the runner exits.
    func stop() {
        let tree = Self.descendants(of: pid)
        let runnerStarted = Self.startTime(of: pid)
        kill(-pid, SIGTERM)
        for process in tree { kill(process.pid, SIGTERM) }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { [pid] in
            kill(-pid, SIGKILL)
            // Processes started after the snapshot, only while the runner itself is still alive.
            let late = runnerStarted != nil && Self.startTime(of: pid) == runnerStarted
                ? Self.descendants(of: pid) : []
            for process in tree + late {
                // Skip a PID that was reused by an unrelated process after its original exited.
                guard Self.startTime(of: process.pid) == process.started else { continue }
                kill(process.pid, SIGKILL)
            }
        }
    }

    private struct ProcessID: Equatable, Sendable {
        let pid: pid_t
        let started: Int64
    }

    /// Snapshot of the process table.
    private static func processTable() -> [kinfo_proc] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        // Room for processes started between the two calls.
        var table = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
        size = table.count * stride
        guard sysctl(&mib, u_int(mib.count), &table, &size, nil, 0) == 0 else { return [] }
        return Array(table.prefix(size / stride))
    }

    private static func started(_ process: kinfo_proc) -> Int64 {
        // `p_starttime` is a C macro for this union member; Swift does not import it.
        let time = process.kp_proc.p_un.__p_starttime
        return Int64(time.tv_sec) * 1_000_000 + Int64(time.tv_usec)
    }

    /// All processes below `root`, found through parent PIDs.
    private static func descendants(of root: pid_t) -> [ProcessID] {
        let table = processTable()
        var children: [pid_t: [kinfo_proc]] = [:]
        for process in table where process.kp_proc.p_pid != process.kp_eproc.e_ppid {
            children[process.kp_eproc.e_ppid, default: []].append(process)
        }
        var result: [ProcessID] = []
        var queue = [root]
        while let parent = queue.popLast() {
            for child in children[parent] ?? [] {
                result.append(ProcessID(pid: child.kp_proc.p_pid, started: started(child)))
                queue.append(child.kp_proc.p_pid)
            }
        }
        return result
    }

    /// Start time of a running process; nil when it is gone.
    private static func startTime(of pid: pid_t) -> Int64? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var process = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, u_int(mib.count), &process, &size, nil, 0) == 0, size > 0 else { return nil }
        return started(process)
    }
}

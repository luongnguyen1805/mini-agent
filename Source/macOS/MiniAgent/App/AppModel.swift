import AppKit
import Foundation
import Observation

/// UI state for the app: Registry catalog, installed packages, selection and run status.
/// The catalog combines local and hosted Registries. Installed packages come from App DATA Packages/.
/// Runs execute the package runner (`FolderRun`, `RunnerProcess`).
/// Text Editor Interface drafts are kept per package while the app runs.
@MainActor
@Observable
final class AppModel {
    var selectedTab: SidebarTab = .agents
    var selectedAgentID: AgentPackage.ID?
    var selectedStoreID: StoreListing.ID?
    var searchText = ""
    /// Message of the last failed install or remove, shown as an alert.
    var errorMessage: String?

    /// Packages listed by the Registry Index.
    private(set) var catalog: [StoreListing] = []
    /// Packages installed in App DATA.
    private(set) var installedPackages: [AgentPackage] = []
    private(set) var registryErrors: [RegistrySource: String] = [:]
    private(set) var installingIDs: Set<AgentPackage.ID> = []
    /// Text Editor Interface text per package; kept after Run for Run Again.
    var drafts: [AgentPackage.ID: String] = [:]

    private let registry: LocalRegistry
    private let remoteRegistry: RemoteRegistry
    private let store: PackageStore
    private var isReloading = false
    private var runs: [AgentPackage.ID: WorkflowRun] = [:]
    private var processes: [AgentPackage.ID: RunnerProcess] = [:]
    /// Token of each package's current run. A stopped run loses its token and stops updating state.
    private var runTokens: [AgentPackage.ID: UUID] = [:]

    /// Availability by runner. A missing entry means the check has yet to complete.
    private(set) var runnerAvailability: [PackageRunner: Bool] = [:]

    init(registry: LocalRegistry = .standard, remoteRegistry: RemoteRegistry = .standard, store: PackageStore = .standard) {
        self.registry = registry
        self.remoteRegistry = remoteRegistry
        self.store = store
    }

    var registryPath: String { registry.displayPath }

    var selectedAgent: AgentPackage? {
        installedPackages.first { $0.id == selectedAgentID }
    }

    var selectedStoreListing: StoreListing? {
        catalog.first { $0.id == selectedStoreID }
    }

    func isInstalled(_ package: AgentPackage) -> Bool {
        installedPackages.contains { $0.id == package.id }
    }

    func isInstalling(_ package: AgentPackage) -> Bool {
        installingIDs.contains(package.id)
    }

    // MARK: Registry and installed packages

    /// Reads both Registry indexes and the installed package folders again.
    func reload() async {
        guard !isReloading else { return }
        isReloading = true
        defer { isReloading = false }

        async let hosted = remoteRegistry.load()
        let localEntries: [RegistryEntry]
        let localError: String?
        do {
            localEntries = try await Task.detached(priority: .userInitiated) { [registry] in
                try registry.load()
            }.value
            localError = nil
        } catch {
            localEntries = []
            localError = error.localizedDescription
        }
        let remoteEntries: [RegistryEntry]
        let remoteError: String?
        do {
            remoteEntries = try await hosted
            remoteError = nil
        } catch {
            remoteEntries = []
            remoteError = error.localizedDescription
        }
        registryErrors[.local] = localError
        registryErrors[.hosted] = remoteError
        let listings = localEntries.map { listing(for: $0, source: .local) }
            + remoteEntries.map { listing(for: $0, source: .hosted) }
        if catalog != listings { catalog = listings }
        if let selectedStoreID, !listings.contains(where: { $0.id == selectedStoreID }) {
            self.selectedStoreID = nil
        }
        reloadInstalled()
        if selectedAgentID == nil {
            selectedAgentID = installedPackages.first?.id
        }
        async let claude = RunnerProcess.isAvailable(PackageRunner.claude.rawValue)
        async let codex = RunnerProcess.isAvailable(PackageRunner.codex.rawValue)
        let (claudeAvailable, codexAvailable) = await (claude, codex)
        let availability: [PackageRunner: Bool] = [.claude: claudeAvailable, .codex: codexAvailable]
        if runnerAvailability != availability { runnerAvailability = availability }
    }

    private func listing(for entry: RegistryEntry, source: RegistrySource) -> StoreListing {
        StoreListing(
            source: source,
            entry: entry,
            package: AgentPackage(
                id: entry.id,
                name: entry.name,
                summary: entry.description,
                version: entry.version,
                updateDescription: entry.updateDescription,
                manual: entry.manual.flatMap(registry.resolve).map(WebContent.url)
            )
        )
    }

    private func reloadInstalled() {
        let packages = store.installedKeys().map { key in
            let workspace = store.workspace(of: key)
            let manualFile = workspace.appending(path: "Manual.html", directoryHint: .notDirectory)
            let hasManual = FileManager.default.fileExists(atPath: manualFile.path)
            let manifest = PackageManifest(packageFolder: workspace)
            let id = manifest?.id == key ? key : "legacy:\(key)"
            let listing = catalog.filter { $0.package.id == id }.max { $0.entry.version < $1.entry.version }
            var package = AgentPackage(
                id: id,
                storageKey: key,
                name: manifest?.name ?? key,
                summary: manifest?.description ?? (hasManual ? ManualPage.description(at: manualFile) : nil) ?? "",
                version: manifest?.version,
                updateDescription: manifest?.updateDescription,
                manual: hasManual ? .url(manualFile) : listing?.package.manual
            )
            package.interface = manifest?.interface ?? .folder
            return package
        }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        if installedPackages != packages { installedPackages = packages }
    }

    func install(_ listing: StoreListing) async {
        let package = listing.package
        guard !isInstalling(package), state(of: package) != .running, processes[package.id] == nil else { return }
        guard let archive = registry.resolve(listing.entry.releaseArchive) else {
            errorMessage = "\(package.name) has no valid release-archive in \(LocalRegistry.indexName)."
            return
        }
        installingIDs.insert(package.id)
        defer { installingIDs.remove(package.id) }
        do {
            try await store.install(id: package.id, archive: archive)
        } catch {
            errorMessage = "\(package.name) could not be installed. \(error.localizedDescription)"
        }
        reloadInstalled()
    }

    /// Registry entry that updates an installed package: its version is newer than the installed one,
    /// or the installed version is unknown. nil when no update is available.
    func availableUpdate(for listing: StoreListing) -> RegistryEntry? {
        guard let installed = installedPackages.first(where: { $0.id == listing.package.id }) else {
            return nil
        }
        let entry = listing.entry
        if let version = installed.version, entry.version <= version { return nil }
        return entry
    }

    /// Reinstalls a package from its Registry archive; not during an active run.
    func update(_ listing: StoreListing) async {
        let package = listing.package
        guard availableUpdate(for: listing) != nil else { return }
        guard state(of: package) != .running, processes[package.id] == nil else {
            errorMessage = "Stop \(package.name) before updating it."
            return
        }
        await install(listing)
    }

    func uninstall(_ package: AgentPackage) {
        guard !isInstalling(package) else { return }
        guard state(of: package) != .running, processes[package.id] == nil else {
            errorMessage = "Stop \(package.name) before removing it."
            return
        }
        do {
            try store.remove(key: package.storageKey)
        } catch {
            errorMessage = "\(package.name) could not be removed. \(error.localizedDescription)"
        }
        runs[package.id] = nil
        drafts[package.id] = nil
        reloadInstalled()
        if selectedAgentID == package.id {
            selectedAgentID = nil
        }
    }

    /// Shows an installed package in the Agents tab.
    func open(_ package: AgentPackage) {
        guard isInstalled(package) else { return }
        searchText = ""
        selectedAgentID = package.id
        selectedTab = .agents
    }

    func filtered(_ packages: [AgentPackage]) -> [AgentPackage] {
        packages.filter(matchesSearch)
    }

    func matchesSearch(_ package: AgentPackage) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || package.name.localizedCaseInsensitiveContains(query)
            || package.summary.localizedCaseInsensitiveContains(query)
            || package.id.localizedCaseInsensitiveContains(query)
    }

    // MARK: Run status

    /// Latest run of a package. One active run per package: the run uses the package workspace.
    func run(of package: AgentPackage) -> WorkflowRun {
        runs[package.id] ?? WorkflowRun(stepCount: package.runSteps.count)
    }

    func state(of package: AgentPackage) -> RunState {
        run(of: package).state
    }

    func revealPackage(_ package: AgentPackage) {
        NSWorkspace.shared.activateFileViewerSelecting([store.workspace(of: package.storageKey)])
    }

    func canOpenRunTerminal(_ package: AgentPackage) -> Bool {
        state(of: package) == .running && processes[package.id] != nil
    }

    func openRunTerminal(_ package: AgentPackage) {
        guard canOpenRunTerminal(package) else { return }
        let workspace = NSWorkspace.shared
        guard let terminal = workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            errorMessage = "Terminal could not be found."
            return
        }

        let files = FileManager.default
        let launcher = files.temporaryDirectory.appending(
            path: "Mini Agent Run \(UUID().uuidString).command",
            directoryHint: .notDirectory
        )
        let packageFolder = store.workspace(of: package.storageKey)
        let log = store.runLog(of: package.storageKey)
        let script = """
        #!/bin/sh
        /bin/rm -f \(Self.shellQuoted(launcher.path))
        cd \(Self.shellQuoted(packageFolder.path)) || exit 1
        exec /usr/bin/tail -n +1 -f \(Self.shellQuoted(log.path))

        """

        do {
            try Data(script.utf8).write(to: launcher, options: .atomic)
            try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: launcher.path)
            workspace.open([launcher], withApplicationAt: terminal, configuration: .init()) { _, error in
                guard let error else { return }
                try? FileManager.default.removeItem(at: launcher)
                let message = error.localizedDescription
                Task { @MainActor in
                    self.errorMessage = "Could not open Terminal: \(message)"
                }
            }
        } catch {
            try? files.removeItem(at: launcher)
            errorMessage = "Could not prepare the Terminal window: \(error.localizedDescription)"
        }
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    func start(_ package: AgentPackage, runner: PackageRunner) {
        guard state(of: package) != .running, isInstalled(package), !isInstalling(package) else { return }
        guard processes[package.id] == nil else {
            errorMessage = "\(package.name) is still stopping. Try again in a moment."
            return
        }
        guard runnerAvailability[runner] == true else {
            errorMessage = runnerAvailability[runner] == nil
                ? "Still checking for \(runner.title). Try again in a moment."
                : runner.unavailableMessage
            return
        }
        let source: RunInput
        switch package.interface {
        case .folder:
            source = .userFolder
        case .textEditor:
            let text = drafts[package.id] ?? ""
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            source = .text(text)
        case .unsupported:
            errorMessage = package.interface.unsupportedMessage
            return
        }
        var run = WorkflowRun(stepCount: package.runSteps.count)
        run.statuses[0] = .running
        run.startedAt = Date()
        runs[package.id] = run
        let token = UUID()
        runTokens[package.id] = token
        Task { await perform(package, runner: runner, source: source, token: token) }
    }

    /// Stop: ends the runner and its child processes; the run becomes Failed.
    func stop(_ package: AgentPackage) {
        guard state(of: package) == .running else { return }
        runTokens[package.id] = nil
        processes[package.id]?.stop()
        update(package) { $0.fail("Stopped.") }
    }

    /// Steps of a run: Prepare Input, Run Agent, Return Output.
    private func perform(_ package: AgentPackage, runner: PackageRunner, source: RunInput, token: UUID) async {
        let folderRun = FolderRun(package: package, runner: runner, source: source)
        let isCurrent = { self.runTokens[package.id] == token }
        defer {
            if runTokens[package.id] == token {
                runTokens[package.id] = nil
            }
        }

        let log = store.runLog(of: package.storageKey)
        do {
            try await folderRun.prepareInput()
            guard isCurrent() else { return }
            update(package) { $0.advance(past: 0) }

            switch runner {
            case .claude:
                try await RunnerProcess.trustClaudeWorkspace(folderRun.workspace)
            case .codex:
                try await RunnerProcess.trustCodexWorkspace(folderRun.workspace)
            }
            guard isCurrent() else { return }
            let process = try RunnerProcess.launch(folderRun.command, in: folderRun.workspace, log: log)
            processes[package.id] = process
            let exitCode = await process.waitForExit()
            processes[package.id] = nil
            guard isCurrent() else { return }

            let outputs = try folderRun.outputs(exitCode: exitCode, log: log)
            update(package) { $0.advance(past: 1) }
            try await folderRun.returnOutput(outputs)
            guard isCurrent() else { return }
            update(package) { $0.advance(past: 2) }
        } catch {
            if isCurrent() { fail(package, error) }
        }
    }

    private func fail(_ package: AgentPackage, _ error: Error) {
        update(package) { $0.fail(error.localizedDescription) }
    }

    private func update(_ package: AgentPackage, _ change: (inout WorkflowRun) -> Void) {
        guard var run = runs[package.id] else { return }
        change(&run)
        runs[package.id] = run
    }
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case agents
    case stores

    var id: Self { self }

    var title: String {
        switch self {
        case .agents: "Agents"
        case .stores: "Stores"
        }
    }
}

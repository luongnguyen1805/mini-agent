import Foundation

/// App DATA "~/Library/Application Support/Mini Agent": installed packages and archive downloads.
/// Paths belong to the user running the app; installs and removals run as that user.
struct PackageStore {
    static let standard = PackageStore(
        root: URL.applicationSupportDirectory.appending(path: "Mini Agent", directoryHint: .isDirectory)
    )

    /// Files that must be at the root of a package archive.
    static let requiredFiles = ["claude.sh", "codex.sh", "AGENTS.md", PackageManifest.fileName]

    let root: URL

    var packagesFolder: URL { root.appending(path: "Packages", directoryHint: .isDirectory) }
    var downloadsFolder: URL { root.appending(path: "Downloads", directoryHint: .isDirectory) }
    var logsFolder: URL { root.appending(path: "Logs", directoryHint: .isDirectory) }

    /// Output of the latest run of a package: "Logs/{id}.log".
    func runLog(of key: String) -> URL {
        logsFolder.appending(path: "\(key).log", directoryHint: .notDirectory)
    }

    /// Installed package workspace: "Packages/{id}.agent".
    func workspace(of key: String) -> URL {
        packagesFolder.appending(path: "\(key).agent", directoryHint: .isDirectory)
    }

    /// Storage keys of installed packages: folders "{id}.agent" in Packages/, sorted.
    func installedKeys() -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: packagesFolder,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls
            .filter { $0.pathExtension == "agent" }
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Copies (file) or downloads (http/https) the archive to Downloads/, extracts it into
    /// Packages/{id}.agent and deletes the archive. A previous install of the package is replaced.
    /// Nothing is kept when any step fails.
    func install(id: String, archive: URL) async throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: downloadsFolder, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: packagesFolder, withIntermediateDirectories: true)

        let staging = downloadsFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        let format = try ArchiveFormat(archive)
        let archiveCopy = staging.appending(path: "package.\(format.fileExtension)", directoryHint: .notDirectory)
        if archive.isFileURL {
            guard fileManager.fileExists(atPath: archive.path) else { throw PackageStoreError.missingArchive(archive.lastPathComponent) }
            try fileManager.copyItem(at: archive, to: archiveCopy)
        } else {
            let (downloaded, response) = try await URLSession.shared.download(from: archive)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                try? fileManager.removeItem(at: downloaded)
                throw PackageStoreError.downloadFailed(http.statusCode)
            }
            try fileManager.moveItem(at: downloaded, to: archiveCopy)
        }

        let extracted = staging.appending(path: "extracted", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: extracted, withIntermediateDirectories: true)
        try await extract(archiveCopy, format: format, into: extracted, log: staging.appending(path: "extract.log"))

        let missing = Self.requiredFiles.filter {
            !fileManager.fileExists(atPath: extracted.appending(path: $0, directoryHint: .notDirectory).path)
        }
        guard missing.isEmpty else { throw PackageStoreError.invalidArchive(missing) }
        let manifest = PackageManifest(packageFolder: extracted)
        guard manifest?.id == id else { throw PackageStoreError.invalidID(id) }
        guard manifest?.name != nil, manifest?.description != nil else {
            throw PackageStoreError.invalidMetadata
        }
        guard manifest?.version != nil else { throw PackageStoreError.invalidVersion }
        for runner in ["claude.sh", "codex.sh"] {
            try fileManager.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: extracted.appending(path: runner, directoryHint: .notDirectory).path
            )
        }

        // Swap in the new folder; restore the previous install if the move fails.
        let destination = workspace(of: id)
        let previous = staging.appending(path: "previous", directoryHint: .isDirectory)
        let hadPrevious = fileManager.fileExists(atPath: destination.path)
        if hadPrevious {
            guard PackageManifest(packageFolder: destination)?.id == id else {
                throw PackageStoreError.occupiedWorkspace(id)
            }
            try fileManager.moveItem(at: destination, to: previous)
        }
        do {
            try fileManager.moveItem(at: extracted, to: destination)
        } catch {
            if hadPrevious {
                try? fileManager.moveItem(at: previous, to: destination)
            }
            throw error
        }
    }

    /// Deletes the installed package folder and its run log. User folders are kept.
    func remove(key: String) throws {
        try? FileManager.default.removeItem(at: runLog(of: key))
        let folder = workspace(of: key)
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    private func extract(_ archive: URL, format: ArchiveFormat, into folder: URL, log: URL) async throws {
        switch format {
        case .zip:
            try await run("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path], log: log)
        case .appleArchive:
            try await run("/usr/bin/aa", ["extract", "-d", folder.path, "-i", archive.path], log: log)
        }
    }

    /// Runs a system tool; its error output goes to `log` (a file, so a full pipe can't block the tool).
    private func run(_ tool: String, _ arguments: [String], log: URL) async throws {
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let logHandle = try FileHandle(forWritingTo: log)
        defer { try? logHandle.close() }

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = logHandle
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
        guard status == 0 else {
            let output = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            throw PackageStoreError.extractFailed(output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

enum ArchiveFormat {
    case zip
    case appleArchive

    init(_ archive: URL) throws {
        switch archive.pathExtension.lowercased() {
        case "zip": self = .zip
        case "aar": self = .appleArchive
        default: throw PackageStoreError.unsupportedFormat(archive.lastPathComponent)
        }
    }

    var fileExtension: String {
        switch self {
        case .zip: "zip"
        case .appleArchive: "aar"
        }
    }
}

enum PackageStoreError: LocalizedError {
    case unsupportedFormat(String)
    case missingArchive(String)
    case downloadFailed(Int)
    case extractFailed(String)
    case invalidArchive([String])
    case occupiedWorkspace(String)
    case invalidID(String)
    case invalidMetadata
    case invalidVersion

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let file):
            "\(file) is not a supported package archive (.zip or .aar)."
        case .missingArchive(let file):
            "\(file) is not in the Registry folder."
        case .downloadFailed(let status):
            "The package download failed (HTTP \(status))."
        case .extractFailed(let output):
            output.isEmpty ? "The package archive could not be extracted." : "The package archive could not be extracted: \(output)"
        case .invalidArchive(let missing):
            "The package archive has no \(missing.joined(separator: ", ")) at its root."
        case .occupiedWorkspace(let id):
            "An existing installation occupies the workspace for \(id). Remove it before installing this package."
        case .invalidID(let expected):
            "The package archive's \(PackageManifest.fileName) must declare the registry ID \"\(expected)\"."
        case .invalidMetadata:
            "The package archive's \(PackageManifest.fileName) must declare a name and description."
        case .invalidVersion:
            "The package archive's \(PackageManifest.fileName) has no valid version ({Major}.{Minor})."
        }
    }
}

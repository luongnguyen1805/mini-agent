import Foundation

/// An Agent Package: a "{id}.agent" workspace with ready-to-run workflows.
/// Built from a Registry Index entry (Stores) or an installed folder in App DATA (Agents).
struct AgentPackage: Identifiable, Hashable {
    let id: String
    /// On-disk directory stem. Older installs retain their original stem.
    let storageKey: String
    /// Display name from the manifest or registry.
    let name: String
    let summary: String
    /// Registry version (Stores), or the installed package.toml version (Agents; nil when unknown).
    let version: PackageVersion?
    /// What changed in `version`.
    let updateDescription: String?
    /// "How it works" page: the Registry Index `manual`, or Manual.html of the installed package.
    var manual: WebContent?
    var interface: PackageInterface = .folder
    var symbol = "shippingbox.fill"
    var tint: PackageTint

    init(
        id: String,
        storageKey: String? = nil,
        name: String,
        summary: String,
        version: PackageVersion?,
        updateDescription: String?,
        manual: WebContent?
    ) {
        self.id = id
        self.storageKey = storageKey ?? id
        self.name = name
        self.summary = summary
        self.version = version
        self.updateDescription = updateDescription
        self.manual = manual
        tint = PackageTint.stable(for: id)
    }

    /// Package workspace in App DATA: "~/Library/Application Support/Mini Agent/Packages/{id}.agent".
    var workspace: URL { PackageStore.standard.workspace(of: storageKey) }

    /// Interaction and status page written by the package: "OUTPUT/workflow.html" of the workspace.
    var workflowPage: WebContent {
        .url(workspace.appending(path: "OUTPUT/workflow.html", directoryHint: .notDirectory))
    }

    /// Run status written by the package: "OUTPUT/workflow.log" of the workspace.
    var workflowLog: URL {
        workspace.appending(path: "OUTPUT/workflow.log", directoryHint: .notDirectory)
    }

    /// Steps the App tracks for one run, defined by the Interface kind.
    var runSteps: [String] { interface.runSteps }
}

/// HTML shown in a web view: a page location or inline markup.
enum WebContent: Hashable {
    case url(URL)
    case html(String)
}

enum PackageTint: String, CaseIterable, Hashable {
    case blue, indigo, orange, green, pink, teal, purple, gray

    /// Same tint for a name on every launch (`hashValue` changes between launches).
    static func stable(for name: String) -> PackageTint {
        let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return allCases[sum % allCases.count]
    }
}

/// Interface kind: how the user exchanges inputs and outputs with a package.
/// Declared by `interface` in the package's package.toml.
enum PackageInterface: Hashable {
    /// User puts files in "INPUT/" and receives results in "OUTPUT/" of the user folder.
    case folder
    /// User types text; the package receives it as "INPUT/{yyyy-MM-dd}.txt".
    case textEditor
    /// A value this app does not know; the package cannot run.
    case unsupported(String)

    /// Interface of a package.toml `interface` value; a missing value means Folder.
    init(manifestValue: String?) {
        switch manifestValue {
        case nil, "folder"?: self = .folder
        case "text-editor"?: self = .textEditor
        case let value?: self = .unsupported(value)
        }
    }

    var runSteps: [String] {
        ["Prepare Input", "Run Agent", "Return Output"]
    }

    /// Why a package with this interface cannot run; nil when it can.
    var unsupportedMessage: String? {
        guard case .unsupported(let value) = self else { return nil }
        return "This agent needs a newer Mini Agent (interface \"\(value)\")."
    }
}

/// User folder of a Folder Interface package: "~/Documents/Mini Agent/{id}/".
struct UserFolder {
    let root: URL
    let displayPath: String

    init(package: AgentPackage) {
        root = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Documents/Mini Agent", directoryHint: .isDirectory)
            .appending(path: package.storageKey, directoryHint: .isDirectory)
        displayPath = "~/Documents/Mini Agent/\(package.storageKey)"
    }

    var input: URL { root.appending(path: "INPUT", directoryHint: .isDirectory) }
    var output: URL { root.appending(path: "OUTPUT", directoryHint: .isDirectory) }

    /// Number of files in INPUT/.
    func inputFileCount() -> Int { fileCount(in: input) }

    /// Number of files in OUTPUT/.
    func outputFileCount() -> Int { fileCount(in: output) }

    /// Number of files in `folder`; hidden files and subfolders are not counted.
    private func fileCount(in folder: URL) -> Int {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }.count
    }

    /// Creates INPUT/ and OUTPUT/ when missing.
    func create() throws {
        for url in [input, output] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}

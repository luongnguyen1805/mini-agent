import SwiftUI

/// Detail for both tabs: header, then the manual (Stores)
/// or the run controls and input/output form above the status page or manual (Agents).
struct PackageDetailView: View {
    @Environment(AppModel.self) private var model
    let package: AgentPackage
    var listing: StoreListing? = nil

    var body: some View {
        let installed = model.isInstalled(package)
        let showsAgent = installed && model.selectedTab == .agents

        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 20) {
                PackageHeader(package: package) {
                    actions(installed: installed)
                }
                if showsAgent {
                    RunSection(package: package)
                        .id(package.id)
                } else if let note = updateNote(installed: installed) {
                    UpdateNote(title: note.title, text: note.text)
                }
            }
            // Priority keeps the native section at its ideal height and gives the page the rest.
            // No vertical fixedSize: at narrow widths it forced a minimum height taller than the window.
            .layoutPriority(1)

            if showsAgent {
                PackagePage(
                    content: package.workflowPage,
                    fallback: package.manual,
                    watchedFile: package.workflowLog,
                    runStart: model.state(of: package) == .running ? model.run(of: package).startedAt : nil,
                    emptyTitle: "No Manual",
                    emptyDescription: "The workflow status appears here when the agent runs."
                )
                .id(package.id)
            } else {
                PackagePage(content: package.manual, emptyTitle: "No Manual", emptyDescription: nil)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle(package.name)
    }

    /// Stores, above the manual: "Version X" (Registry version), then its update-description.
    /// Shown when there is an update-description or an update for the installed package.
    @MainActor
    private func updateNote(installed: Bool) -> (title: String, text: String?)? {
        guard let version = package.version else { return nil }
        let hasUpdate = installed && listing.flatMap { model.availableUpdate(for: $0) } != nil
        guard package.updateDescription != nil || hasUpdate else { return nil }
        return ("Version \(version)", package.updateDescription)
    }

    @MainActor
    @ViewBuilder
    private func actions(installed: Bool) -> some View {
        if model.isInstalling(package) {
            ProgressView()
                .controlSize(.small)
                .frame(minWidth: 40, minHeight: 40)
        } else {
            HStack(spacing: 12) {
                if installed, let listing, model.availableUpdate(for: listing) != nil {
                    Button("Update") {
                        Task { await model.update(listing) }
                    }
                    .buttonStyle(.standard)
                    .disabled(model.state(of: package) == .running)
                }
                primaryAction(installed: installed)
            }
        }
    }

    @MainActor
    @ViewBuilder
    private func primaryAction(installed: Bool) -> some View {
        if !installed, let listing {
            Button("Install") {
                Task { await model.install(listing) }
            }
            .buttonStyle(.standard)
        } else if model.selectedTab == .stores {
            Button("Open") {
                model.open(package)
            }
            .buttonStyle(.standard)
        } else {
            Button("Remove", role: .destructive) {
                model.uninstall(package)
            }
            .buttonStyle(.standard)
        }
    }
}

@MainActor
/// Run controls with errors below them, then the interface input:
/// the user INPUT and OUTPUT folders with their file counts (Folder) or a text editor (Text Editor).
struct RunSection: View {
    @Environment(AppModel.self) private var model
    let package: AgentPackage

    @State private var inputFileCount = 0
    @State private var outputFileCount = 0
    @State private var runner: PackageRunner = .claude

    private var hasRequiredInputs: Bool {
        switch package.interface {
        case .folder: inputFileCount > 0
        case .textEditor: !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .unsupported: false
        }
    }

    /// Text Editor Interface text, kept by the model so it survives selection changes and Run.
    private var draft: Binding<String> {
        Binding(
            get: { model.drafts[package.id] ?? "" },
            set: { model.drafts[package.id] = $0 }
        )
    }

    var body: some View {
        let run = model.run(of: package)
        let state = run.state
        let runnerAvailable = model.runnerAvailability[runner]

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if state == .running {
                        Button("Running") {}
                            .buttonStyle(.standard)
                            .disabled(true)
                        Button("Stop") {
                            model.stop(package)
                        }
                        .buttonStyle(.standard)
                        if let step = run.statuses.firstIndex(of: .running) {
                            Text(package.runSteps[step])
                                .font(.subtitle)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        Button("Run") {
                            model.start(package, runner: runner)
                        }
                        .buttonStyle(.standard)
                        .disabled(!hasRequiredInputs || runnerAvailable != true)
                        SegmentedControl(selection: $runner, options: PackageRunner.allCases) { runner in
                            Text(runner.title)
                        }
                        .fixedSize()
                        .accessibilityLabel("Runner")
                    }

                    Spacer(minLength: 0)
                    Button("Package") {
                        model.revealPackage(package)
                    }
                    .buttonStyle(.standard)
                    .fixedSize()
                    Button("Terminal") {
                        model.openRunTerminal(package)
                    }
                    .buttonStyle(.standard)
                    .fixedSize()
                    .disabled(!model.canOpenRunTerminal(package))
                }

                if let message = package.interface.unsupportedMessage {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.subtitle)
                        .foregroundStyle(.red)
                } else if runnerAvailable == false {
                    Label(runner.unavailableMessage, systemImage: "exclamationmark.triangle")
                        .font(.subtitle)
                        .foregroundStyle(.red)
                } else if state == .failed, let message = run.message {
                    Label(message, systemImage: "xmark.octagon")
                        .font(.subtitle)
                        .foregroundStyle(.red)
                }
            }

            switch package.interface {
            case .folder:
                FolderInputsView(
                    folder: UserFolder(package: package),
                    inputFileCount: inputFileCount,
                    outputFileCount: outputFileCount
                )
            case .textEditor:
                GrowingTextEditor(text: draft)
            case .unsupported:
                EmptyView()
            }
        }
        // Folder files change outside the app and during runs; recount on selection,
        // when the run state changes, and when the app is reactivated.
        .task(id: package.id) {
            await refreshInputs()
        }
        .onChange(of: state) {
            Task { await refreshInputs() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshInputs() }
        }
    }

    @MainActor
    private func refreshInputs() async {
        switch package.interface {
        case .folder:
            let folder = UserFolder(package: package)
            let (inputCount, outputCount) = await Task.detached(priority: .userInitiated) {
                (folder.inputFileCount(), folder.outputFileCount())
            }.value
            guard !Task.isCancelled else { return }
            if inputFileCount != inputCount { inputFileCount = inputCount }
            if outputFileCount != outputCount { outputFileCount = outputCount }
        case .textEditor, .unsupported:
            break
        }
    }
}

/// Text Editor Interface: a text editor 3 lines high that grows with its text up to `maxLines`, then scrolls.
struct GrowingTextEditor: View {
    @Binding var text: String
    var placeholder: LocalizedStringKey = "Enter text"
    var minLines = 3
    var maxLines = 12

    /// Line height of the standard 15 pt system font in a text view.
    private static let lineHeight: CGFloat = {
        let font = NSFont.systemFont(ofSize: 15)
        return ceil(font.ascender - font.descender + font.leading)
    }()
    /// Text view line fragment padding on each side.
    private static let horizontalInset: CGFloat = 5

    var body: some View {
        // A hidden copy of the text sets the height (the extra space keeps a trailing newline's line);
        // the editor fills that height and scrolls beyond `maxLines`. No vertical fixedSize (see layout notes).
        Text(text + " ")
            .font(.standard)
            .lineLimit(maxLines)
            .padding(.horizontal, Self.horizontalInset)
            .frame(maxWidth: .infinity, minHeight: Self.lineHeight * CGFloat(minLines), alignment: .topLeading)
            .opacity(0)
            .accessibilityHidden(true)
            .overlay(alignment: .topLeading) {
                TextEditor(text: $text)
                    .font(.standard)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("Text")
            }
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.standard)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, Self.horizontalInset)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(.separator, lineWidth: 0.5)
            }
    }
}

/// Folder Interface: one input/output form for the user's INPUT and OUTPUT folders.
struct FolderInputsView: View {
    let folder: UserFolder
    let inputFileCount: Int
    let outputFileCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            folderRow("INPUT", url: folder.input, count: inputFileCount)
            folderRow("OUTPUT", url: folder.output, count: outputFileCount)

            if inputFileCount == 0 {
                Text("Add files to \(folder.displayPath)/\(folder.input.lastPathComponent) to run.")
                    .font(.subtitle)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// "{NAME} Folder: {count}", where the folder name is a button that reveals the folder.
    private func folderRow(_ name: String, url: URL, count: Int) -> some View {
        HStack(spacing: 4) {
            Button(name) {
                reveal(url)
            }
            .buttonStyle(.link)
            .accessibilityLabel("Show \(name) Folder")
            Text("Folder: \(Self.fileCountText(count))")
        }
    }

    private static func fileCountText(_ count: Int) -> String {
        switch count {
        case 0: "No files"
        case 1: "1 file"
        default: "\(count) files"
        }
    }

    /// Opens the folder in Finder, creating the user folders first when missing.
    private func reveal(_ url: URL) {
        try? folder.create()
        NSWorkspace.shared.open(url)
    }
}

/// Web view of a package page, or a placeholder when there is none.
/// A local `content` page is checked every 3 seconds and reloaded when its size or modification date,
/// or the modification date of `watchedFile`, changes; `fallback` is shown while that page is missing.
/// The page area stays blank until the first check, and during a run (`runStart`) until the run writes its page.
struct PackagePage: View {
    let content: WebContent?
    var fallback: WebContent? = nil
    var watchedFile: URL? = nil
    /// When the active run started; nil while not running.
    var runStart: Date? = nil
    let emptyTitle: LocalizedStringKey
    let emptyDescription: LocalizedStringKey?
    var transparentBackground = true

    /// Pages never lay out narrower than this (`GUI.md` Visual Style); a narrower viewport scrolls.
    static let minimumPageWidth: CGFloat = 800

    /// Latest check of a local `content` file.
    private enum PageCheck: Equatable {
        case unchecked
        case missing
        case found(PageRevision)
    }

    /// What the page area shows.
    private enum Display: Equatable {
        case blank
        case placeholder
        case page(WebContent, revision: PageRevision?)

        var page: WebContent? {
            if case .page(let page, _) = self { return page }
            return nil
        }

        var revision: PageRevision? {
            if case .page(_, let revision) = self { return revision }
            return nil
        }
    }

    @State private var check: PageCheck = .unchecked

    private var display: Display {
        guard let content, case .url(let url) = content, url.isFileURL else {
            if let page = content ?? fallback { return .page(page, revision: nil) }
            return .placeholder
        }
        switch check {
        case .unchecked:
            return .blank
        case .found(let revision) where isFromCurrentRun(revision):
            return .page(content, revision: revision)
        case .found, .missing:
            // A run empties OUTPUT/ first; show nothing (not the Manual or an older page) until it writes the page.
            if runStart != nil { return .blank }
            if let fallback { return .page(fallback, revision: nil) }
            return .placeholder
        }
    }

    /// While running, only a page created after Run counts; older pages belong to a previous run.
    private func isFromCurrentRun(_ revision: PageRevision) -> Bool {
        guard let runStart else { return true }
        return revision.changed >= runStart
    }

    var body: some View {
        let display = display
        let page = display.page

        GeometryReader { viewport in
            ZStack {
                if content != nil || fallback != nil {
                    // The page itself keeps the minimum width, so the web view's own scroller
                    // (and trackpad) scrolls horizontally in a narrower viewport.
                    WebView(
                        content: page,
                        revision: display.revision,
                        transparentBackground: transparentBackground,
                        minimumPageWidth: Self.minimumPageWidth
                    )
                    // A new web view per page (Manual ↔ workflow status), as when switching tab or package;
                    // swapping pages inside one WKWebView could leave the Manual showing during a run.
                    .id(page)
                    .opacity(page == nil ? 0 : 1)
                    .allowsHitTesting(page != nil)
                    .accessibilityHidden(page == nil)
                }
                if display == .placeholder {
                    ContentUnavailableView {
                        Label(emptyTitle, systemImage: "doc.richtext")
                    } description: {
                        if let emptyDescription {
                            Text(emptyDescription)
                        }
                    }
                }
            }
            .frame(width: viewport.size.width, height: viewport.size.height)
            .clipped()
        }
        .task(id: content) {
            guard case .url(let url) = content, url.isFileURL else { return }
            while !Task.isCancelled {
                let revision = await Task.detached(priority: .utility) { [watchedFile] in
                    PageRevision(page: url, watchedFile: watchedFile)
                }.value
                if Task.isCancelled { return }
                let current = revision.map { PageCheck.found($0) } ?? .missing
                if check != current { check = current }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }
}

/// What makes a local page reload: its size in bytes and modification date,
/// and the modification date of a related file (the workflow log).
/// Read with `stat`, which never caches (`URL.resourceValues` kept stale values on the polling task).
struct PageRevision: Equatable, Sendable {
    let size: Int64
    let modified: Date
    /// Inode change time: set when the file is created; unlike the modification date,
    /// a copy that keeps dates can't set it earlier.
    let changed: Date
    let watchedModified: Date?

    /// nil while the page file is missing.
    init?(page: URL, watchedFile: URL?) {
        guard let info = Self.fileStatus(of: page) else { return nil }
        size = Int64(info.st_size)
        modified = Self.date(info.st_mtimespec)
        changed = Self.date(info.st_ctimespec)
        watchedModified = watchedFile.flatMap(Self.fileStatus(of:)).map { Self.date($0.st_mtimespec) }
    }

    private static func fileStatus(of file: URL) -> stat? {
        var info = stat()
        return stat(file.path, &info) == 0 ? info : nil
    }

    private static func date(_ time: timespec) -> Date {
        Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000)
    }
}

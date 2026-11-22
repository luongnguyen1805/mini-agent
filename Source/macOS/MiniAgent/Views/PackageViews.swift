import SwiftUI
import WebKit

/// Icon, "{name} {version}" and summary, with trailing actions.
struct PackageHeader<Action: View>: View {
    let package: AgentPackage
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            PackageIcon(package: package, size: 96)

            VStack(alignment: .leading, spacing: 4) {
                // Version omitted when unknown (installed package without package.toml).
                Text(package.version.map { "\(package.name) \($0)" } ?? package.name)
                    .font(.largeTitle.weight(.bold))
                Text(package.summary)
                    .font(.subtitle)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            action()
        }
    }
}

/// Emphasized update-description: a tinted rounded rectangle with a title line.
struct UpdateNote: View {
    let title: String
    let text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.standard.weight(.semibold))
            if let text {
                Text(text)
                    .font(.standard)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.standardAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.standardAccent.opacity(0.5), lineWidth: 1)
        }
    }
}

/// Solid rounded-square icon; no gradient.
struct PackageIcon: View {
    let package: AgentPackage
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(package.tint.color)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: package.symbol)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                    .strokeBorder(.separator, lineWidth: 0.5)
            }
            .accessibilityHidden(true)
    }
}

extension PackageTint {
    var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .orange: .orange
        case .green: .green
        case .pink: .pink
        case .teal: .teal
        case .purple: .purple
        case .gray: .gray
        }
    }
}

/// UI standard text sizes (`GUI.md` Visual Style).
extension Font {
    /// Default text: 15 pt.
    static let standard = Font.system(size: 15)
    /// Subtitles and supporting text: 13 pt.
    static let subtitle = Font.system(size: 13)
}

extension Color {
    /// Standard control color: #5588FF.
    static let standardAccent = Color(red: 0x55 / 255, green: 0x88 / 255, blue: 0xFF / 255)
}

/// Standard segmented control: at least 40 pt high. Segments sit edge to edge, divided by
/// light gray vertical separators; only the outer corners are rounded (5 pt). The selected
/// segment fills its cell with the standard control color. Native segmented controls have
/// a fixed height.
struct SegmentedControl<Value: Hashable, Label: View>: View {
    @Binding var selection: Value
    let options: [Value]
    /// Segments share the available width (tab bar) instead of fitting their labels.
    var fillsWidth = false
    var trackBackground = Color(nsColor: .quaternaryLabelColor)
    var borderColor: Color? = nil
    @ViewBuilder let label: (Value) -> Label

    private let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                if index > 0 {
                    Rectangle()
                        .fill(Color(nsColor: .lightGray))
                        .frame(width: 1, height: 40)
                        .accessibilityHidden(true)
                }
                segment(option)
            }
        }
        .background(trackBackground)
        .clipShape(shape)
        .overlay {
            if let borderColor {
                shape.strokeBorder(borderColor, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
    }

    private func segment(_ option: Value) -> some View {
        let isSelected = option == selection
        return Button {
            selection = option
        } label: {
            label(option)
                .font(.standard.weight(isSelected ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(isSelected ? Color.standardAccent : Color.clear)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Standard action button: at least 40 pt high, width fits the label,
/// 5 pt rounded rectangle, #5588FF background (red for destructive buttons), white text.
struct StandardButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let background = configuration.role == .destructive ? Color.red : Color.standardAccent
        return configuration.label
            .font(.standard.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .background(background, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

extension ButtonStyle where Self == StandardButtonStyle {
    static var standard: StandardButtonStyle { StandardButtonStyle() }
}

extension View {
    /// Plain card: control background with a hairline border.
    func cardBackground() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.separator, lineWidth: 0.5)
            }
    }
}

/// Display-only web view; no messages between the page and the app yet.
struct WebView: NSViewRepresentable {
    let content: WebContent?
    /// Reloads the page when it changes.
    let revision: PageRevision?
    let transparentBackground: Bool
    /// The document lays out at least this wide (CSS px = pt); a narrower view scrolls horizontally.
    var minimumPageWidth: CGFloat? = nil

    func makeNSView(context: Context) -> NSView {
        let configuration = WKWebViewConfiguration()
        if let minimumPageWidth {
            // Runs once the document element exists, before the page content loads.
            let source = """
                document.documentElement.style.setProperty('min-width', '\(Int(minimumPageWidth))px', 'important');
                """
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            )
        }
        if transparentBackground {
            let source = """
                (() => {
                    for (const element of [document.documentElement, document.body]) {
                        element?.style.setProperty('background', 'transparent', 'important');
                    }
                })();
                """
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            )
        }
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.underPageBackgroundColor = .clear
        // On macOS, clearing the under-page color alone only affects overscroll.
        if transparentBackground, webView.responds(to: NSSelectorFromString("_setDrawsBackground:")) {
            webView.setValue(false, forKey: "drawsBackground")
        }
        let container = NSView()
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        context.coordinator.webView = webView
        // The viewport sizes WebKit. The document cannot affect AppKit's fitting size.
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)
        return container
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let coordinator = context.coordinator
        guard let webView = coordinator.webView,
              coordinator.loaded != content || coordinator.revision != revision else { return }
        let sameContent = coordinator.loaded == content
        coordinator.loaded = content
        coordinator.revision = revision

        switch content {
        case nil:
            webView.stopLoading()
        case .url(let url) where url.isFileURL:
            if sameContent, webView.url?.standardizedFileURL == url.standardizedFileURL {
                // Only the file changed: bypass WebKit's cache of the same URL.
                webView.reloadFromOrigin()
            } else {
                webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            }
        case .url(let url):
            webView.load(URLRequest(url: url))
        case .html(let html):
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        weak var webView: WKWebView?
        var loaded: WebContent?
        var revision: PageRevision?
    }
}

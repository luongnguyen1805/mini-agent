import SwiftUI

/// Main window: Sidebar | Detail.
@MainActor
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
        } detail: {
            // Minimum 500 (`GUI.md` Visual Style); the frame keeps the divider from dragging below it.
            PackageDetailColumn()
                .frame(minWidth: 500)
                .navigationSplitViewColumnWidth(min: 500, ideal: 720)
        }
        .navigationSplitViewStyle(.balanced)
        // The Registry and installed packages change outside the app.
        .task {
            await model.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.reload() }
        }
        .alert(
            "Something Went Wrong",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

/// Resolves the current selection inside the detail column.
private struct PackageDetailColumn: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.selectedTab {
        case .agents:
            if let package = model.selectedAgent {
                PackageDetailView(package: package)
            } else {
                ContentUnavailableView(
                    "No Agent Selected",
                    systemImage: "cpu",
                    description: Text("Select an agent to run it.")
                )
            }
        case .stores:
            if let listing = model.selectedStoreListing {
                PackageDetailView(package: listing.package, listing: listing)
            } else {
                ContentUnavailableView(
                    "No Package Selected",
                    systemImage: "storefront",
                    description: Text("Select a package to see its details.")
                )
            }
        }
    }
}

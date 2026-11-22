import SwiftUI

/// Sidebar: package list on top, Agents | Stores tab bar at the bottom.
struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        let isAgents = model.selectedTab == .agents
        let packages = model.filtered(isAgents ? model.installedPackages : model.catalog)
        let selection = isAgents ? $model.selectedAgentID : $model.selectedStoreID

        List(packages, selection: selection) { package in
            SidebarRow(package: package)
        }
        .overlay {
            if isAgents && model.installedPackages.isEmpty {
                ContentUnavailableView(
                    "No Agents",
                    systemImage: "cpu",
                    description: Text("Packages you install from Stores appear here.")
                )
            } else if !isAgents, let registryError = model.registryError {
                ContentUnavailableView(
                    "Registry Unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(registryError)
                )
            } else if !isAgents && model.catalog.isEmpty {
                ContentUnavailableView(
                    "No Packages",
                    systemImage: "shippingbox",
                    description: Text("Release packages to \(model.registryPath).")
                )
            } else if packages.isEmpty {
                ContentUnavailableView.search(text: model.searchText)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                SegmentedControl(
                    selection: $model.selectedTab,
                    options: SidebarTab.allCases,
                    fillsWidth: true,
                    trackBackground: .clear,
                    borderColor: Color(nsColor: .lightGray)
                ) { tab in
                    Text(tab.title)
                }
                .accessibilityLabel("Tab")
                .padding(10)
            }
        }
        .searchable(text: $model.searchText, placement: .sidebar, prompt: "Search")
        // Content minimum width: the split view keeps the divider from dragging the sidebar narrower.
        .frame(minWidth: 300)
        .navigationSplitViewColumnWidth(min: 300, ideal: 300, max: 400)
    }
}

struct SidebarRow: View {
    let package: AgentPackage

    var body: some View {
        HStack(spacing: 10) {
            PackageIcon(package: package, size: 32)

            Text(package.name)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}

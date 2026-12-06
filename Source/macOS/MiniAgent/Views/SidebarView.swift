import SwiftUI

/// Sidebar: package list on top, Agents | Stores tab bar at the bottom.
struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        Group {
            switch model.selectedTab {
            case .agents:
                let packages = model.filtered(model.installedPackages)
                List(packages, selection: $model.selectedAgentID) { package in
                    SidebarRow(
                        package: package,
                        showsID: model.installedPackages.contains { $0.id != package.id && $0.name == package.name }
                    )
                }
                .overlay {
                    if model.installedPackages.isEmpty {
                        ContentUnavailableView(
                            "No Agents",
                            systemImage: "cpu",
                            description: Text("Packages you install from Stores appear here.")
                        )
                    } else if packages.isEmpty {
                        ContentUnavailableView.search(text: model.searchText)
                    }
                }
            case .stores:
                List(selection: $model.selectedStoreID) {
                    ForEach(RegistrySource.allCases, id: \.self) { source in
                        let listings = model.catalog.filter { $0.source == source }
                        let matches = listings.filter { model.matchesSearch($0.package) }
                        Section {
                            ForEach(matches) { listing in
                                SidebarRow(
                                    package: listing.package,
                                    showsID: listings.contains { $0.id != listing.id && $0.package.name == listing.package.name }
                                )
                                    .tag(listing.id)
                            }
                            if let error = model.registryErrors[source] {
                                Text(error).foregroundStyle(.secondary)
                            } else if listings.isEmpty {
                                Text(source == .local ? "Release packages to \(model.registryPath)." : "No packages.")
                                    .foregroundStyle(.secondary)
                            } else if matches.isEmpty {
                                Text("No matching packages.").foregroundStyle(.secondary)
                            }
                        } header: {
                            Text(source.title)
                        }
                    }
                }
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
    let showsID: Bool

    var body: some View {
        HStack(spacing: 10) {
            PackageIcon(package: package, size: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(package.name)
                    .lineLimit(1)
                if showsID {
                    Text(package.storageKey)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

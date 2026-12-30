import SwiftUI
import AppKit
import NPSCore

struct MainView: View {
    @EnvironmentObject private var appState: AppState
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var windowTitle: String {
        switch appState.destination {
        case .console:
            return L10n.catalogTitle(appState.selectedCatalog)
        case .bookmarks:
            return L10n.tr("bookmarks.title")
        case .downloads:
            return L10n.tr("downloads.title")
        }
    }

    private var windowSubtitle: String {
        switch appState.destination {
        case .console:
            return L10n.tr("catalog.status_count", appState.filteredItems.count, appState.currentCatalogItems.count)
        case .bookmarks:
            return "\(appState.bookmarks.count)"
        case .downloads:
            let active = appState.downloadService.activeCount
            return active > 0 ? "\(active)" : ""
        }
    }

    private var inspectorVisibleBinding: Binding<Bool> {
        Binding(
            get: { appState.showInspector && appState.destination != .downloads },
            set: { appState.showInspector = $0 }
        )
    }

    var body: some View {
        rootSplitView
            .navigationTitle(windowTitle)
            .navigationSubtitle(windowSubtitle)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if case .console = appState.destination {
                        Button {
                            Task { await appState.reloadCurrentCatalog() }
                        } label: {
                            Label(L10n.tr("toolbar.reload"), systemImage: "arrow.clockwise")
                        }
                        .help(L10n.tr("menu.reload"))
                        .disabled(appState.isLoading)
                    }

                    if appState.destination != .downloads {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                appState.showInspector.toggle()
                            }
                        } label: {
                            Label(L10n.tr("toolbar.details"), systemImage: "sidebar.right")
                        }
                        .help(L10n.tr("menu.toggle_details"))
                    }
                }
            }
            .searchable(
                text: $appState.searchText,
                placement: .toolbar,
                prompt: L10n.tr("toolbar.search_placeholder")
            )
            .onChange(of: appState.selectedRegion) {
                appState.applyFiltersAndSorting()
            }
            .onChange(of: appState.searchText) {
                if case .console = appState.destination {
                    appState.applyFiltersAndSorting()
                }
            }
            .onChange(of: appState.sortField) {
                appState.applyFiltersAndSorting()
            }
            .onChange(of: appState.sortAscending) {
                appState.applyFiltersAndSorting()
            }
            .alert(item: $appState.alertInfo) { alert in
                Alert(
                    title: Text(alert.title),
                    message: Text(alert.message),
                    dismissButton: .default(Text(L10n.tr("alert.ok")))
                )
            }
            .alert(
                L10n.tr("alert.low_space_title"),
                isPresented: Binding(
                    get: { appState.pendingLowSpaceRequest != nil },
                    set: { if !$0 { appState.pendingLowSpaceRequest = nil } }
                ),
                presenting: appState.pendingLowSpaceRequest
            ) { _ in
                Button(L10n.tr("alert.download_anyway"), role: .destructive) {
                    appState.confirmPendingLowSpaceDownload()
                }
                Button(L10n.tr("alert.loading_cancel"), role: .cancel) {
                    appState.pendingLowSpaceRequest = nil
                }
            } message: { req in
                Text(
                    L10n.tr(
                        "alert.low_space_body",
                        ByteCountFormatter.string(fromByteCount: req.requiredBytes, countStyle: .file),
                        ByteCountFormatter.string(fromByteCount: req.availableBytes, countStyle: .file)
                    )
                )
            }
            .alert(
                L10n.tr("alert.update_available_title"),
                isPresented: Binding(
                    get: { appState.updateReleaseInfo != nil },
                    set: { if !$0 { appState.updateReleaseInfo = nil } }
                ),
                presenting: appState.updateReleaseInfo
            ) { release in
                Button(L10n.tr("alert.open_release")) {
                    NSWorkspace.shared.open(release.htmlURL)
                    appState.updateReleaseInfo = nil
                }
                Button(L10n.tr("alert.ok"), role: .cancel) {
                    appState.updateReleaseInfo = nil
                }
            } message: { release in
                Text(L10n.tr("alert.update_available_body", release.version, AppState.currentAppVersion))
            }
    }

    private var rootSplitView: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 196, ideal: 216, max: 250)
        } detail: {
            mainContent
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
        }
        .inspector(isPresented: inspectorVisibleBinding) {
            ItemDetailView()
                .inspectorColumnWidth(min: 310, ideal: 344, max: 400)
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        switch appState.destination {
        case .console:
            CatalogBrowserView()
        case .bookmarks:
            BookmarksView()
        case .downloads:
            DownloadsView()
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(
                selection: Binding<SidebarDestination?>(
                    get: { appState.destination },
                    set: { newDest in
                        guard let newDest, newDest != appState.destination else { return }
                        if case .console(let console) = newDest {
                            Task { await appState.selectConsole(console) }
                        } else {
                            appState.destination = newDest
                        }
                    }
                )
            ) {
                Section(L10n.tr("sidebar.consoles")) {
                    ForEach(ConsoleType.allCases) { console in
                        let count = appState.consoleTotalCount(console)
                        HStack(spacing: 9) {
                            ConsoleBadgeIcon(console: console)
                            Text(console.displayName)
                                .font(.system(size: 13, weight: .medium))
                        }
                        .padding(.vertical, 2)
                        .badge(count > 0 ? count : 0)
                        .tag(SidebarDestination.console(console))
                    }
                }

                Section(L10n.tr("sidebar.library")) {
                    HStack(spacing: 9) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.yellow.gradient)
                                .frame(width: 22, height: 22)
                            Image(systemName: "star.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        Text(L10n.tr("bookmarks.title"))
                            .font(.system(size: 13, weight: .medium))
                    }
                    .padding(.vertical, 2)
                    .badge(appState.bookmarks.count)
                    .tag(SidebarDestination.bookmarks)

                    HStack(spacing: 9) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.accentColor.gradient)
                                .frame(width: 22, height: 22)
                            Image(systemName: "arrow.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                        }
                        Text(L10n.tr("downloads.title"))
                            .font(.system(size: 13, weight: .medium))
                    }
                    .padding(.vertical, 2)
                    .badge(appState.downloadService.activeCount)
                    .tag(SidebarDestination.downloads)
                }
            }
            .listStyle(.sidebar)

            Divider()

            sidebarFooter
        }
    }

    private var sidebarFooter: some View {
        Button {
            appState.openLibraryFolder()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "internaldrive")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if let free = appState.availableDiskSpaceBytes {
                        let isLow = free < 5 * 1024 * 1024 * 1024
                        let formatted = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
                        Text(L10n.tr("status.free_space", formatted))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(isLow ? .orange : .secondary)
                    } else {
                        Text(L10n.tr("menu.open_library"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Image(systemName: "folder")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if let free = appState.availableDiskSpaceBytes,
                   let total = appState.totalDiskSpaceBytes,
                   total > 0 {
                    let usedRatio = min(max(Double(total - free) / Double(total), 0), 1)
                    ProgressView(value: usedRatio)
                        .tint(free < 5 * 1024 * 1024 * 1024 ? .orange : .secondary)
                        .scaleEffect(x: 1, y: 0.65, anchor: .center)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.tr("menu.open_library"))
    }
}

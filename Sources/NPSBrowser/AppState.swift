import Foundation
import AppKit
import Combine
import UniformTypeIdentifiers
import NPSCore

enum SidebarDestination: Hashable {
    case console(ConsoleType)
    case bookmarks
    case downloads
}

enum CatalogViewMode: String, CaseIterable, Identifiable {
    case list
    case grid

    var id: String { rawValue }
}

enum CatalogSortField: String, CaseIterable, Identifiable {
    case name
    case size
    case modified
    case titleId

    var id: String { rawValue }
}

@MainActor
final class AppState: ObservableObject {
    static let currentAppVersion: String = {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0"
    }()

    @Published var settings: AppSettingsSnapshot
    @Published var destination: SidebarDestination = .console(.psv)
    @Published var selectedCategoryByConsole: [ConsoleType: ContentCategory] = [
        .psv: .games,
        .ps3: .games,
        .psp: .games,
        .psx: .games,
        .psm: .games
    ]
    @Published var selectedRegion: RegionFilter = .all
    @Published var searchText: String = ""
    @Published var viewMode: CatalogViewMode = .list
    @Published var sortField: CatalogSortField = .name
    @Published var sortAscending: Bool = true

    @Published private(set) var currentCatalogItems: [CatalogItem] = []
    @Published private(set) var filteredItems: [CatalogItem] = []
    @Published private(set) var catalogCounts: [CatalogKey: Int] = [:]
    @Published var selectedItemIDs: Set<CatalogItem.ID> = []
    @Published var selectedBookmarkID: BookmarkItem.ID?

    @Published private(set) var bookmarks: [BookmarkItem] = []
    @Published private(set) var compatPackIndex: [String: CompatPackPair] = [:]
    @Published private(set) var availableDiskSpaceBytes: Int64?
    @Published private(set) var totalDiskSpaceBytes: Int64?

    @Published var isLoading: Bool = false
    @Published var loadingMessage: String = ""

    @Published var showInspector: Bool = true
    @Published var alertInfo: AppAlert?
    @Published var updateReleaseInfo: ReleaseInfo?
    @Published var pendingLowSpaceRequest: PendingDownloadRequest?

    let settingsStore: AppSettingsStore
    let dataStore: AppDataStore
    let catalogService: CatalogService
    let artworkService: ArtworkService
    let downloadService: DownloadService
    let updateChecker: AppUpdateChecker

    private var catalogCache: [CatalogKey: [CatalogItem]] = [:]
    private var dlcIndexByConsole: [ConsoleType: [String: [CatalogItem]]] = [:]
    private var activeLoadTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    struct CompatPackPair: Sendable {
        var pack: CompatPackEntry?
        var patch: CompatPackEntry?

        var hasAny: Bool { pack != nil || patch != nil }
    }

    struct AppAlert: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    struct PendingDownloadRequest: Identifiable {
        let id = UUID()
        let requiredBytes: Int64
        let availableBytes: Int64
        let items: [CatalogItem]
        let includeBase: Bool
        let includeUpdate: Bool
        let includeCompatPack: Bool
        let includeRAP: Bool
    }

    var activeConsole: ConsoleType {
        if case .console(let c) = destination { return c }
        return .psv
    }

    var selectedCatalog: CatalogKey {
        let console = activeConsole
        let category = selectedCategoryByConsole[console] ?? .games
        return CatalogKey(console: console, category: category)
    }

    var totalDownloadSpeed: Double {
        downloadService.items
            .filter { $0.state == .downloading }
            .reduce(0) { $0 + $1.bytesPerSecond }
    }

    init(
        settingsStore: AppSettingsStore = AppSettingsStore(),
        dataStore: AppDataStore = AppDataStore(),
        catalogService: CatalogService = CatalogService(),
        artworkService: ArtworkService = ArtworkService(),
        updateChecker: AppUpdateChecker = AppUpdateChecker()
    ) {
        self.settingsStore = settingsStore
        self.dataStore = dataStore
        self.catalogService = catalogService
        self.artworkService = artworkService
        self.updateChecker = updateChecker

        let loadedSettings = settingsStore.load()
        self.settings = loadedSettings
        self.downloadService = DownloadService(settings: loadedSettings, dataStore: dataStore)

        self.downloadService.objectWillChange
            .sink { [weak self] _ in
                self?.refreshDiskSpace()
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    func bootstrap() async {
        NotificationService.shared.configure()
        refreshDiskSpace()
        await downloadService.loadPersistedDownloads()

        self.bookmarks = await dataStore.loadBookmarks()

        let savedCompat = await dataStore.loadCompatPacks()
        rebuildCompatIndex(from: savedCompat)

        for key in CatalogKey.allSupported {
            let cached = await dataStore.loadCatalog(for: key)
            if !cached.isEmpty {
                catalogCache[key] = cached
                catalogCounts[key] = visibleCount(in: cached)
                if key.category == .dlcs {
                    rebuildDLCIndex(for: key.console, items: cached)
                }
            }
        }

        await loadActiveCatalog()

        if settings.checkForUpdatesOnLaunch {
            await checkForUpdates(silentIfUpToDate: true)
        }
    }

    // MARK: - Navigation

    func selectConsole(_ console: ConsoleType) async {
        destination = .console(console)
        await loadActiveCatalog()
    }

    func selectCategory(_ category: ContentCategory) async {
        let console = activeConsole
        selectedCategoryByConsole[console] = category
        await loadActiveCatalog()
    }

    func loadActiveCatalog() async {
        let key = selectedCatalog
        selectedItemIDs = []

        if let cached = catalogCache[key], !cached.isEmpty {
            currentCatalogItems = cached
            applyFiltersAndSorting()
            return
        }

        let stored = await dataStore.loadCatalog(for: key)
        if !stored.isEmpty {
            catalogCache[key] = stored
            catalogCounts[key] = visibleCount(in: stored)
            if key.category == .dlcs {
                rebuildDLCIndex(for: key.console, items: stored)
            }
            currentCatalogItems = stored
            applyFiltersAndSorting()
        } else {
            currentCatalogItems = []
            applyFiltersAndSorting()
            await reloadCurrentCatalog()
        }
    }

    // MARK: - Disk Space & Library Folder

    func refreshDiskSpace() {
        let dir = settings.downloadDirectoryURL
        availableDiskSpaceBytes = FileSystemHelper.availableDiskBytes(for: dir)
        if let vals = try? dir.resourceValues(forKeys: [.volumeTotalCapacityKey]),
           let total = vals.volumeTotalCapacity {
            totalDiskSpaceBytes = Int64(total)
        } else if let vals = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeTotalCapacityKey]),
                  let total = vals.volumeTotalCapacity {
            totalDiskSpaceBytes = Int64(total)
        }
    }

    func openLibraryFolder() {
        FileSystemHelper.openFolder(at: settings.downloadDirectoryURL)
    }

    // MARK: - Reloading

    func reloadCurrentCatalog() async {
        activeLoadTask?.cancel()
        let key = selectedCatalog

        guard let sourceURL = settings.sourceURL(for: key) else {
            alertInfo = AppAlert(
                title: L10n.tr("alert.error_title"),
                message: CatalogServiceError.missingSourceURL(key).localizedDescription
            )
            return
        }

        isLoading = true
        loadingMessage = L10n.loadStage(.downloadingCatalog(key))

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isLoading = false
                self.loadingMessage = ""
            }

            do {
                let items = try await self.catalogService.fetchCatalog(for: key, from: sourceURL) { [weak self] stage in
                    Task { @MainActor [weak self] in
                        self?.loadingMessage = L10n.loadStage(stage)
                    }
                }
                try Task.checkCancellation()

                try await self.dataStore.saveCatalog(items, for: key)
                self.catalogCache[key] = items
                self.catalogCounts[key] = self.visibleCount(in: items)
                if key.category == .dlcs {
                    self.rebuildDLCIndex(for: key.console, items: items)
                }
                if self.selectedCatalog == key {
                    self.currentCatalogItems = items
                    self.applyFiltersAndSorting()
                }

                if key.console == .psv && key.category == .games {
                    await self.refreshCompatPacksIfConfigured()
                }
            } catch is CancellationError {
                NPSLog.network.info("Catalog reload cancelled")
            } catch {
                self.alertInfo = AppAlert(
                    title: L10n.tr("alert.error_title"),
                    message: error.localizedDescription
                )
            }
        }

        activeLoadTask = task
        await task.value
    }

    func reloadAllCatalogs() async {
        activeLoadTask?.cancel()
        let allKeys = CatalogKey.allSupported.filter { settings.sourceURL(for: $0) != nil }
        guard !allKeys.isEmpty else { return }

        isLoading = true
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isLoading = false
                self.loadingMessage = ""
            }

            var failedNames: [String] = []
            for (idx, key) in allKeys.enumerated() {
                if Task.isCancelled { break }
                guard let url = self.settings.sourceURL(for: key) else { continue }
                self.loadingMessage = L10n.tr(
                    "loading.updating_all",
                    L10n.catalogShortTitle(key),
                    idx + 1,
                    allKeys.count
                )
                do {
                    let items = try await self.catalogService.fetchCatalog(for: key, from: url)
                    try Task.checkCancellation()
                    try await self.dataStore.saveCatalog(items, for: key)
                    self.catalogCache[key] = items
                    self.catalogCounts[key] = self.visibleCount(in: items)
                    if key.category == .dlcs {
                        self.rebuildDLCIndex(for: key.console, items: items)
                    }
                    if self.selectedCatalog == key {
                        self.currentCatalogItems = items
                        self.applyFiltersAndSorting()
                    }
                } catch is CancellationError {
                    break
                } catch {
                    failedNames.append(L10n.catalogShortTitle(key))
                    NPSLog.network.warning("Failed to refresh \(key.displayName): \(error.localizedDescription)")
                }
            }

            if !Task.isCancelled {
                await self.refreshCompatPacksIfConfigured()
            }

            if !failedNames.isEmpty && !Task.isCancelled {
                self.alertInfo = AppAlert(
                    title: L10n.tr("alert.error_title"),
                    message: failedNames.joined(separator: ", ")
                )
            }
        }

        activeLoadTask = task
        await task.value
    }

    private func refreshCompatPacksIfConfigured() async {
        let packURL = settings.compatPackResolvedURL
        let patchURL = settings.compatPatchResolvedURL
        guard packURL != nil || patchURL != nil else { return }

        do {
            let entries = try await catalogService.fetchCompatPacks(
                packURL: packURL,
                patchURL: patchURL
            ) { [weak self] stage in
                Task { @MainActor [weak self] in
                    self?.loadingMessage = L10n.loadStage(stage)
                }
            }
            try Task.checkCancellation()
            try await dataStore.saveCompatPacks(entries)
            rebuildCompatIndex(from: entries)
        } catch {
            NPSLog.network.warning("Compat pack refresh failed: \(error.localizedDescription)")
        }
    }

    func cancelLoading() {
        activeLoadTask?.cancel()
        activeLoadTask = nil
        isLoading = false
    }

    // MARK: - Filtering & Sorting

    func applyFiltersAndSorting() {
        let hideInvalid = settings.hideInvalidItems
        let region = selectedRegion
        let query = searchText

        var result = currentCatalogItems.filter { item in
            if hideInvalid && item.isHiddenWhenFilteringInvalid {
                return false
            }
            if !region.matches(item.region) {
                return false
            }
            return item.matchesSearchQuery(query)
        }

        let asc = sortAscending
        result.sort { lhs, rhs in
            let ordered: Bool
            switch sortField {
            case .name:
                ordered = lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .size:
                ordered = (lhs.fileSize ?? -1) < (rhs.fileSize ?? -1)
            case .modified:
                ordered = (lhs.lastModificationDate ?? .distantPast) < (rhs.lastModificationDate ?? .distantPast)
            case .titleId:
                ordered = lhs.titleId.localizedCaseInsensitiveCompare(rhs.titleId) == .orderedAscending
            }
            return asc ? ordered : !ordered
        }

        filteredItems = result

        let visibleSet = Set(result.map(\.id))
        selectedItemIDs = selectedItemIDs.intersection(visibleSet)
        if selectedItemIDs.isEmpty, let first = result.first {
            selectedItemIDs = [first.id]
        }
    }

    var selectedItems: [CatalogItem] {
        guard !selectedItemIDs.isEmpty else { return [] }
        return filteredItems.filter { selectedItemIDs.contains($0.id) }
    }

    var primarySelectedItem: CatalogItem? {
        switch destination {
        case .console:
            guard selectedItemIDs.count == 1, let id = selectedItemIDs.first else { return nil }
            return filteredItems.first { $0.id == id }
        case .bookmarks:
            guard let id = selectedBookmarkID,
                  let bm = bookmarks.first(where: { $0.id == id }) else { return nil }
            return bm.asCatalogItem
        case .downloads:
            return nil
        }
    }

    func relatedDLCs(for item: CatalogItem) -> [CatalogItem] {
        guard item.category == .games else { return [] }
        let dlcs = dlcIndexByConsole[item.console]?[item.titleId] ?? []
        if settings.hideInvalidItems {
            return dlcs.filter { !$0.isHiddenWhenFilteringInvalid }
        }
        return dlcs.filter { $0.directDownloadURL != nil }
    }

    func downloadItem(for item: CatalogItem) -> DownloadTaskItem? {
        guard let url = item.directDownloadURL else { return nil }
        let key = "\(item.console.rawValue)|\(DownloadKind(category: item.category).rawValue)|\(url.absoluteString)"
        return downloadService.items.first(where: { $0.deduplicationKey == key })
    }

    func consoleTotalCount(_ console: ConsoleType) -> Int {
        let gamesKey = CatalogKey(console: console, category: .games)
        return catalogCounts[gamesKey] ?? 0
    }

    private func visibleCount(in items: [CatalogItem]) -> Int {
        if settings.hideInvalidItems {
            return items.reduce(into: 0) { count, item in
                if !item.isHiddenWhenFilteringInvalid { count += 1 }
            }
        }
        return items.count
    }

    // MARK: - Bookmarks

    func isBookmarked(_ item: CatalogItem) -> Bool {
        bookmarks.contains { $0.id == item.bookmarkKey }
    }

    func toggleBookmark(for item: CatalogItem) {
        if let idx = bookmarks.firstIndex(where: { $0.id == item.bookmarkKey }) {
            bookmarks.remove(at: idx)
        } else {
            bookmarks.insert(BookmarkItem(from: item), at: 0)
        }
        persistBookmarks()
    }

    func removeBookmark(id: String) {
        bookmarks.removeAll { $0.id == id }
        if selectedBookmarkID == id {
            selectedBookmarkID = bookmarks.first?.id
        }
        persistBookmarks()
    }

    func exportBookmarks() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "nps-bookmarks.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try AppDataStore.exportBookmarksJSON(bookmarks)
            try data.write(to: url, options: .atomic)
        } catch {
            alertInfo = AppAlert(title: L10n.tr("alert.error_title"), message: error.localizedDescription)
        }
    }

    func importBookmarks() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            let imported = try AppDataStore.importBookmarksJSON(data)
            var existingIDs = Set(bookmarks.map(\.id))
            var addedCount = 0
            for item in imported where existingIDs.insert(item.id).inserted {
                bookmarks.append(item)
                addedCount += 1
            }
            persistBookmarks()
            alertInfo = AppAlert(
                title: L10n.tr("bookmarks.title"),
                message: L10n.tr("bookmarks.imported", addedCount)
            )
        } catch {
            alertInfo = AppAlert(title: L10n.tr("alert.error_title"), message: error.localizedDescription)
        }
    }

    private func persistBookmarks() {
        let snapshot = bookmarks
        let store = dataStore
        Task.detached(priority: .utility) {
            try? await store.saveBookmarks(snapshot)
        }
    }

    // MARK: - Downloading

    func hasCompatPack(for titleId: String) -> Bool {
        compatPackIndex[titleId]?.hasAny ?? false
    }

    func requestDownloads(
        for items: [CatalogItem],
        includeBase: Bool,
        includeUpdate: Bool,
        includeCompatPack: Bool,
        includeRAP: Bool
    ) {
        refreshDiskSpace()
        if includeBase, let available = availableDiskSpaceBytes {
            let estimatedBytes: Int64 = items.reduce(0) { acc, item in
                guard item.directDownloadURL != nil, let size = item.fileSize, size > 0 else { return acc }
                let multiplier: Int64 = (settings.extractAfterDownloading && item.console != .ps3) ? 2 : 1
                return acc + (size * multiplier)
            }
            if estimatedBytes > 0 && estimatedBytes > available {
                pendingLowSpaceRequest = PendingDownloadRequest(
                    requiredBytes: estimatedBytes,
                    availableBytes: available,
                    items: items,
                    includeBase: includeBase,
                    includeUpdate: includeUpdate,
                    includeCompatPack: includeCompatPack,
                    includeRAP: includeRAP
                )
                return
            }
        }

        enqueueDownloads(
            for: items,
            includeBase: includeBase,
            includeUpdate: includeUpdate,
            includeCompatPack: includeCompatPack,
            includeRAP: includeRAP
        )
    }

    func confirmPendingLowSpaceDownload() {
        guard let req = pendingLowSpaceRequest else { return }
        pendingLowSpaceRequest = nil
        enqueueDownloads(
            for: req.items,
            includeBase: req.includeBase,
            includeUpdate: req.includeUpdate,
            includeCompatPack: req.includeCompatPack,
            includeRAP: req.includeRAP
        )
    }

    func enqueueDownloads(
        for items: [CatalogItem],
        includeBase: Bool,
        includeUpdate: Bool,
        includeCompatPack: Bool,
        includeRAP: Bool
    ) {
        for item in items {
            if includeBase, let url = item.directDownloadURL {
                let kind = DownloadKind(category: item.category)
                let task = DownloadTaskItem(
                    titleId: item.titleId,
                    contentId: item.contentId,
                    name: item.name,
                    console: item.console,
                    kind: kind,
                    downloadURL: url,
                    zrif: item.zrif,
                    expectedSHA256: item.sha256
                )
                downloadService.enqueue(task)
            }

            if includeRAP, let rapURL = item.validRAPURL {
                let task = DownloadTaskItem(
                    titleId: item.titleId,
                    contentId: item.contentId,
                    name: item.name,
                    console: item.console,
                    kind: .rap,
                    downloadURL: rapURL
                )
                downloadService.enqueue(task)
            }

            if includeCompatPack && item.console == .psv && item.category == .games {
                if let pair = compatPackIndex[item.titleId] {
                    if let pack = pair.pack {
                        let task = DownloadTaskItem(
                            titleId: item.titleId,
                            contentId: item.contentId,
                            name: item.name,
                            console: .psv,
                            kind: .compatPack,
                            downloadURL: pack.downloadURL,
                            chainedPatchURL: pair.patch?.downloadURL
                        )
                        downloadService.enqueue(task)
                    } else if let patch = pair.patch {
                        let task = DownloadTaskItem(
                            titleId: item.titleId,
                            contentId: item.contentId,
                            name: item.name,
                            console: .psv,
                            kind: .compatPatch,
                            downloadURL: patch.downloadURL
                        )
                        downloadService.enqueue(task)
                    }
                }
            }

            if includeUpdate && item.category == .games {
                if item.console == .psv {
                    Task { [weak self] in
                        await self?.enqueueLatestVitaUpdate(for: item)
                    }
                } else if item.console == .ps3 {
                    Task { [weak self] in
                        await self?.enqueuePS3Updates(for: item)
                    }
                }
            }
        }
    }

    func downloadAllRelatedDLCs(for item: CatalogItem) {
        let dlcs = relatedDLCs(for: item)
        guard !dlcs.isEmpty else { return }
        requestDownloads(
            for: dlcs,
            includeBase: true,
            includeUpdate: false,
            includeCompatPack: false,
            includeRAP: item.console == .ps3 || item.console == .psp
        )
    }

    private func enqueueLatestVitaUpdate(for item: CatalogItem) async {
        do {
            if let pkgInfo = try await catalogService.fetchVitaUpdatePackage(titleId: item.titleId) {
                let versionSuffix = pkgInfo.version.map { " (v\($0))" } ?? ""
                let task = DownloadTaskItem(
                    titleId: item.titleId,
                    contentId: item.contentId,
                    name: "\(item.name)\(versionSuffix)",
                    console: .psv,
                    kind: .update,
                    downloadURL: pkgInfo.url
                )
                downloadService.enqueue(task)
                return
            }

            let updatesKey = CatalogKey(console: .psv, category: .updates)
            let updates: [CatalogItem]
            if let cached = catalogCache[updatesKey] {
                updates = cached
            } else {
                updates = await dataStore.loadCatalog(for: updatesKey)
            }
            if let match = updates.last(where: { $0.titleId == item.titleId }),
               let url = match.directDownloadURL {
                let task = DownloadTaskItem(
                    titleId: item.titleId,
                    contentId: item.contentId,
                    name: item.name,
                    console: .psv,
                    kind: .update,
                    downloadURL: url,
                    expectedSHA256: match.sha256
                )
                downloadService.enqueue(task)
            } else {
                alertInfo = AppAlert(
                    title: item.name,
                    message: L10n.tr("alert.no_updates_found", item.titleId)
                )
            }
        } catch {
            NPSLog.network.warning("Could not fetch Vita update for \(item.titleId): \(error.localizedDescription)")
        }
    }

    private func enqueuePS3Updates(for item: CatalogItem) async {
        do {
            let packages = try await catalogService.fetchPS3UpdatePackages(titleId: item.titleId)
            guard !packages.isEmpty else {
                alertInfo = AppAlert(
                    title: item.name,
                    message: L10n.tr("alert.no_updates_found", item.titleId)
                )
                return
            }
            for pkg in packages {
                let versionSuffix = pkg.version.map { " (v\($0))" } ?? ""
                let task = DownloadTaskItem(
                    titleId: item.titleId,
                    contentId: item.contentId,
                    name: "\(item.name)\(versionSuffix)",
                    console: .ps3,
                    kind: .update,
                    downloadURL: pkg.url
                )
                downloadService.enqueue(task)
            }
        } catch {
            NPSLog.network.warning("Could not fetch PS3 updates for \(item.titleId): \(error.localizedDescription)")
        }
    }

    // MARK: - Settings

    func saveSettings(_ updated: AppSettingsSnapshot) {
        let filterChanged = updated.hideInvalidItems != settings.hideInvalidItems
        settings = updated
        settingsStore.save(updated)
        downloadService.updateSettings(updated)
        refreshDiskSpace()
        if filterChanged {
            for (key, items) in catalogCache {
                catalogCounts[key] = visibleCount(in: items)
            }
            applyFiltersAndSorting()
        }
    }

    func resetSettings() -> AppSettingsSnapshot {
        let fresh = settingsStore.resetToDefaults()
        saveSettings(fresh)
        return fresh
    }

    // MARK: - App Update Check

    func checkForUpdates(silentIfUpToDate: Bool = false) async {
        do {
            if let release = try await updateChecker.fetchLatestRelease() {
                if AppUpdateChecker.isNewerVersion(release.version, than: Self.currentAppVersion) {
                    updateReleaseInfo = release
                } else if !silentIfUpToDate {
                    alertInfo = AppAlert(
                        title: L10n.tr("alert.up_to_date_title"),
                        message: L10n.tr("alert.up_to_date_body", Self.currentAppVersion)
                    )
                }
            }
        } catch {
            if !silentIfUpToDate {
                alertInfo = AppAlert(
                    title: L10n.tr("alert.error_title"),
                    message: error.localizedDescription
                )
            }
        }
    }

    private func rebuildCompatIndex(from entries: [CompatPackEntry]) {
        var index: [String: CompatPackPair] = [:]
        for entry in entries {
            var pair = index[entry.titleId] ?? CompatPackPair()
            if entry.isPatch {
                pair.patch = entry
            } else {
                pair.pack = entry
            }
            index[entry.titleId] = pair
        }
        compatPackIndex = index
    }

    private func rebuildDLCIndex(for console: ConsoleType, items: [CatalogItem]) {
        var grouped: [String: [CatalogItem]] = [:]
        for item in items where !item.titleId.isEmpty {
            grouped[item.titleId, default: []].append(item)
        }
        dlcIndexByConsole[console] = grouped
    }
}

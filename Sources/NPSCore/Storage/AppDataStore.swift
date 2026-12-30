import Foundation

public actor AppDataStore {
    public let baseDirectory: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.baseDirectory = appSupport.appendingPathComponent("JK3Y.NPS-Browser", isDirectory: true)
        }

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    private func ensureBaseDirectory() throws {
        if !fileManager.fileExists(atPath: baseDirectory.path) {
            try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        }
    }

    private func writeAtomic<T: Encodable>(_ value: T, to filename: String) throws {
        try ensureBaseDirectory()
        let url = baseDirectory.appendingPathComponent(filename)
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }

    private func read<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = baseDirectory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    // MARK: - Catalogs

    public func loadCatalog(for key: CatalogKey) -> [CatalogItem] {
        read([CatalogItem].self, from: key.storageFilename) ?? []
    }

    public func saveCatalog(_ items: [CatalogItem], for key: CatalogKey) throws {
        try writeAtomic(items, to: key.storageFilename)
    }

    // MARK: - Compat Packs

    public func loadCompatPacks() -> [CompatPackEntry] {
        read([CompatPackEntry].self, from: "compat_packs.json") ?? []
    }

    public func saveCompatPacks(_ entries: [CompatPackEntry]) throws {
        try writeAtomic(entries, to: "compat_packs.json")
    }

    // MARK: - Bookmarks

    public func loadBookmarks() -> [BookmarkItem] {
        read([BookmarkItem].self, from: "bookmarks.json") ?? []
    }

    public func saveBookmarks(_ bookmarks: [BookmarkItem]) throws {
        try writeAtomic(bookmarks, to: "bookmarks.json")
    }

    public static func exportBookmarksJSON(_ bookmarks: [BookmarkItem]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(bookmarks)
    }

    public static func importBookmarksJSON(_ data: Data) throws -> [BookmarkItem] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([BookmarkItem].self, from: data)
    }

    // MARK: - Download Queue

    public func loadDownloads() -> [DownloadTaskItem] {
        read([DownloadTaskItem].self, from: "downloads.json") ?? []
    }

    public func saveDownloads(_ downloads: [DownloadTaskItem]) throws {
        try writeAtomic(downloads, to: "downloads.json")
    }

    public func hasDownloadsFile() -> Bool {
        fileManager.fileExists(atPath: baseDirectory.appendingPathComponent("downloads.json").path)
    }
}

/// Imports the legacy v1.x PropertyList-encoded download queue from UserDefaults["downloads"].
public enum LegacyQueueMigrator {
    private struct LegacyDownloadList: Decodable {
        let items: [LegacyDLItem]
    }

    private struct LegacyDLItem: Decodable {
        let titleId: String?
        let name: String?
        let downloadUrl: URL?
        let progress: Double?
        let zrif: String?
        let status: String?
        let resumeData: Data?
        let destinationURL: URL?
        let consoleType: String?
        let fileType: String?
    }

    public static func importLegacyDownloads(from defaults: UserDefaults = .standard) -> [DownloadTaskItem] {
        guard let data = defaults.data(forKey: "downloads"),
              let list = try? PropertyListDecoder().decode(LegacyDownloadList.self, from: data)
        else {
            return []
        }

        return list.items.compactMap { item in
            guard let url = item.downloadUrl else { return nil }
            let console = ConsoleType(rawValue: item.consoleType ?? "PSV") ?? .psv
            let kind = DownloadKind(rawValue: item.fileType ?? "Game") ?? .game
            let statusText = item.status ?? ""
            let state: DownloadState
            if statusText.contains("Complete") || statusText.contains("Missing zRIF") {
                state = .completed(note: statusText)
            } else {
                state = .paused
            }
            return DownloadTaskItem(
                titleId: item.titleId ?? "",
                name: item.name ?? url.lastPathComponent,
                console: console,
                kind: kind,
                downloadURL: url,
                zrif: item.zrif,
                state: state,
                progress: min(max((item.progress ?? 0) / 100.0, 0), 1),
                downloadedFilePath: item.destinationURL?.path,
                revealedPath: item.destinationURL?.path,
                resumeData: item.resumeData
            )
        }
    }
}

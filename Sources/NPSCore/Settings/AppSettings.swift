import Foundation

public struct AppSettingsSnapshot: Codable, Equatable, Sendable {
    public var sourceURLs: [String: String]
    public var compatPackURL: String
    public var compatPatchURL: String

    public var downloadDirectoryPath: String
    public var extractionDirectoryPath: String
    public var maxConcurrentDownloads: Int

    public var extractAfterDownloading: Bool
    public var keepPkgAfterExtraction: Bool
    public var saveAsZip: Bool
    public var createLicense: Bool
    public var compressPSPISO: Bool
    public var pspCompressionFactor: Int
    public var verifySHA256: Bool
    public var prettyPS3Filenames: Bool
    public var hideInvalidItems: Bool
    public var checkForUpdatesOnLaunch: Bool

    public static let defaultCompatPackURL = "https://gitlab.com/nopaystation_repos/nps_compati_packs/raw/master/entries.txt"
    public static let defaultCompatPatchURL = "https://gitlab.com/nopaystation_repos/nps_compati_packs/raw/master/entries_patch.txt"

    public static var defaultLibraryDirectory: URL {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        return downloads.appendingPathComponent("NPS Downloads", isDirectory: true)
    }

    public static func makeDefault() -> AppSettingsSnapshot {
        var urls: [String: String] = [:]
        for key in CatalogKey.allSupported {
            urls[key.id] = key.defaultTSVURL.absoluteString
        }
        let defaultPath = defaultLibraryDirectory.path
        return AppSettingsSnapshot(
            sourceURLs: urls,
            compatPackURL: defaultCompatPackURL,
            compatPatchURL: defaultCompatPatchURL,
            downloadDirectoryPath: defaultPath,
            extractionDirectoryPath: defaultPath,
            maxConcurrentDownloads: 3,
            extractAfterDownloading: true,
            keepPkgAfterExtraction: false,
            saveAsZip: false,
            createLicense: true,
            compressPSPISO: false,
            pspCompressionFactor: 1,
            verifySHA256: true,
            prettyPS3Filenames: true,
            hideInvalidItems: true,
            checkForUpdatesOnLaunch: false
        )
    }

    public func sourceURL(for key: CatalogKey) -> URL? {
        guard let raw = sourceURLs[key.id]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return Self.parseLocationURL(raw)
    }

    public mutating func setSourceURL(_ value: String, for key: CatalogKey) {
        sourceURLs[key.id] = value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var compatPackResolvedURL: URL? {
        let trimmed = compatPackURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Self.parseLocationURL(trimmed)
    }

    public var compatPatchResolvedURL: URL? {
        let trimmed = compatPatchURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Self.parseLocationURL(trimmed)
    }

    public var downloadDirectoryURL: URL {
        resolvedDirectory(from: downloadDirectoryPath)
    }

    public var extractionDirectoryURL: URL {
        resolvedDirectory(from: extractionDirectoryPath)
    }

    private func resolvedDirectory(from rawPath: String) -> URL {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Self.defaultLibraryDirectory }
        if trimmed.hasPrefix("file://"), let url = URL(string: trimmed) {
            return url
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, isDirectory: true)
    }

    public static func parseLocationURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            let expanded = (trimmed as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded)
        }
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: encoded), url.scheme != nil {
            return url
        }
        return nil
    }
}

public final class AppSettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let snapshotKey = "nps_settings_v2"
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> AppSettingsSnapshot {
        lock.lock()
        defer { lock.unlock() }

        if let data = defaults.data(forKey: snapshotKey),
           var decoded = try? JSONDecoder().decode(AppSettingsSnapshot.self, from: data) {
            // Ensure all current official catalog keys have defaults and upgrade http -> https for nopaystation.com
            for key in CatalogKey.allSupported {
                if let existing = decoded.sourceURLs[key.id] {
                    if existing.hasPrefix("http://nopaystation.com/") {
                        decoded.sourceURLs[key.id] = existing.replacingOccurrences(
                            of: "http://nopaystation.com/",
                            with: "https://nopaystation.com/"
                        )
                    }
                } else {
                    decoded.sourceURLs[key.id] = key.defaultTSVURL.absoluteString
                }
            }
            decoded.maxConcurrentDownloads = min(max(decoded.maxConcurrentDownloads, 1), 10)
            decoded.pspCompressionFactor = min(max(decoded.pspCompressionFactor, 1), 9)
            return decoded
        }

        // One-time import from legacy v1.x SwiftyUserDefaults keys
        var migrated = AppSettingsSnapshot.makeDefault()
        migrateLegacyKeys(into: &migrated)
        saveUnlocked(migrated)
        return migrated
    }

    public func save(_ snapshot: AppSettingsSnapshot) {
        lock.lock()
        defer { lock.unlock() }
        var normalized = snapshot
        normalized.maxConcurrentDownloads = min(max(normalized.maxConcurrentDownloads, 1), 10)
        normalized.pspCompressionFactor = min(max(normalized.pspCompressionFactor, 1), 9)
        saveUnlocked(normalized)
    }

    @discardableResult
    public func resetToDefaults() -> AppSettingsSnapshot {
        let fresh = AppSettingsSnapshot.makeDefault()
        save(fresh)
        return fresh
    }

    private func saveUnlocked(_ snapshot: AppSettingsSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotKey)
        }
    }

    private func migrateLegacyKeys(into settings: inout AppSettingsSnapshot) {
        let legacyMap: [(String, CatalogKey)] = [
            ("src_psv_games", CatalogKey(console: .psv, category: .games)),
            ("src_psv_dlcs", CatalogKey(console: .psv, category: .dlcs)),
            ("src_psv_themes", CatalogKey(console: .psv, category: .themes)),
            ("src_psp_games", CatalogKey(console: .psp, category: .games)),
            ("src_psx_games", CatalogKey(console: .psx, category: .games)),
            ("src_ps3_games", CatalogKey(console: .ps3, category: .games)),
            ("src_ps3_dlcs", CatalogKey(console: .ps3, category: .dlcs)),
            ("src_ps3_themes", CatalogKey(console: .ps3, category: .themes)),
            ("src_ps3_avatars", CatalogKey(console: .ps3, category: .avatars))
        ]

        for (legacyKey, catalogKey) in legacyMap {
            if let url = defaults.url(forKey: legacyKey) {
                var str = url.absoluteString
                if str.hasPrefix("http://nopaystation.com/") {
                    str = str.replacingOccurrences(of: "http://nopaystation.com/", with: "https://nopaystation.com/")
                }
                settings.sourceURLs[catalogKey.id] = str
            }
        }

        if let cpack = defaults.url(forKey: "src_compatPacks") {
            settings.compatPackURL = cpack.absoluteString
        }
        if let cpatch = defaults.url(forKey: "src_compatPatch") {
            settings.compatPatchURL = cpatch.absoluteString
        }
        if let dlFolder = defaults.url(forKey: "dl_library_folder") {
            settings.downloadDirectoryPath = dlFolder.path
        }
        if let xtFolder = defaults.url(forKey: "xt_library_folder") {
            settings.extractionDirectoryPath = xtFolder.path
        }
        if defaults.object(forKey: "dl_concurrent_downloads") != nil {
            let count = defaults.integer(forKey: "dl_concurrent_downloads")
            if count > 0 { settings.maxConcurrentDownloads = min(max(count, 1), 10) }
        }
        if defaults.object(forKey: "xt_extract_after_downloading") != nil {
            settings.extractAfterDownloading = defaults.bool(forKey: "xt_extract_after_downloading")
        }
        if defaults.object(forKey: "xt_keep_pkg") != nil {
            settings.keepPkgAfterExtraction = defaults.bool(forKey: "xt_keep_pkg")
        }
        if defaults.object(forKey: "xt_save_as_zip") != nil {
            settings.saveAsZip = defaults.bool(forKey: "xt_save_as_zip")
        }
        if defaults.object(forKey: "xt_create_license") != nil {
            settings.createLicense = defaults.bool(forKey: "xt_create_license")
        }
        if defaults.object(forKey: "xt_compress_psp_iso") != nil {
            settings.compressPSPISO = defaults.bool(forKey: "xt_compress_psp_iso")
        }
        if defaults.object(forKey: "xt_compression_factor") != nil {
            let factor = defaults.integer(forKey: "xt_compression_factor")
            if factor > 0 { settings.pspCompressionFactor = min(max(factor, 1), 9) }
        }
        if defaults.object(forKey: "dsp_hide_invalid_url_items") != nil {
            settings.hideInvalidItems = defaults.bool(forKey: "dsp_hide_invalid_url_items")
        }
    }
}

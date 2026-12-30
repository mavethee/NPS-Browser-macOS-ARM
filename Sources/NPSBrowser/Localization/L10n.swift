import Foundation
import NPSCore

enum L10n {
    private static let activeBundle: Bundle = {
        // When launched as a packaged .app, Bundle.main has CFBundleLocalizations and resolves user locale cleanly.
        if Bundle.main.bundleURL.pathExtension == "app" {
            return Bundle.main
        }
        #if SWIFT_PACKAGE
        return Bundle.module
        #else
        return Bundle.main
        #endif
    }()

    static func tr(_ key: String) -> String {
        let primary = activeBundle.localizedString(forKey: key, value: nil, table: nil)
        if primary != key {
            return primary
        }
        #if SWIFT_PACKAGE
        let fallback = Bundle.module.localizedString(forKey: key, value: nil, table: nil)
        if fallback != key {
            return fallback
        }
        #endif
        return Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    static func tr(_ key: String, _ args: CVarArg...) -> String {
        String(format: tr(key), arguments: args)
    }

    static func categorySingular(_ category: ContentCategory) -> String {
        switch category {
        case .games: return tr("category.singular.game")
        case .dlcs: return tr("category.singular.dlc")
        case .themes: return tr("category.singular.theme")
        case .updates: return tr("category.singular.update")
        case .demos: return tr("category.singular.demo")
        case .avatars: return tr("category.singular.avatar")
        }
    }

    static func categoryPlural(_ category: ContentCategory) -> String {
        switch category {
        case .games: return tr("category.plural.games")
        case .dlcs: return tr("category.plural.dlcs")
        case .themes: return tr("category.plural.themes")
        case .updates: return tr("category.plural.updates")
        case .demos: return tr("category.plural.demos")
        case .avatars: return tr("category.plural.avatars")
        }
    }

    static func catalogTitle(_ key: CatalogKey) -> String {
        "\(key.console.displayName) — \(categoryPlural(key.category))"
    }

    static func catalogShortTitle(_ key: CatalogKey) -> String {
        "\(key.console.rawValue) \(categoryPlural(key.category))"
    }

    static func downloadKind(_ kind: DownloadKind) -> String {
        switch kind {
        case .game: return tr("category.singular.game")
        case .dlc: return tr("category.singular.dlc")
        case .theme: return tr("category.singular.theme")
        case .update: return tr("category.singular.update")
        case .demo: return tr("category.singular.demo")
        case .avatar: return tr("category.singular.avatar")
        case .compatPack: return tr("kind.cpack")
        case .compatPatch: return tr("kind.cpatch")
        case .rap: return "RAP"
        }
    }

    static func regionTitle(_ region: RegionFilter) -> String {
        region == .all ? tr("region.all") : region.rawValue
    }

    static func rapStatus(_ raw: String) -> String {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper == "NOT REQUIRED" { return tr("rap.not_required") }
        if upper == "MISSING" { return tr("rap.missing") }
        if upper.contains("UNLOCK") { return tr("rap.unlock_by_dlc") }
        return raw
    }

    static func sortFieldTitle(_ field: CatalogSortField) -> String {
        switch field {
        case .name: return tr("col.name")
        case .size: return tr("col.size")
        case .modified: return tr("col.modified")
        case .titleId: return tr("col.title_id")
        }
    }

    static func loadStage(_ stage: CatalogLoadStage) -> String {
        switch stage {
        case .downloadingCatalog(let key):
            return tr("loading.downloading_catalog", catalogShortTitle(key))
        case .parsingCatalog(let key):
            return tr("loading.parsing_catalog", catalogShortTitle(key))
        case .downloadingCompatPacks:
            return tr("loading.downloading_cpacks")
        case .downloadingCompatPatches:
            return tr("loading.downloading_cpatches")
        }
    }
}

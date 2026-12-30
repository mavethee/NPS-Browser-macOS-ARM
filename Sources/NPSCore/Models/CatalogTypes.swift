import Foundation

public enum ConsoleType: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case psv = "PSV"
    case ps3 = "PS3"
    case psp = "PSP"
    case psx = "PSX"
    case psm = "PSM"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .psv: return "PS Vita"
        case .ps3: return "PS3"
        case .psp: return "PSP"
        case .psx: return "PSX"
        case .psm: return "PSM"
        }
    }

    public var supportedCategories: [ContentCategory] {
        switch self {
        case .psv: return [.games, .dlcs, .themes, .updates, .demos]
        case .ps3: return [.games, .dlcs, .themes, .avatars, .demos]
        case .psp: return [.games, .dlcs, .themes, .updates, .demos]
        case .psx: return [.games]
        case .psm: return [.games]
        }
    }
}

public enum ContentCategory: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case games = "Game"
    case dlcs = "DLC"
    case themes = "Theme"
    case updates = "Update"
    case demos = "Demo"
    case avatars = "Avatar"

    public var id: String { rawValue }

    public var pluralTitle: String {
        switch self {
        case .games: return "Games"
        case .dlcs: return "DLCs"
        case .themes: return "Themes"
        case .updates: return "Updates"
        case .demos: return "Demos"
        case .avatars: return "Avatars"
        }
    }
}

public struct CatalogKey: Codable, Hashable, Sendable, Identifiable {
    public let console: ConsoleType
    public let category: ContentCategory

    public var id: String { "\(console.rawValue)_\(category.rawValue)" }

    public var displayName: String {
        "\(console.rawValue) \(category.pluralTitle)"
    }

    public var storageFilename: String {
        "catalog_\(console.rawValue.lowercased())_\(category.rawValue.lowercased()).json"
    }

    public init(console: ConsoleType, category: ContentCategory) {
        self.console = console
        self.category = category
    }

    public static var allSupported: [CatalogKey] {
        ConsoleType.allCases.flatMap { console in
            console.supportedCategories.map { CatalogKey(console: console, category: $0) }
        }
    }

    public var defaultTSVURL: URL {
        let base = "https://nopaystation.com/tsv/"
        let file: String
        switch (console, category) {
        case (.psv, .games): file = "PSV_GAMES.tsv"
        case (.psv, .dlcs): file = "PSV_DLCS.tsv"
        case (.psv, .themes): file = "PSV_THEMES.tsv"
        case (.psv, .updates): file = "PSV_UPDATES.tsv"
        case (.psv, .demos): file = "PSV_DEMOS.tsv"
        case (.ps3, .games): file = "PS3_GAMES.tsv"
        case (.ps3, .dlcs): file = "PS3_DLCS.tsv"
        case (.ps3, .themes): file = "PS3_THEMES.tsv"
        case (.ps3, .avatars): file = "PS3_AVATARS.tsv"
        case (.ps3, .demos): file = "PS3_DEMOS.tsv"
        case (.psp, .games): file = "PSP_GAMES.tsv"
        case (.psp, .dlcs): file = "PSP_DLCS.tsv"
        case (.psp, .themes): file = "PSP_THEMES.tsv"
        case (.psp, .updates): file = "PSP_UPDATES.tsv"
        case (.psp, .demos): file = "PSP_DEMOS.tsv"
        case (.psx, .games): file = "PSX_GAMES.tsv"
        case (.psm, .games): file = "PSM_GAMES.tsv"
        default: file = "\(console.rawValue)_\(category.pluralTitle.uppercased()).tsv"
        }
        return URL(string: base + file)!
    }
}

public enum RegionFilter: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case all = "ALL"
    case us = "US"
    case eu = "EU"
    case jp = "JP"
    case asia = "ASIA"
    case int = "INT"

    public var id: String { rawValue }

    public func matches(_ itemRegion: String) -> Bool {
        if self == .all { return true }
        return itemRegion.caseInsensitiveCompare(rawValue) == .orderedSame
    }
}

public enum DownloadKind: String, Codable, Hashable, Sendable {
    case game = "Game"
    case dlc = "DLC"
    case theme = "Theme"
    case update = "Update"
    case demo = "Demo"
    case avatar = "Avatar"
    case compatPack = "CPack"
    case compatPatch = "CPatch"
    case rap = "RAP"

    public init(category: ContentCategory) {
        switch category {
        case .games: self = .game
        case .dlcs: self = .dlc
        case .themes: self = .theme
        case .updates: self = .update
        case .demos: self = .demo
        case .avatars: self = .avatar
        }
    }
}

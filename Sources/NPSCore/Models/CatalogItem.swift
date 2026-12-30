import Foundation

public struct CatalogItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let console: ConsoleType
    public let category: ContentCategory
    public let titleId: String
    public let region: String
    public let name: String
    public let originalName: String?
    public let pkgDirectLink: String
    public let contentId: String
    public let lastModificationDate: Date?
    public let fileSize: Int64?
    public let sha256: String?
    public let zrif: String?
    public let requiredFw: String?
    public let appVersion: String?
    public let rap: String?
    public let downloadRapFile: String?
    public let subType: String?

    public init(
        id: String? = nil,
        console: ConsoleType,
        category: ContentCategory,
        titleId: String,
        region: String,
        name: String,
        originalName: String? = nil,
        pkgDirectLink: String,
        contentId: String = "",
        lastModificationDate: Date? = nil,
        fileSize: Int64? = nil,
        sha256: String? = nil,
        zrif: String? = nil,
        requiredFw: String? = nil,
        appVersion: String? = nil,
        rap: String? = nil,
        downloadRapFile: String? = nil,
        subType: String? = nil
    ) {
        self.console = console
        self.category = category
        self.titleId = titleId
        self.region = region
        self.name = name
        self.originalName = originalName
        self.pkgDirectLink = pkgDirectLink
        self.contentId = contentId
        self.lastModificationDate = lastModificationDate
        self.fileSize = fileSize
        self.sha256 = sha256
        self.zrif = zrif
        self.requiredFw = requiredFw
        self.appVersion = appVersion
        self.rap = rap
        self.downloadRapFile = downloadRapFile
        self.subType = subType
        if let id {
            self.id = id
        } else {
            let discriminator = contentId.isEmpty ? (appVersion ?? pkgDirectLink) : contentId
            self.id = "\(console.rawValue)|\(category.rawValue)|\(region)|\(titleId)|\(discriminator)"
        }
    }

    /// Logical bookmark key compatible across catalog reloads.
    public var bookmarkKey: String {
        "\(console.rawValue)|\(category.rawValue)|\(region)|\(titleId)|\(contentId)"
    }

    public var directDownloadURL: URL? {
        let trimmed = pkgDirectLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.caseInsensitiveCompare("MISSING") != .orderedSame,
              trimmed.caseInsensitiveCompare("CART ONLY") != .orderedSame
        else {
            return nil
        }
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
           let url = URL(string: encoded), url.scheme != nil {
            return url
        }
        return nil
    }

    public var hasValidZRIF: Bool {
        guard let zrif = zrif?.trimmingCharacters(in: .whitespacesAndNewlines), !zrif.isEmpty else {
            return false
        }
        let upper = zrif.uppercased()
        return upper != "MISSING" && upper != "NOT REQUIRED"
    }

    public var validRAPURL: URL? {
        guard let rap = rap?.trimmingCharacters(in: .whitespacesAndNewlines), !rap.isEmpty else {
            return nil
        }
        let upper = rap.uppercased()
        if upper == "MISSING" || upper == "NOT REQUIRED" || upper.contains("UNLOCK") {
            return nil
        }
        if let direct = downloadRapFile?.trimmingCharacters(in: .whitespacesAndNewlines),
           !direct.isEmpty,
           direct.uppercased() != "MISSING",
           let url = URL(string: direct), url.scheme != nil {
            return url
        }
        guard !contentId.isEmpty else { return nil }
        return URL(string: "https://nopaystation.com/tools/rap2file/\(contentId)/\(rap)")
    }

    public var rapStatusLabel: String? {
        guard console == .ps3 || console == .psp else { return nil }
        guard let rap = rap?.trimmingCharacters(in: .whitespacesAndNewlines), !rap.isEmpty else {
            return nil
        }
        let upper = rap.uppercased()
        if upper == "NOT REQUIRED" || upper == "MISSING" || upper.contains("UNLOCK") {
            return rap
        }
        return "RAP"
    }

    public var isHiddenWhenFilteringInvalid: Bool {
        if directDownloadURL == nil { return true }
        if (console == .psv || console == .psm) && category != .updates && category != .demos && !hasValidZRIF {
            return true
        }
        return false
    }

    public var formattedFileSize: String {
        guard let fileSize, fileSize > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    public var formattedRequiredFw: String {
        guard let requiredFw, !requiredFw.isEmpty else { return "—" }
        if let value = Double(requiredFw) {
            return String(format: "%.2f", value)
        }
        return requiredFw
    }

    public func matchesSearchQuery(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        // Support upstream NPS Browser '||' OR search syntax
        let orTerms = trimmed
            .components(separatedBy: "||")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if orTerms.isEmpty { return true }

        return orTerms.contains { term in
            name.localizedCaseInsensitiveContains(term)
                || titleId.localizedCaseInsensitiveContains(term)
                || contentId.localizedCaseInsensitiveContains(term)
                || (originalName?.localizedCaseInsensitiveContains(term) ?? false)
        }
    }
}

public struct BookmarkItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let console: ConsoleType
    public let category: ContentCategory
    public let titleId: String
    public let region: String
    public let name: String
    public let pkgDirectLink: String
    public let contentId: String
    public let zrif: String?
    public let rap: String?
    public let downloadRapFile: String?
    public let sha256: String?
    public let fileSize: Int64?
    public let dateAdded: Date

    public init(from item: CatalogItem, dateAdded: Date = Date()) {
        self.id = item.bookmarkKey
        self.console = item.console
        self.category = item.category
        self.titleId = item.titleId
        self.region = item.region
        self.name = item.name
        self.pkgDirectLink = item.pkgDirectLink
        self.contentId = item.contentId
        self.zrif = item.zrif
        self.rap = item.rap
        self.downloadRapFile = item.downloadRapFile
        self.sha256 = item.sha256
        self.fileSize = item.fileSize
        self.dateAdded = dateAdded
    }

    public var asCatalogItem: CatalogItem {
        CatalogItem(
            id: id,
            console: console,
            category: category,
            titleId: titleId,
            region: region,
            name: name,
            pkgDirectLink: pkgDirectLink,
            contentId: contentId,
            fileSize: fileSize,
            sha256: sha256,
            zrif: zrif,
            rap: rap,
            downloadRapFile: downloadRapFile
        )
    }
}

public struct CompatPackEntry: Codable, Hashable, Sendable {
    public let titleId: String
    public let downloadURL: URL
    public let isPatch: Bool

    public init(titleId: String, downloadURL: URL, isPatch: Bool) {
        self.titleId = titleId
        self.downloadURL = downloadURL
        self.isPatch = isPatch
    }
}

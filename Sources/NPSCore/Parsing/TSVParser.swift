import Foundation

public enum TSVParser {
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static let formatterLock = NSLock()

    public static func parse(data: String, key: CatalogKey) -> [CatalogItem] {
        // Normalize CRLF / CR to LF and drop empty trailing lines
        let normalized = data
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: true)
        guard lines.count > 1 else { return [] }

        // Build header column index map (case-insensitive)
        let headerCols = lines[0]
            .split(separator: "\t", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        var colIndex: [String: Int] = [:]
        for (idx, col) in headerCols.enumerated() {
            colIndex[col] = idx
        }

        func value(_ row: [String], names: [String], fallback: Int? = nil) -> String? {
            for name in names {
                if let idx = colIndex[name], idx < row.count {
                    let v = row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                    return v.isEmpty ? nil : v
                }
            }
            if let fallback, fallback < row.count {
                let v = row[fallback].trimmingCharacters(in: .whitespacesAndNewlines)
                return v.isEmpty ? nil : v
            }
            return nil
        }

        var items: [CatalogItem] = []
        items.reserveCapacity(lines.count - 1)
        var seenIds = Set<String>()

        for line in lines.dropFirst() {
            let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard cols.count >= 4 else { continue }

            let titleId = value(cols, names: ["title id"], fallback: 0) ?? ""
            let region = value(cols, names: ["region"], fallback: 1) ?? ""
            let name = value(cols, names: ["name"], fallback: key.console == .psp && key.category == .games ? 3 : 2) ?? ""

            guard !titleId.isEmpty || !name.isEmpty else { continue }

            let pkgDirectLink = value(cols, names: ["pkg direct link"]) ?? ""
            let contentId = value(cols, names: ["content id"]) ?? ""
            let originalName = value(cols, names: ["original name"])
            let zrif = value(cols, names: ["zrif"])
            let rap = value(cols, names: ["rap"])
            let rawDownloadRap = value(cols, names: ["download .rap file"])
            let sha256 = value(cols, names: ["sha256"])
            let requiredFw = value(cols, names: ["required fw", "required fw version"])
            let appVersion = value(cols, names: ["app version", "update version"])
            let subType = value(cols, names: ["type"])

            let fileSizeStr = value(cols, names: ["file size"])
            let fileSize = fileSizeStr.flatMap { Int64($0) }

            let dateStr = value(cols, names: ["last modification date"])
            let lastModDate = dateStr.flatMap(parseDate)

            let downloadRapFile: String?
            if let rawDownloadRap, !rawDownloadRap.isEmpty, rawDownloadRap.uppercased() != "MISSING" {
                downloadRapFile = rawDownloadRap
            } else if let rap, !rap.isEmpty,
                      rap.uppercased() != "MISSING",
                      rap.uppercased() != "NOT REQUIRED",
                      !rap.uppercased().contains("UNLOCK"),
                      !contentId.isEmpty {
                downloadRapFile = "https://nopaystation.com/tools/rap2file/\(contentId)/\(rap)"
            } else {
                downloadRapFile = nil
            }

            let baseItem = CatalogItem(
                console: key.console,
                category: key.category,
                titleId: titleId,
                region: region,
                name: name,
                originalName: originalName,
                pkgDirectLink: pkgDirectLink,
                contentId: contentId,
                lastModificationDate: lastModDate,
                fileSize: fileSize,
                sha256: sha256,
                zrif: zrif,
                requiredFw: requiredFw,
                appVersion: appVersion,
                rap: rap,
                downloadRapFile: downloadRapFile,
                subType: subType
            )

            // Guarantee unique Identifiable IDs even if upstream TSV contains duplicate rows
            if seenIds.insert(baseItem.id).inserted {
                items.append(baseItem)
            } else {
                let uniqueItem = CatalogItem(
                    id: "\(baseItem.id)#\(items.count)",
                    console: baseItem.console,
                    category: baseItem.category,
                    titleId: baseItem.titleId,
                    region: baseItem.region,
                    name: baseItem.name,
                    originalName: baseItem.originalName,
                    pkgDirectLink: baseItem.pkgDirectLink,
                    contentId: baseItem.contentId,
                    lastModificationDate: baseItem.lastModificationDate,
                    fileSize: baseItem.fileSize,
                    sha256: baseItem.sha256,
                    zrif: baseItem.zrif,
                    requiredFw: baseItem.requiredFw,
                    appVersion: baseItem.appVersion,
                    rap: baseItem.rap,
                    downloadRapFile: baseItem.downloadRapFile,
                    subType: baseItem.subType
                )
                items.append(uniqueItem)
            }
        }

        return items
    }

    private static func parseDate(_ string: String) -> Date? {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return dateFormatter.date(from: string)
    }
}

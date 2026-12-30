import Foundation

public enum TitleUpdateParser {
    public struct PackageInfo: Equatable, Sendable {
        public let url: URL
        public let version: String?
        public let size: Int64?

        public init(url: URL, version: String?, size: Int64?) {
            self.url = url
            self.version = version
            self.size = size
        }
    }

    public static func parseAllPackages(data: Data) -> [PackageInfo] {
        guard !data.isEmpty else { return [] }
        let delegate = ParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { return [] }
        return delegate.packages
    }

    public static func parseAllPackages(xmlString: String) -> [PackageInfo] {
        guard let data = xmlString.data(using: .utf8) else { return [] }
        return parseAllPackages(data: data)
    }

    public static func parseLatestPackage(data: Data) -> PackageInfo? {
        parseAllPackages(data: data).last
    }

    public static func parseLatestPackage(xmlString: String) -> PackageInfo? {
        parseAllPackages(xmlString: xmlString).last
    }

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var packages: [PackageInfo] = []
        private var currentPackageURL: URL?
        private var currentVersion: String?
        private var currentSize: Int64?
        private var currentHybridURL: URL?
        private var currentHybridSize: Int64?

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            switch elementName {
            case "package":
                currentPackageURL = attributeDict["url"].flatMap(URL.init(string:))
                currentVersion = attributeDict["version"]
                currentSize = attributeDict["size"].flatMap(Int64.init)
                currentHybridURL = nil
                currentHybridSize = nil
            case "hybrid_package":
                if let urlStr = attributeDict["url"], let url = URL(string: urlStr) {
                    currentHybridURL = url
                    currentHybridSize = attributeDict["size"].flatMap(Int64.init)
                }
            default:
                break
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if elementName == "package" {
                if let hybrid = currentHybridURL {
                    packages.append(PackageInfo(
                        url: hybrid,
                        version: currentVersion,
                        size: currentHybridSize ?? currentSize
                    ))
                } else if let pkgURL = currentPackageURL {
                    packages.append(PackageInfo(
                        url: pkgURL,
                        version: currentVersion,
                        size: currentSize
                    ))
                }
            }
        }
    }
}

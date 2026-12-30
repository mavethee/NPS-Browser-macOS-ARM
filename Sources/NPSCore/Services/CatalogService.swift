import Foundation

public enum CatalogServiceError: LocalizedError {
    case missingSourceURL(CatalogKey)
    case localFileNotFound(URL)
    case httpError(Int, URL)
    case invalidTextEncoding(URL)

    public var errorDescription: String? {
        switch self {
        case .missingSourceURL(let key):
            return "No source URL configured for \(key.displayName)."
        case .localFileNotFound(let url):
            return "Local source file not found: \(url.path)"
        case .httpError(let code, let url):
            return "Server returned HTTP \(code) for \(url.lastPathComponent)."
        case .invalidTextEncoding(let url):
            return "Unable to decode text from \(url.lastPathComponent)."
        }
    }
}

public enum CatalogLoadStage: Sendable {
    case downloadingCatalog(CatalogKey)
    case parsingCatalog(CatalogKey)
    case downloadingCompatPacks
    case downloadingCompatPatches
}

public final class CatalogService: @unchecked Sendable {
    private let session: URLSession
    private let ps3UpdateSession: URLSession

    public init(session: URLSession = .shared, ps3UpdateSession: URLSession? = nil) {
        self.session = session
        if let ps3UpdateSession {
            self.ps3UpdateSession = ps3UpdateSession
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            self.ps3UpdateSession = URLSession(
                configuration: config,
                delegate: PS3UpdateTrustDelegate(),
                delegateQueue: nil
            )
        }
    }

    public func fetchCatalog(
        for key: CatalogKey,
        from url: URL,
        onStage: (@Sendable (CatalogLoadStage) -> Void)? = nil
    ) async throws -> [CatalogItem] {
        onStage?(.downloadingCatalog(key))
        let text = try await fetchText(from: url)
        onStage?(.parsingCatalog(key))
        let items = TSVParser.parse(data: text, key: key)
        NPSLog.network.info("Loaded \(items.count) items for \(key.displayName)")
        return items
    }

    public func fetchCompatPacks(
        packURL: URL?,
        patchURL: URL?,
        onStage: (@Sendable (CatalogLoadStage) -> Void)? = nil
    ) async throws -> [CompatPackEntry] {
        var combined: [CompatPackEntry] = []

        if let packURL {
            onStage?(.downloadingCompatPacks)
            let text = try await fetchText(from: packURL)
            combined.append(contentsOf: CompatPackParser.parse(data: text, isPatch: false))
        }

        if let patchURL {
            onStage?(.downloadingCompatPatches)
            let text = try await fetchText(from: patchURL)
            combined.append(contentsOf: CompatPackParser.parse(data: text, isPatch: true))
        }

        return combined
    }

    public func fetchVitaUpdatePackage(titleId: String) async throws -> TitleUpdateParser.PackageInfo? {
        guard let url = VitaUpdateURLGenerator.updateURL(for: titleId) else {
            return nil
        }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            if http.statusCode == 404 { return nil }
            throw CatalogServiceError.httpError(http.statusCode, url)
        }
        return TitleUpdateParser.parseLatestPackage(data: data)
    }

    public func fetchPS3UpdatePackages(titleId: String) async throws -> [TitleUpdateParser.PackageInfo] {
        let trimmed = titleId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: "https://a0.ww.np.dl.playstation.net/tpl/np/\(trimmed)/\(trimmed)-ver.xml")
        else {
            return []
        }

        let (data, response) = try await ps3UpdateSession.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            if http.statusCode == 404 { return [] }
            throw CatalogServiceError.httpError(http.statusCode, url)
        }
        return TitleUpdateParser.parseAllPackages(data: data)
    }

    private func fetchText(from url: URL) async throws -> String {
        if url.isFileURL {
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw CatalogServiceError.localFileNotFound(url)
            }
            let data = try Data(contentsOf: url)
            return try decodeText(data, source: url)
        }

        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw CatalogServiceError.httpError(http.statusCode, url)
        }
        return try decodeText(data, source: url)
    }

    private func decodeText(_ data: Data, source: URL) throws -> String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return latin1
        }
        throw CatalogServiceError.invalidTextEncoding(source)
    }
}

/// Scoped TLS delegate strictly for Sony's PS3 update host, which uses a private SCEI root CA.
private final class PS3UpdateTrustDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private static let allowedHost = "a0.ww.np.dl.playstation.net"

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           challenge.protectionSpace.host == Self.allowedHost,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }
}

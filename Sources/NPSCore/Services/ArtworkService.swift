import Foundation
import AppKit

public final class ArtworkService: @unchecked Sendable {
    private let session: URLSession
    private let cache = NSCache<NSString, NSImage>()

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 128 * 1024 * 1024)
            config.requestCachePolicy = .returnCacheDataElseLoad
            config.timeoutIntervalForRequest = 15
            self.session = URLSession(configuration: config)
        }
        cache.countLimit = 250
    }

    public static func artworkURL(for item: CatalogItem) -> URL? {
        let contentId = item.contentId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !contentId.isEmpty else { return nil }

        let (country, language): (String, String)
        switch item.region.uppercased() {
        case "EU": (country, language) = ("GB", "en")
        case "JP": (country, language) = ("JP", "ja")
        case "ASIA": (country, language) = ("SG", "en")
        default: (country, language) = ("US", "en")
        }

        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        guard let encodedId = contentId.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: "https://store.playstation.com/store/api/chihiro/00_09_000/container/\(country)/\(language)/999/\(encodedId)/image?w=248&h=248")
    }

    @MainActor
    public func fetchImage(for item: CatalogItem) async -> NSImage? {
        guard let url = Self.artworkURL(for: item) else { return nil }
        let cacheKey = url.absoluteString as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }

        do {
            try Task.checkCancellation()
            let (data, response) = try await session.data(from: url)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let image = NSImage(data: data)
            else {
                return nil
            }
            cache.setObject(image, forKey: cacheKey)
            return image
        } catch {
            return nil
        }
    }
}

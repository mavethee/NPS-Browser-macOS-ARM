import Foundation

public struct ReleaseInfo: Sendable, Equatable {
    public let version: String
    public let htmlURL: URL
    public let notes: String
}

public final class AppUpdateChecker: @unchecked Sendable {
    private let repoSlug: String
    private let session: URLSession

    public init(repoSlug: String = "mavethee/NPS-Browser-macOS-ARM", session: URLSession = .shared) {
        self.repoSlug = repoSlug
        self.session = session
    }

    private struct GitHubReleaseDTO: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
    }

    public func fetchLatestRelease() async throws -> ReleaseInfo? {
        guard let url = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        let dto = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
        guard let htmlURL = URL(string: dto.html_url) else { return nil }
        let cleanVersion = dto.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        return ReleaseInfo(version: cleanVersion, htmlURL: htmlURL, notes: dto.body ?? "")
    }

    public static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
        candidate.compare(current, options: .numeric) == .orderedDescending
    }
}

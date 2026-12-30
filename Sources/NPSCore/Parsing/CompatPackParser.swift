import Foundation

public enum CompatPackParser {
    public static let defaultBaseURL = "https://gitlab.com/nopaystation_repos/nps_compati_packs/raw/master/"

    public static func parse(data: String, isPatch: Bool, baseURL: String = defaultBaseURL) -> [CompatPackEntry] {
        let normalized = data
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var results: [CompatPackEntry] = []
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            let path = line.components(separatedBy: "=").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !path.isEmpty else { continue }

            let pathComponents = path.split(separator: "/").map(String.init)
            let titleId: String
            if isPatch {
                guard pathComponents.count >= 2 else { continue }
                titleId = pathComponents[1]
            } else {
                guard !pathComponents.isEmpty else { continue }
                titleId = pathComponents[0]
            }

            guard !titleId.isEmpty, let url = URL(string: baseURL + path) else { continue }
            results.append(CompatPackEntry(titleId: titleId, downloadURL: url, isPatch: isPatch))
        }
        return results
    }
}

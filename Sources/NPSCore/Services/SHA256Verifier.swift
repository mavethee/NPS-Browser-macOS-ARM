import Foundation
import CryptoKit

public enum SHA256Verifier {
    public enum VerificationResult: Equatable, Sendable {
        case matched
        case mismatch(expected: String, actual: String)
        case skipped
    }

    public static func computeSHA256(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        let chunkSize = 1024 * 1024 // 1 MB streaming buffer
        while true {
            let chunk = try handle.read(upToCount: chunkSize)
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func verify(fileURL: URL, expectedHash: String?) throws -> VerificationResult {
        guard let raw = expectedHash?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.count == 64 else {
            return .skipped
        }
        let expected = raw.lowercased()
        let actual = try computeSHA256(of: fileURL)
        if actual == expected {
            return .matched
        }
        return .mismatch(expected: expected, actual: actual)
    }
}

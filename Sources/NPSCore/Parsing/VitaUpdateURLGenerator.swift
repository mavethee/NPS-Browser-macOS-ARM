import Foundation
import CryptoKit

/// Native Swift replacement for the legacy x86_64 `vitaupdatelinks` binary.
public enum VitaUpdateURLGenerator {
    private static let hmacKeyBytes: [UInt8] = [
        0xE5, 0xE2, 0x78, 0xAA, 0x1E, 0xE3, 0x40, 0x82,
        0xA0, 0x88, 0x27, 0x9C, 0x83, 0xF9, 0xBB, 0xC8,
        0x06, 0x82, 0x1C, 0x52, 0xF2, 0xAB, 0x5D, 0x2B,
        0x4A, 0xBD, 0x99, 0x54, 0x50, 0x35, 0x51, 0x14
    ]

    public static func hmacHex(for titleId: String) -> String {
        let trimmed = titleId.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = SymmetricKey(data: Data(hmacKeyBytes))
        let message = Data("np_\(trimmed)".utf8)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: key)
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    public static func updateURL(for titleId: String) -> URL? {
        let trimmed = titleId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let hash = hmacHex(for: trimmed)
        return URL(string: "http://gs-sec.ww.np.dl.playstation.net/pl/np/\(trimmed)/\(hash)/\(trimmed)-ver.xml")
    }
}

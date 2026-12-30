import Foundation

public enum DownloadState: Codable, Equatable, Sendable {
    case queued
    case downloading
    case verifying
    case extracting
    case paused
    case completed(note: String?)
    case failed(message: String)

    public var isActive: Bool {
        switch self {
        case .queued, .downloading, .verifying, .extracting:
            return true
        case .paused, .completed, .failed:
            return false
        }
    }

    public var isTerminalOrRemovable: Bool {
        switch self {
        case .completed, .failed, .paused:
            return true
        case .queued, .downloading, .verifying, .extracting:
            return false
        }
    }

    public var canPause: Bool {
        switch self {
        case .queued, .downloading:
            return true
        default:
            return false
        }
    }

    public var canResume: Bool {
        switch self {
        case .paused, .failed:
            return true
        default:
            return false
        }
    }

    public var canReveal: Bool {
        if case .completed = self { return true }
        return false
    }
}

public struct DownloadTaskItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let titleId: String
    public let contentId: String
    public let name: String
    public let console: ConsoleType
    public let kind: DownloadKind
    public let downloadURL: URL
    public let zrif: String?
    public let expectedSHA256: String?
    public var state: DownloadState
    public var progress: Double
    public var bytesDownloaded: Int64
    public var totalBytes: Int64
    public var bytesPerSecond: Double
    public var estimatedSecondsRemaining: Double?
    public var downloadedFilePath: String?
    public var revealedPath: String?
    public var resumeData: Data?
    public var chainedPatchURL: URL?
    public let createdAt: Date
    public var completedAt: Date?

    public init(
        id: UUID = UUID(),
        titleId: String,
        contentId: String = "",
        name: String,
        console: ConsoleType,
        kind: DownloadKind,
        downloadURL: URL,
        zrif: String? = nil,
        expectedSHA256: String? = nil,
        state: DownloadState = .queued,
        progress: Double = 0,
        bytesDownloaded: Int64 = 0,
        totalBytes: Int64 = 0,
        bytesPerSecond: Double = 0,
        estimatedSecondsRemaining: Double? = nil,
        downloadedFilePath: String? = nil,
        revealedPath: String? = nil,
        resumeData: Data? = nil,
        chainedPatchURL: URL? = nil,
        createdAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.titleId = titleId
        self.contentId = contentId
        self.name = name
        self.console = console
        self.kind = kind
        self.downloadURL = downloadURL
        self.zrif = zrif
        self.expectedSHA256 = expectedSHA256
        self.state = state
        self.progress = progress
        self.bytesDownloaded = bytesDownloaded
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
        self.estimatedSecondsRemaining = estimatedSecondsRemaining
        self.downloadedFilePath = downloadedFilePath
        self.revealedPath = revealedPath
        self.resumeData = resumeData
        self.chainedPatchURL = chainedPatchURL
        self.createdAt = createdAt
        self.completedAt = completedAt
    }

    public var deduplicationKey: String {
        "\(console.rawValue)|\(kind.rawValue)|\(downloadURL.absoluteString)"
    }
}

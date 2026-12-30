import Foundation

public enum ExtractionError: LocalizedError, Equatable {
    case pkg2zipNotFound
    case missingDownloadedFile(String)
    case processFailed(exitCode: Int32, output: String)
    case ioFailed(String)

    public var errorDescription: String? {
        switch self {
        case .pkg2zipNotFound:
            return "Bundled pkg2zip executable was not found."
        case .missingDownloadedFile(let path):
            return "Downloaded file not found at \(path)."
        case .processFailed(let code, let output):
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "Extraction failed with exit code \(code)."
            }
            return "Extraction failed (code \(code)): \(trimmed)"
        case .ioFailed(let message):
            return "Filesystem error: \(message)"
        }
    }
}

public struct ExtractionResult: Sendable, Equatable {
    public let revealedPath: String
    public let note: String?

    public init(revealedPath: String, note: String? = nil) {
        self.revealedPath = revealedPath
        self.note = note
    }
}

public final class ExtractionService: @unchecked Sendable {
    private let pkg2zipURLProvider: @Sendable () -> URL?
    private let fileManager: FileManager

    public init(
        pkg2zipURLProvider: @escaping @Sendable () -> URL? = { ExtractionService.defaultPkg2ZipURL() },
        fileManager: FileManager = .default
    ) {
        self.pkg2zipURLProvider = pkg2zipURLProvider
        self.fileManager = fileManager
    }

    public static func defaultPkg2ZipURL() -> URL? {
        let fm = FileManager.default
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "pkg2zip", withExtension: nil),
            Bundle.main.resourceURL?.appendingPathComponent("pkg2zip"),
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/pkg2zip"),
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("pkg2zip"),
            // SwiftPM resource bundle lookup when running via `swift run`
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("NPSBrowser_NPSBrowser.bundle/Contents/Resources/pkg2zip"),
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("NPSBrowser_NPSBrowser.bundle/pkg2zip")
        ]
        for candidate in candidates {
            if let url = candidate, fm.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    public static func shouldExtract(item: DownloadTaskItem, settings: AppSettingsSnapshot) -> Bool {
        guard settings.extractAfterDownloading else { return false }
        if item.console == .ps3 || item.kind == .rap {
            return false
        }
        return true
    }

    public static func buildPkg2ZipArguments(
        pkgURL: URL,
        item: DownloadTaskItem,
        settings: AppSettingsSnapshot
    ) -> [String] {
        var args: [String] = []
        if !settings.saveAsZip {
            args.append("-x")
        }
        if item.console == .psp && item.kind == .game && settings.compressPSPISO {
            let factor = min(max(settings.pspCompressionFactor, 1), 9)
            args.append("-c\(factor)")
        }
        args.append(pkgURL.path)

        if settings.createLicense,
           let zrif = item.zrif?.trimmingCharacters(in: .whitespacesAndNewlines),
           !zrif.isEmpty,
           zrif.uppercased() != "MISSING",
           zrif.uppercased() != "NOT REQUIRED" {
            args.append(zrif)
        }
        return args
    }

    public static func expectedExtractedPath(
        for item: DownloadTaskItem,
        extractionRoot: URL,
        saveAsZip: Bool
    ) -> URL {
        let consoleDir = extractionRoot.appendingPathComponent(item.console.rawValue, isDirectory: true)
        if saveAsZip {
            return consoleDir
        }

        switch item.console {
        case .psv:
            switch item.kind {
            case .game:
                return consoleDir.appendingPathComponent("app/\(item.titleId)", isDirectory: true)
            case .dlc:
                return consoleDir.appendingPathComponent("addcont/\(item.titleId)", isDirectory: true)
            case .update:
                return consoleDir.appendingPathComponent("patch/\(item.titleId)", isDirectory: true)
            case .theme:
                return consoleDir.appendingPathComponent("bgdl/t", isDirectory: true)
            case .compatPack, .compatPatch:
                return consoleDir.appendingPathComponent("rePatch/\(item.titleId)", isDirectory: true)
            default:
                return consoleDir
            }
        case .psp:
            switch item.kind {
            case .game:
                return consoleDir.appendingPathComponent("pspemu/ISO", isDirectory: true)
            default:
                return consoleDir.appendingPathComponent("pspemu/PSP", isDirectory: true)
            }
        case .psx:
            return consoleDir.appendingPathComponent("pspemu/PSP/GAME/\(item.titleId)", isDirectory: true)
        case .psm:
            return consoleDir.appendingPathComponent("psm/\(item.titleId)", isDirectory: true)
        case .ps3:
            return consoleDir
        }
    }

    public func extractIfNeeded(
        item: DownloadTaskItem,
        downloadedFileURL: URL,
        settings: AppSettingsSnapshot
    ) async throws -> ExtractionResult {
        guard fileManager.fileExists(atPath: downloadedFileURL.path) else {
            throw ExtractionError.missingDownloadedFile(downloadedFileURL.path)
        }

        guard Self.shouldExtract(item: item, settings: settings) else {
            return ExtractionResult(revealedPath: downloadedFileURL.path, note: nil)
        }

        if item.kind == .compatPack || item.kind == .compatPatch {
            return try await extractCompatArchive(
                item: item,
                archiveURL: downloadedFileURL,
                settings: settings
            )
        }

        return try await extractWithPkg2Zip(
            item: item,
            pkgURL: downloadedFileURL,
            settings: settings
        )
    }

    private func extractCompatArchive(
        item: DownloadTaskItem,
        archiveURL: URL,
        settings: AppSettingsSnapshot
    ) async throws -> ExtractionResult {
        let targetDir = settings.extractionDirectoryURL
            .appendingPathComponent(item.console.rawValue, isDirectory: true)
            .appendingPathComponent("rePatch", isDirectory: true)
            .appendingPathComponent(item.titleId, isDirectory: true)

        do {
            try fileManager.createDirectory(at: targetDir, withIntermediateDirectories: true)
        } catch {
            throw ExtractionError.ioFailed(error.localizedDescription)
        }

        let dittoURL = URL(fileURLWithPath: "/usr/bin/ditto")
        let (code, output) = try await runProcess(
            executableURL: dittoURL,
            arguments: ["-x", "-k", archiveURL.path, targetDir.path],
            workingDirectory: targetDir
        )

        guard code == 0 else {
            throw ExtractionError.processFailed(exitCode: code, output: output)
        }

        if !settings.keepPkgAfterExtraction {
            try? fileManager.removeItem(at: archiveURL)
        }

        return ExtractionResult(revealedPath: targetDir.path, note: nil)
    }

    private func extractWithPkg2Zip(
        item: DownloadTaskItem,
        pkgURL: URL,
        settings: AppSettingsSnapshot
    ) async throws -> ExtractionResult {
        if (item.console == .psv || item.console == .psm) && item.kind != .update && item.kind != .demo {
            if item.zrif?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "MISSING" {
                return ExtractionResult(
                    revealedPath: pkgURL.path,
                    note: "Missing zRIF — package kept unextracted"
                )
            }
        }

        guard let pkg2zipURL = pkg2zipURLProvider() else {
            throw ExtractionError.pkg2zipNotFound
        }

        let workingDir = settings.extractionDirectoryURL
            .appendingPathComponent(item.console.rawValue, isDirectory: true)

        do {
            try fileManager.createDirectory(at: workingDir, withIntermediateDirectories: true)
        } catch {
            throw ExtractionError.ioFailed(error.localizedDescription)
        }

        let args = Self.buildPkg2ZipArguments(pkgURL: pkgURL, item: item, settings: settings)
        NPSLog.extraction.info("Running pkg2zip for \(item.titleId) in \(workingDir.path)")

        let (code, output) = try await runProcess(
            executableURL: pkg2zipURL,
            arguments: args,
            workingDirectory: workingDir
        )

        guard code == 0 else {
            NPSLog.extraction.error("pkg2zip failed (\(code)): \(output)")
            throw ExtractionError.processFailed(exitCode: code, output: output)
        }

        if !settings.keepPkgAfterExtraction {
            try? fileManager.removeItem(at: pkgURL)
        }

        let preferredReveal = Self.expectedExtractedPath(
            for: item,
            extractionRoot: settings.extractionDirectoryURL,
            saveAsZip: settings.saveAsZip
        )
        let finalReveal = fileManager.fileExists(atPath: preferredReveal.path)
            ? preferredReveal.path
            : workingDir.path

        return ExtractionResult(revealedPath: finalReveal, note: nil)
    }

    /// Runs an external process asynchronously off the main thread while draining stdout/stderr
    /// so pipe buffers can never fill and deadlock.
    private func runProcess(
        executableURL: URL,
        arguments: [String],
        workingDirectory: URL
    ) async throws -> (Int32, String) {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments
            process.currentDirectoryURL = workingDirectory

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            final class LockedBuffer: @unchecked Sendable {
                private let lock = NSLock()
                private var data = Data()

                func append(_ chunk: Data) {
                    guard !chunk.isEmpty else { return }
                    lock.lock()
                    data.append(chunk)
                    lock.unlock()
                }

                func snapshot() -> Data {
                    lock.lock()
                    defer { lock.unlock() }
                    return data
                }
            }

            let buffer = LockedBuffer()

            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    buffer.append(data)
                }
            }
            errPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    buffer.append(data)
                }
            }

            do {
                try process.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                throw ExtractionError.ioFailed(error.localizedDescription)
            }

            process.waitUntilExit()

            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil

            buffer.append(outPipe.fileHandleForReading.readDataToEndOfFile())
            buffer.append(errPipe.fileHandleForReading.readDataToEndOfFile())

            let outputText = String(data: buffer.snapshot(), encoding: .utf8) ?? ""
            return (process.terminationStatus, outputText)
        }.value
    }
}

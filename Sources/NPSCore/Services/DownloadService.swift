import Foundation
import AppKit
import Combine

@MainActor
public final class DownloadService: NSObject, ObservableObject {
    @Published public private(set) var items: [DownloadTaskItem] = []

    private var settings: AppSettingsSnapshot
    private let dataStore: AppDataStore
    private let extractionService: ExtractionService
    private let notificationService: NotificationService
    private let fileManager: FileManager

    private let sessionConfiguration: URLSessionConfiguration
    private lazy var session: URLSession = {
        URLSession(configuration: sessionConfiguration, delegate: self, delegateQueue: nil)
    }()

    private var activeTasks: [UUID: URLSessionDownloadTask] = [:]
    private var taskIdMap: [Int: UUID] = [:]
    private var progressTrackers: [UUID: ProgressTracker] = [:]
    private var explicitlyPausedIds = Set<UUID>()

    private struct ProgressTracker {
        var lastTimestamp: Date
        var lastBytes: Int64
        var smoothedBytesPerSecond: Double
    }

    public init(
        settings: AppSettingsSnapshot,
        dataStore: AppDataStore,
        extractionService: ExtractionService = ExtractionService(),
        notificationService: NotificationService = .shared,
        fileManager: FileManager = .default,
        sessionConfiguration: URLSessionConfiguration? = nil
    ) {
        self.settings = settings
        self.dataStore = dataStore
        self.extractionService = extractionService
        self.notificationService = notificationService
        self.fileManager = fileManager
        if let sessionConfiguration {
            self.sessionConfiguration = sessionConfiguration
        } else {
            let config = URLSessionConfiguration.default
            config.httpMaximumConnectionsPerHost = 6
            config.timeoutIntervalForRequest = 60
            config.timeoutIntervalForResource = 60 * 60 * 24
            self.sessionConfiguration = config
        }
        super.init()
    }

    public var activeCount: Int {
        items.filter { $0.state.isActive }.count
    }

    public var hasRemovableItems: Bool {
        items.contains { $0.state.isTerminalOrRemovable }
    }

    public func updateSettings(_ newSettings: AppSettingsSnapshot) {
        self.settings = newSettings
        pumpQueue()
    }

    public func loadPersistedDownloads() async {
        let hasNewFile = await dataStore.hasDownloadsFile()
        var loaded = await dataStore.loadDownloads()
        if !hasNewFile && loaded.isEmpty {
            loaded = LegacyQueueMigrator.importLegacyDownloads()
        }

        // Any item that was mid-flight when the app last closed becomes paused (resumable).
        for idx in loaded.indices {
            switch loaded[idx].state {
            case .queued, .downloading, .verifying, .extracting:
                loaded[idx].state = .paused
                loaded[idx].bytesPerSecond = 0
                loaded[idx].estimatedSecondsRemaining = nil
            case .paused, .completed, .failed:
                break
            }
        }

        self.items = loaded
        updateDockBadge()
        if !loaded.isEmpty {
            persist()
        }
    }

    @discardableResult
    public func enqueue(_ item: DownloadTaskItem) -> Bool {
        // Prevent duplicate active or queued downloads of the exact same URL + kind
        if items.contains(where: { $0.deduplicationKey == item.deduplicationKey && $0.state.isActive }) {
            NPSLog.download.info("Skipping duplicate active download: \(item.name)")
            return false
        }

        var copy = item
        copy.state = .queued
        items.insert(copy, at: 0)
        persist()
        pumpQueue()
        updateDockBadge()
        return true
    }

    public func pause(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        explicitlyPausedIds.insert(id)

        if let task = activeTasks.removeValue(forKey: id) {
            taskIdMap.removeValue(forKey: task.taskIdentifier)
            progressTrackers.removeValue(forKey: id)
            items[idx].state = .paused
            items[idx].bytesPerSecond = 0
            items[idx].estimatedSecondsRemaining = nil
            task.cancel { [weak self] resumeData in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let currentIdx = self.items.firstIndex(where: { $0.id == id }) {
                        self.items[currentIdx].resumeData = resumeData
                        self.items[currentIdx].state = .paused
                    }
                    self.persist()
                    self.pumpQueue()
                    self.updateDockBadge()
                }
            }
        } else {
            items[idx].state = .paused
            items[idx].bytesPerSecond = 0
            items[idx].estimatedSecondsRemaining = nil
            persist()
            pumpQueue()
            updateDockBadge()
        }
    }

    public func resume(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[idx].state.canResume else { return }

        explicitlyPausedIds.remove(id)
        items[idx].state = .queued
        items[idx].bytesPerSecond = 0
        items[idx].estimatedSecondsRemaining = nil
        persist()
        pumpQueue()
        updateDockBadge()
    }

    public func remove(id: UUID) {
        if activeTasks[id] != nil {
            pause(id: id)
        }
        items.removeAll { $0.id == id }
        persist()
        updateDockBadge()
    }

    public func clearCompletedAndFailed() {
        items.removeAll { item in
            switch item.state {
            case .completed, .failed:
                return true
            default:
                return false
            }
        }
        persist()
        updateDockBadge()
    }

    public func pauseAllAndPersist() async {
        let tasksSnapshot = activeTasks
        for (id, task) in tasksSnapshot {
            explicitlyPausedIds.insert(id)
            activeTasks.removeValue(forKey: id)
            taskIdMap.removeValue(forKey: task.taskIdentifier)
        }

        let results = await withTaskGroup(of: (UUID, Data?).self) { group in
            for (id, task) in tasksSnapshot {
                group.addTask {
                    let data = await self.cancelProducingResumeData(task)
                    return (id, data)
                }
            }
            var collected: [(UUID, Data?)] = []
            for await entry in group {
                collected.append(entry)
            }
            return collected
        }

        for (id, resumeData) in results {
            if let idx = items.firstIndex(where: { $0.id == id }) {
                items[idx].resumeData = resumeData
                items[idx].state = .paused
                items[idx].bytesPerSecond = 0
                items[idx].estimatedSecondsRemaining = nil
            }
        }

        for idx in items.indices where items[idx].state.isActive {
            items[idx].state = .paused
        }

        try? await dataStore.saveDownloads(items)
        updateDockBadge()
    }

    // MARK: - Queue Scheduling

    private func pumpQueue() {
        let limit = max(1, settings.maxConcurrentDownloads)
        while activeTasks.count < limit {
            // Pick oldest queued item (FIFO)
            guard let nextIdx = items.lastIndex(where: { $0.state == .queued }) else {
                break
            }
            startDownload(at: nextIdx)
        }
    }

    private func startDownload(at index: Int) {
        let item = items[index]
        explicitlyPausedIds.remove(item.id)

        let task: URLSessionDownloadTask
        if let resumeData = item.resumeData, !resumeData.isEmpty {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            task = session.downloadTask(with: item.downloadURL)
        }

        items[index].state = .downloading
        items[index].resumeData = nil
        activeTasks[item.id] = task
        taskIdMap[task.taskIdentifier] = item.id
        progressTrackers[item.id] = ProgressTracker(
            lastTimestamp: Date(),
            lastBytes: item.bytesDownloaded,
            smoothedBytesPerSecond: 0
        )

        task.resume()
        persist()
        updateDockBadge()
    }

    // MARK: - Destination Filename Logic

    nonisolated public static func sanitizedFilename(_ raw: String) -> String {
        let illegal = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let parts = raw.components(separatedBy: illegal)
        let joined = parts.joined(separator: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? "download" : joined
    }

    nonisolated public static func destinationURL(
        for item: DownloadTaskItem,
        suggestedFilename: String?,
        settings: AppSettingsSnapshot,
        fileManager: FileManager = .default
    ) throws -> URL {
        let consoleDir = settings.downloadDirectoryURL
            .appendingPathComponent(item.console.rawValue, isDirectory: true)

        let targetDir: URL
        if item.kind == .rap {
            targetDir = consoleDir.appendingPathComponent("exdata", isDirectory: true)
        } else {
            targetDir = consoleDir
        }

        try fileManager.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let baseFilename: String
        if item.kind == .rap {
            if !item.contentId.isEmpty {
                baseFilename = "\(sanitizedFilename(item.contentId)).rap"
            } else if let suggested = suggestedFilename, !suggested.isEmpty {
                baseFilename = sanitizedFilename(suggested)
            } else {
                baseFilename = "\(sanitizedFilename(item.titleId)).rap"
            }
        } else if item.console == .ps3 && settings.prettyPS3Filenames {
            let ext = URL(fileURLWithPath: suggestedFilename ?? item.downloadURL.lastPathComponent).pathExtension
            let cleanExt = ext.isEmpty ? "pkg" : ext
            let cleanName = sanitizedFilename(item.name)
            let suffix = item.titleId.isEmpty ? "" : " [\(sanitizedFilename(item.titleId))]"
            baseFilename = "\(cleanName)\(suffix).\(cleanExt)"
        } else {
            let fallback = item.downloadURL.lastPathComponent.removingPercentEncoding ?? "package.pkg"
            let chosen = (suggestedFilename?.isEmpty == false ? suggestedFilename! : fallback)
            baseFilename = sanitizedFilename(chosen)
        }

        return uniqueFileURL(in: targetDir, filename: baseFilename, fileManager: fileManager)
    }

    nonisolated public static func uniqueFileURL(
        in directory: URL,
        filename: String,
        fileManager: FileManager = .default
    ) -> URL {
        let candidate = directory.appendingPathComponent(filename)
        guard fileManager.fileExists(atPath: candidate.path) else {
            return candidate
        }
        let stem = candidate.deletingPathExtension().lastPathComponent
        let ext = candidate.pathExtension
        for counter in 2...9999 {
            let numbered = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            let url = directory.appendingPathComponent(numbered)
            if !fileManager.fileExists(atPath: url.path) {
                return url
            }
        }
        return directory.appendingPathComponent("\(UUID().uuidString)_\(filename)")
    }

    // MARK: - Post-Download Processing

    private func handleDownloadedFile(itemId: UUID, tempLocation: URL, response: URLResponse?) {
        // Move file synchronously out of URLSession's temp directory before delegate returns!
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        let item = items[idx]

        // Validate HTTP response status
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            try? fileManager.removeItem(at: tempLocation)
            markFailed(itemId: itemId, message: "Server returned HTTP \(http.statusCode)")
            return
        }

        // Guard against receiving an HTML/XML error page instead of a .pkg binary (JK3Y #76)
        if item.kind != .rap,
           let mime = response?.mimeType?.lowercased(),
           (mime.contains("text/html") || mime.contains("application/xml") || mime.contains("text/xml")) {
            try? fileManager.removeItem(at: tempLocation)
            markFailed(itemId: itemId, message: "Server returned \(mime) instead of package data")
            return
        }

        let destination: URL
        do {
            destination = try Self.destinationURL(
                for: item,
                suggestedFilename: response?.suggestedFilename,
                settings: settings,
                fileManager: fileManager
            )
            try fileManager.moveItem(at: tempLocation, to: destination)
        } catch {
            try? fileManager.removeItem(at: tempLocation)
            markFailed(itemId: itemId, message: error.localizedDescription)
            return
        }

        activeTasks.removeValue(forKey: itemId)
        progressTrackers.removeValue(forKey: itemId)

        items[idx].downloadedFilePath = destination.path
        items[idx].progress = 1.0
        items[idx].bytesPerSecond = 0
        items[idx].estimatedSecondsRemaining = nil
        persist()
        pumpQueue()

        let currentSettings = self.settings
        Task { [weak self] in
            await self?.verifyAndExtract(itemId: itemId, fileURL: destination, settings: currentSettings)
        }
    }

    private func verifyAndExtract(itemId: UUID, fileURL: URL, settings: AppSettingsSnapshot) async {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        let item = items[idx]

        // Step 1: Optional SHA-256 verification
        if settings.verifySHA256, let expected = item.expectedSHA256, expected.count == 64 {
            items[idx].state = .verifying
            do {
                let verification = try await Task.detached(priority: .utility) {
                    try SHA256Verifier.verify(fileURL: fileURL, expectedHash: expected)
                }.value

                if case .mismatch(let exp, let act) = verification {
                    NPSLog.download.error("SHA-256 mismatch for \(item.titleId): expected \(exp), got \(act)")
                    markFailed(itemId: itemId, message: "SHA-256 checksum mismatch (file may be corrupted)")
                    return
                }
            } catch {
                markFailed(itemId: itemId, message: "Checksum check failed: \(error.localizedDescription)")
                return
            }
        }

        // Step 2: Optional extraction (off main thread)
        if ExtractionService.shouldExtract(item: item, settings: settings) {
            if let currentIdx = items.firstIndex(where: { $0.id == itemId }) {
                items[currentIdx].state = .extracting
            }
            do {
                let result = try await extractionService.extractIfNeeded(
                    item: item,
                    downloadedFileURL: fileURL,
                    settings: settings
                )
                markCompleted(itemId: itemId, revealedPath: result.revealedPath, note: result.note)
            } catch {
                markFailed(itemId: itemId, message: error.localizedDescription)
                return
            }
        } else {
            markCompleted(itemId: itemId, revealedPath: fileURL.path, note: nil)
        }

        // Step 3: If this was a CompatPack with a chained CompatPatch, enqueue the patch next
        if let patchURL = item.chainedPatchURL {
            let patchItem = DownloadTaskItem(
                titleId: item.titleId,
                contentId: item.contentId,
                name: "CPatch - \(item.name.replacingOccurrences(of: "CPack - ", with: ""))",
                console: item.console,
                kind: .compatPatch,
                downloadURL: patchURL
            )
            enqueue(patchItem)
        }
    }

    private func markCompleted(itemId: UUID, revealedPath: String, note: String?) {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        var finished = items.remove(at: idx)
        finished.state = .completed(note: note)
        finished.progress = 1.0
        finished.bytesPerSecond = 0
        finished.estimatedSecondsRemaining = nil
        finished.revealedPath = revealedPath
        finished.completedAt = Date()
        finished.resumeData = nil
        items.append(finished)

        persist()
        updateDockBadge()
        notificationService.post(
            title: finished.name,
            subtitle: note ?? "Completed"
        )
    }

    private func markFailed(itemId: UUID, message: String) {
        activeTasks.removeValue(forKey: itemId)
        progressTrackers.removeValue(forKey: itemId)

        if let idx = items.firstIndex(where: { $0.id == itemId }) {
            items[idx].state = .failed(message: message)
            items[idx].bytesPerSecond = 0
            items[idx].estimatedSecondsRemaining = nil
            notificationService.post(
                title: items[idx].name,
                subtitle: message
            )
        }
        persist()
        pumpQueue()
        updateDockBadge()
    }

    private func persist() {
        let snapshot = items
        let store = dataStore
        Task.detached(priority: .utility) {
            try? await store.saveDownloads(snapshot)
        }
    }

    private func updateDockBadge() {
        let count = activeCount
        NSApp?.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
    }

    private func cancelProducingResumeData(_ task: URLSessionDownloadTask) async -> Data? {
        await withCheckedContinuation { continuation in
            task.cancel { data in
                continuation.resume(returning: data)
            }
        }
    }
}

// MARK: - URLSessionDownloadDelegate

extension DownloadService: URLSessionDownloadDelegate {
    nonisolated public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let taskId = downloadTask.taskIdentifier
        Task { @MainActor [weak self] in
            guard let self,
                  let itemId = self.taskIdMap[taskId],
                  let idx = self.items.firstIndex(where: { $0.id == itemId })
            else { return }

            let now = Date()
            if var tracker = self.progressTrackers[itemId] {
                let elapsed = now.timeIntervalSince(tracker.lastTimestamp)
                // Throttle UI updates to ~5 Hz for smooth rendering
                guard elapsed >= 0.2 || totalBytesWritten == totalBytesExpectedToWrite else { return }

                let deltaBytes = max(0, totalBytesWritten - tracker.lastBytes)
                let instantRate = elapsed > 0 ? Double(deltaBytes) / elapsed : 0
                let smoothed = tracker.smoothedBytesPerSecond == 0
                    ? instantRate
                    : (tracker.smoothedBytesPerSecond * 0.7 + instantRate * 0.3)

                tracker.lastTimestamp = now
                tracker.lastBytes = totalBytesWritten
                tracker.smoothedBytesPerSecond = smoothed
                self.progressTrackers[itemId] = tracker

                self.items[idx].bytesDownloaded = totalBytesWritten
                self.items[idx].totalBytes = max(totalBytesExpectedToWrite, 0)
                if totalBytesExpectedToWrite > 0 {
                    self.items[idx].progress = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
                    if smoothed > 0 {
                        let remaining = max(0, totalBytesExpectedToWrite - totalBytesWritten)
                        self.items[idx].estimatedSecondsRemaining = Double(remaining) / smoothed
                    }
                }
                self.items[idx].bytesPerSecond = smoothed
            }
        }
    }

    nonisolated public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Copy/move out of URLSession's ephemeral temp location BEFORE returning from this delegate method!
        let stagedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nps_dl_\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: stagedURL)
        } catch {
            let taskId = downloadTask.taskIdentifier
            let errMsg = error.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, let itemId = self.taskIdMap.removeValue(forKey: taskId) else { return }
                self.markFailed(itemId: itemId, message: errMsg)
            }
            return
        }

        let taskId = downloadTask.taskIdentifier
        let response = downloadTask.response
        Task { @MainActor [weak self] in
            guard let self, let itemId = self.taskIdMap.removeValue(forKey: taskId) else {
                try? FileManager.default.removeItem(at: stagedURL)
                return
            }
            self.handleDownloadedFile(itemId: itemId, tempLocation: stagedURL, response: response)
        }
    }

    nonisolated public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        let taskId = task.taskIdentifier
        let nsError = error as NSError
        let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let isCancelled = nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
        let message = error.localizedDescription

        Task { @MainActor [weak self] in
            guard let self, let itemId = self.taskIdMap.removeValue(forKey: taskId) else { return }
            self.activeTasks.removeValue(forKey: itemId)
            self.progressTrackers.removeValue(forKey: itemId)

            if self.explicitlyPausedIds.remove(itemId) != nil || isCancelled {
                if let idx = self.items.firstIndex(where: { $0.id == itemId }) {
                    if let resumeData { self.items[idx].resumeData = resumeData }
                    self.items[idx].state = .paused
                    self.items[idx].bytesPerSecond = 0
                    self.items[idx].estimatedSecondsRemaining = nil
                }
                self.persist()
                self.pumpQueue()
                self.updateDockBadge()
                return
            }

            if let idx = self.items.firstIndex(where: { $0.id == itemId }) {
                self.items[idx].resumeData = resumeData
            }
            self.markFailed(itemId: itemId, message: message)
        }
    }
}

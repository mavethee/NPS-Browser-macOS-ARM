import Foundation
import Testing
@testable import NPSCore

private final class MockDownloadURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub: Sendable {
        let statusCode: Int
        let mimeType: String
        let body: Data
        let delayNanoseconds: UInt64
    }

    private static let lock = NSLock()
    private static var stubs: [URL: Stub] = [:]

    static func setStub(_ stub: Stub, for url: URL) {
        lock.lock()
        stubs[url] = stub
        lock.unlock()
    }

    static func clearStubs() {
        lock.lock()
        stubs.removeAll()
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        let stub = Self.stubs[url]
        Self.lock.unlock()

        guard let stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
            return
        }

        let deliver = { [weak self] in
            guard let self else { return }
            let headers = [
                "Content-Type": stub.mimeType,
                "Content-Length": "\(stub.body.count)"
            ]
            let response = HTTPURLResponse(
                url: url,
                statusCode: stub.statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: stub.body)
            self.client?.urlProtocolDidFinishLoading(self)
        }

        if stub.delayNanoseconds > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + .nanoseconds(Int(stub.delayNanoseconds)), execute: deliver)
        } else {
            deliver()
        }
    }

    override func stopLoading() {}
}

@Suite("DownloadService & Backup Tests", .serialized)
struct DownloadServiceTests {
    @Test("Parses multiple sequential PS3 update packages in order")
    func parseSequentialPS3Updates() {
        let xml = """
        <?xml version='1.0' encoding='UTF-8'?>
        <titlepatch status="alive" titleid="BCUS98174">
          <tag name="BCUS98174_T11">
            <package version="01.01" size="10000" url="http://b0.ww.np.dl.playstation.net/p101.pkg"/>
            <package version="01.05" size="25000" url="http://b0.ww.np.dl.playstation.net/p105.pkg"/>
            <package version="01.11" size="284414928" url="http://b0.ww.np.dl.playstation.net/p111.pkg"/>
          </tag>
        </titlepatch>
        """
        let packages = TitleUpdateParser.parseAllPackages(xmlString: xml)
        #expect(packages.count == 3)
        #expect(packages.map(\.version) == ["01.01", "01.05", "01.11"])
        #expect(packages.last?.url.lastPathComponent == "p111.pkg")
    }

    @Test("Exports and imports bookmarks JSON accurately")
    func bookmarkJSONBackupRoundTrip() throws {
        let item = CatalogItem(
            console: .ps3,
            category: .games,
            titleId: "BCUS98174",
            region: "US",
            name: "The Last of Us",
            pkgDirectLink: "http://example.com/tlou.pkg",
            contentId: "UP9000-BCUS98174_00-TLOU"
        )
        let bookmark = BookmarkItem(from: item, dateAdded: Date(timeIntervalSince1970: 1_700_000_000))
        let json = try AppDataStore.exportBookmarksJSON([bookmark])
        let decoded = try AppDataStore.importBookmarksJSON(json)
        #expect(decoded == [bookmark])
    }

    @Test("FileSystemHelper reports positive free bytes for temporary directory")
    func diskSpaceReturnsPositiveCapacity() {
        let free = FileSystemHelper.availableDiskBytes(for: FileManager.default.temporaryDirectory)
        #expect((free ?? 0) > 0)
    }

    @Test("DownloadService enforces concurrency limit, blocks duplicates, and rejects HTML error pages")
    @MainActor
    func downloadServiceQueueBehavior() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("nps_dlsvc_\(UUID().uuidString)")
        defer {
            MockDownloadURLProtocol.clearStubs()
            try? FileManager.default.removeItem(at: tmpDir)
        }

        var settings = AppSettingsSnapshot.makeDefault()
        settings.downloadDirectoryPath = tmpDir.appendingPathComponent("dl").path
        settings.extractionDirectoryPath = tmpDir.appendingPathComponent("xt").path
        settings.extractAfterDownloading = false
        settings.verifySHA256 = false
        settings.maxConcurrentDownloads = 1

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockDownloadURLProtocol.self]

        let url1 = URL(string: "https://mock.local/game1.pkg")!
        let url2 = URL(string: "https://mock.local/game2.pkg")!
        let htmlURL = URL(string: "https://mock.local/broken.pkg")!

        MockDownloadURLProtocol.setStub(
            .init(statusCode: 200, mimeType: "application/octet-stream", body: Data("PKGDATA1".utf8), delayNanoseconds: 250_000_000),
            for: url1
        )
        MockDownloadURLProtocol.setStub(
            .init(statusCode: 200, mimeType: "application/octet-stream", body: Data("PKGDATA2".utf8), delayNanoseconds: 100_000_000),
            for: url2
        )
        MockDownloadURLProtocol.setStub(
            .init(statusCode: 200, mimeType: "text/html", body: Data("<html>Not a pkg</html>".utf8), delayNanoseconds: 20_000_000),
            for: htmlURL
        )

        let store = AppDataStore(baseDirectory: tmpDir.appendingPathComponent("store"))
        let service = DownloadService(
            settings: settings,
            dataStore: store,
            sessionConfiguration: config
        )

        let task1 = DownloadTaskItem(titleId: "NPUB00001", name: "Game 1", console: .ps3, kind: .game, downloadURL: url1)
        let task1Dup = DownloadTaskItem(titleId: "NPUB00001", name: "Game 1", console: .ps3, kind: .game, downloadURL: url1)
        let task2 = DownloadTaskItem(titleId: "NPUB00002", name: "Game 2", console: .ps3, kind: .game, downloadURL: url2)

        #expect(service.enqueue(task1) == true)
        #expect(service.enqueue(task1Dup) == false) // duplicate active download blocked
        #expect(service.enqueue(task2) == true)

        // With maxConcurrentDownloads == 1, task1 is downloading while task2 remains queued
        #expect(service.items.first(where: { $0.id == task1.id })?.state == .downloading)
        #expect(service.items.first(where: { $0.id == task2.id })?.state == .queued)

        // Wait for both to finish
        for _ in 0..<40 {
            if service.activeCount == 0 { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        #expect(service.activeCount == 0)
        if case .completed = service.items.first(where: { $0.id == task1.id })?.state {} else {
            Issue.record("Expected task1 to complete")
        }
        if case .completed = service.items.first(where: { $0.id == task2.id })?.state {} else {
            Issue.record("Expected task2 to complete")
        }

        // Verify HTML response is rejected instead of saved as a valid .pkg
        let badTask = DownloadTaskItem(titleId: "NPUB00003", name: "Bad HTML", console: .ps3, kind: .game, downloadURL: htmlURL)
        #expect(service.enqueue(badTask) == true)
        for _ in 0..<40 {
            if service.activeCount == 0 { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        if case .failed(let msg) = service.items.first(where: { $0.id == badTask.id })?.state {
            #expect(msg.contains("text/html"))
        } else {
            Issue.record("Expected HTML payload to fail download")
        }
    }
}

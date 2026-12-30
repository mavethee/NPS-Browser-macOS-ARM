import Foundation
import Testing
@testable import NPSCore

@Suite("Download, Extraction, Checksum & Storage Tests")
struct DownloadExtractionAndStorageTests {
    @Test("Builds pkg2zip arguments accurately for PSV, PSP CSO, and ZIP modes")
    func pkg2zipArguments() {
        var settings = AppSettingsSnapshot.makeDefault()
        settings.saveAsZip = false
        settings.createLicense = true
        settings.compressPSPISO = true
        settings.pspCompressionFactor = 5

        let psvItem = DownloadTaskItem(
            titleId: "PCSA00001",
            name: "Game - ModNation",
            console: .psv,
            kind: .game,
            downloadURL: URL(string: "http://example.com/a.pkg")!,
            zrif: "KO5ifTESTZRIF"
        )
        let pkgURL = URL(fileURLWithPath: "/tmp/test.pkg")
        let psvArgs = ExtractionService.buildPkg2ZipArguments(pkgURL: pkgURL, item: psvItem, settings: settings)
        #expect(psvArgs == ["-x", "/tmp/test.pkg", "KO5ifTESTZRIF"])

        let pspItem = DownloadTaskItem(
            titleId: "NPUF30007",
            name: "Game - Bomberman",
            console: .psp,
            kind: .game,
            downloadURL: URL(string: "http://example.com/b.pkg")!
        )
        let pspArgs = ExtractionService.buildPkg2ZipArguments(pkgURL: pkgURL, item: pspItem, settings: settings)
        #expect(pspArgs == ["-x", "-c5", "/tmp/test.pkg"])

        settings.saveAsZip = true
        let zipArgs = ExtractionService.buildPkg2ZipArguments(pkgURL: pkgURL, item: psvItem, settings: settings)
        #expect(zipArgs == ["/tmp/test.pkg", "KO5ifTESTZRIF"])
    }

    @Test("Generates pretty PS3 filenames, collision suffixes, and exdata RAP paths")
    func ps3FilenamesAndExdataRAP() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("nps_test_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        var settings = AppSettingsSnapshot.makeDefault()
        settings.downloadDirectoryPath = tmpDir.path
        settings.prettyPS3Filenames = true

        let ps3Game = DownloadTaskItem(
            titleId: "NPUB31552",
            contentId: "UP0102-NPUB31552_00-REHD",
            name: "Game - Resident Evil: HD/Remaster",
            console: .ps3,
            kind: .game,
            downloadURL: URL(string: "http://example.com/o1cDhCVlKc.pkg")!
        )
        let gameDest = try DownloadService.destinationURL(
            for: ps3Game,
            suggestedFilename: "o1cDhCVlKc.pkg",
            settings: settings
        )
        #expect(gameDest.deletingLastPathComponent().lastPathComponent == "PS3")
        #expect(gameDest.lastPathComponent == "Game - Resident Evil HD Remaster [NPUB31552].pkg")

        try Data("test".utf8).write(to: gameDest)
        let secondDest = try DownloadService.destinationURL(
            for: ps3Game,
            suggestedFilename: "o1cDhCVlKc.pkg",
            settings: settings
        )
        #expect(secondDest.lastPathComponent == "Game - Resident Evil HD Remaster [NPUB31552] (2).pkg")

        let ps3RAP = DownloadTaskItem(
            titleId: "NPUB31552",
            contentId: "UP0102-NPUB31552_00-REHD",
            name: "RAP - Resident Evil",
            console: .ps3,
            kind: .rap,
            downloadURL: URL(string: "https://nopaystation.com/tools/rap2file/UP0102-NPUB31552_00-REHD/0011")!
        )
        let rapDest = try DownloadService.destinationURL(
            for: ps3RAP,
            suggestedFilename: "something.rap",
            settings: settings
        )
        #expect(rapDest.deletingLastPathComponent().lastPathComponent == "exdata")
        #expect(rapDest.lastPathComponent == "UP0102-NPUB31552_00-REHD.rap")
    }

    @Test("Verifies SHA-256 checksums accurately")
    func sha256Verification() throws {
        let tmpFile = FileManager.default.temporaryDirectory.appendingPathComponent("nps_sha_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpFile) }
        try Data("hello world".utf8).write(to: tmpFile)

        let expected = "b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9"
        #expect(try SHA256Verifier.verify(fileURL: tmpFile, expectedHash: expected) == .matched)
        #expect(try SHA256Verifier.verify(fileURL: tmpFile, expectedHash: nil) == .skipped)
        let mismatch = try SHA256Verifier.verify(fileURL: tmpFile, expectedHash: String(repeating: "0", count: 64))
        if case .mismatch = mismatch {
            // expected
        } else {
            Issue.record("Expected checksum mismatch, got \(mismatch)")
        }
    }

    @Test("AppDataStore persists catalogs and bookmarks atomically")
    func appDataStoreRoundTrip() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("nps_store_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = AppDataStore(baseDirectory: tmpDir)
        let key = CatalogKey(console: .psv, category: .games)
        let item = CatalogItem(
            console: .psv,
            category: .games,
            titleId: "PCSA00001",
            region: "US",
            name: "Test Game",
            pkgDirectLink: "http://example.com/a.pkg",
            contentId: "UP9000-PCSA00001_00-TEST"
        )

        try await store.saveCatalog([item], for: key)
        let loadedCatalog = await store.loadCatalog(for: key)
        #expect(loadedCatalog == [item])

        let bookmark = BookmarkItem(from: item, dateAdded: Date(timeIntervalSince1970: 1_700_000_000))
        try await store.saveBookmarks([bookmark])
        let loadedBookmarks = await store.loadBookmarks()
        #expect(loadedBookmarks == [bookmark])
    }

    @Test("ArtworkService builds valid URLs per region and safely returns nil on empty Content ID")
    func artworkURLGeneration() {
        let jpItem = CatalogItem(
            console: .psv,
            category: .games,
            titleId: "PCSG00001",
            region: "JP",
            name: "Test",
            pkgDirectLink: "http://example.com/a.pkg",
            contentId: "JP0001-PCSG00001_00-TEST"
        )
        #expect(
            ArtworkService.artworkURL(for: jpItem)?.absoluteString ==
            "https://store.playstation.com/store/api/chihiro/00_09_000/container/JP/ja/999/JP0001-PCSG00001_00-TEST/image?w=248&h=248"
        )

        let emptyContentId = CatalogItem(
            console: .psx,
            category: .games,
            titleId: "SLUS00001",
            region: "US",
            name: "Test",
            pkgDirectLink: "http://example.com/a.pkg",
            contentId: ""
        )
        #expect(ArtworkService.artworkURL(for: emptyContentId) == nil)
    }
}

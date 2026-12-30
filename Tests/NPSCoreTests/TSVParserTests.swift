import Foundation
import Testing
@testable import NPSCore

@Suite("TSV Parser Tests")
struct TSVParserTests {
    @Test("Parses PSV Games with both CRLF and LF line endings")
    func parsePSVGamesCRLFAndLF() {
        let header = "Title ID\tRegion\tName\tPKG direct link\tzRIF\tContent ID\tLast Modification Date\tOriginal Name\tFile Size\tSHA256\tRequired FW\tApp Version"
        let row1 = "PCSA00001\tUS\tModNation Racers\thttp://zeus.dl.playstation.net/pkg1.pkg\tKO5ifR1dQ+test\tUP9000-PCSA00001_00-MNRV000000000000\t2021-05-01 12:30:00\tModNation Original\t1536000000\taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\t1.50\t1.00"
        let row2 = "PCSG00002\tINT\tMissing Link Game\tMISSING\tMISSING\tJP0000-PCSG00002_00-TEST\t2020-01-02 00:00:00\t\t0\t\t3.60\t1.00"

        for separator in ["\r\n", "\n"] {
            let tsv = [header, row1, row2].joined(separator: separator)
            let items = TSVParser.parse(data: tsv, key: CatalogKey(console: .psv, category: .games))
            #expect(items.count == 2)

            let first = items[0]
            #expect(first.titleId == "PCSA00001")
            #expect(first.region == "US")
            #expect(first.name == "ModNation Racers")
            #expect(first.originalName == "ModNation Original")
            #expect(first.fileSize == 1_536_000_000)
            #expect(first.requiredFw == "1.50")
            #expect(first.appVersion == "1.00")
            #expect(first.lastModificationDate != nil)
            #expect(!first.isHiddenWhenFilteringInvalid)

            let second = items[1]
            #expect(second.region == "INT")
            #expect(RegionFilter.int.matches(second.region))
            #expect(RegionFilter.all.matches(second.region))
            #expect(second.directDownloadURL == nil)
            #expect(second.isHiddenWhenFilteringInvalid)
        }
    }

    @Test("Parses PSP subtype and generates PS3 RAP download URL fallback")
    func parsePSPSubTypeAndPS3RAP() {
        let pspTSV = """
        Title ID\tRegion\tType\tName\tPKG direct link\tContent ID\tLast Modification Date\tRAP\tDownload .RAP file\tFile Size\tSHA256
        NPUF30007\tUS\tPC Engine\tBomberman '94\thttp://zeus.dl.playstation.net/b.pkg\tUP0555-NPUF30007_00-B94\t2019-01-01 00:00:00\tNOT REQUIRED\t\t5242880\t
        """
        let pspItems = TSVParser.parse(data: pspTSV, key: CatalogKey(console: .psp, category: .games))
        #expect(pspItems.count == 1)
        #expect(pspItems[0].subType == "PC Engine")
        #expect(pspItems[0].name == "Bomberman '94")
        #expect(pspItems[0].validRAPURL == nil)

        let ps3TSV = """
        Title ID\tRegion\tName\tPKG direct link\tRAP\tContent ID\tLast Modification Date\tDownload .RAP file\tFile Size\tSHA256
        NPUB31552\tUS\tResident Evil HD\thttp://zeus.dl.playstation.net/re.pkg\t00112233445566778899AABBCCDDEEFF\tUP0102-NPUB31552_00-REHD\t2020-02-02 01:02:03\t\t4096\t
        """
        let ps3Items = TSVParser.parse(data: ps3TSV, key: CatalogKey(console: .ps3, category: .games))
        #expect(ps3Items.count == 1)
        #expect(
            ps3Items[0].validRAPURL?.absoluteString ==
            "https://nopaystation.com/tools/rap2file/UP0102-NPUB31552_00-REHD/00112233445566778899AABBCCDDEEFF"
        )
    }

    @Test("Parses PSV Updates and PSM Games")
    func parsePSVUpdatesAndPSM() {
        let updatesTSV = """
        Title ID\tRegion\tName\tUpdate Version\tRequired FW VERSION\tPKG direct link\tLast Modification Date\tFile Size\tSHA256
        PCSA00007\tUS\tHustle Kings\t1.01\t1.66\thttp://gs.ww.np.dl.playstation.net/hk.pkg\t\t13977360\t52fb068dc2e36ce726264d58aa9da43d195492afa6e52d63848c98056377927f
        """
        let updates = TSVParser.parse(data: updatesTSV, key: CatalogKey(console: .psv, category: .updates))
        #expect(updates.count == 1)
        #expect(updates[0].appVersion == "1.01")
        #expect(updates[0].requiredFw == "1.66")
        #expect(!updates[0].isHiddenWhenFilteringInvalid)

        let psmTSV = """
        Title ID\tRegion\tName\tPKG direct link\tzRIF\tContent ID\tLast Modification Date\tFile Size\tSHA256
        NPNA00001\tUS\tLoot The Land\thttp://zeus.dl.playstation.net/psm.pkg\tVALIDZRIF\tNPNA00001_00\t\t1000\t
        """
        let psm = TSVParser.parse(data: psmTSV, key: CatalogKey(console: .psm, category: .games))
        #expect(psm.count == 1)
        #expect(psm[0].console == .psm)
        #expect(!psm[0].isHiddenWhenFilteringInvalid)

        let psvDemoTSV = """
        Title ID\tRegion\tName\tPKG direct link\tzRIF\tContent ID\tLast Modification Date\tOriginal Name\tFile Size\tSHA256\tRequired FW\tApp Version
        NPUH90066\tUS\tMetal Gear Solid Peace Walker Demo\thttp://zeus.dl.playstation.net/demo.pkg\t\tUP0101-NPUH90066_00-DEMO\t2025-06-12 20:34:34\t\t108003376\t\t6.1\t0
        """
        let demos = TSVParser.parse(data: psvDemoTSV, key: CatalogKey(console: .psv, category: .demos))
        #expect(demos.count == 1)
        #expect(!demos[0].isHiddenWhenFilteringInvalid)
        #expect(CatalogKey.allSupported.count == 17)
    }

    @Test("Handles empty and malformed TSV safely without crashing")
    func parseEmptyAndMalformedTSV() {
        #expect(TSVParser.parse(data: "", key: CatalogKey(console: .psv, category: .games)).isEmpty)
        #expect(TSVParser.parse(data: "HeaderOnly\n", key: CatalogKey(console: .psv, category: .games)).isEmpty)
        #expect(TSVParser.parse(data: "A\tB\nshort\trow", key: CatalogKey(console: .psv, category: .games)).isEmpty)
    }

    @Test("Search supports || OR operator, Title ID, Content ID, and original name")
    func searchQueryMatching() {
        let item = CatalogItem(
            console: .psv,
            category: .games,
            titleId: "PCSE00640",
            region: "US",
            name: "Shovel Knight",
            originalName: "ショベルナイト",
            pkgDirectLink: "http://example.com/sk.pkg",
            contentId: "UP2200-PCSE00640_00-SHOVELKNIGHT0000"
        )
        #expect(item.matchesSearchQuery("shovel"))
        #expect(item.matchesSearchQuery("PCSE00640"))
        #expect(item.matchesSearchQuery("minecraft || shovel"))
        #expect(item.matchesSearchQuery("ショベル"))
        #expect(!item.matchesSearchQuery("persona || gravity"))
    }
}

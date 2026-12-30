import Foundation
import Testing
@testable import NPSCore

@Suite("Update & CompatPack Parser Tests")
struct UpdateParserTests {
    @Test("HMAC URL matches reference vector for PCSA00007")
    func vitaUpdateHMACVector() {
        let url = VitaUpdateURLGenerator.updateURL(for: "PCSA00007")
        #expect(
            url?.absoluteString ==
            "http://gs-sec.ww.np.dl.playstation.net/pl/np/PCSA00007/86d7c3b64d554b9639c5ad69aac20e16ea34c2f513d412f38329257f4ad15782/PCSA00007-ver.xml"
        )
        #expect(VitaUpdateURLGenerator.updateURL(for: "   ") == nil)
    }

    @Test("Update XML prefers hybrid_package when present")
    func updateXMLPrefersHybrid() {
        let xml = """
        <?xml version='1.0' encoding='UTF-8'?>
        <titlepatch status="alive" titleid="PCSE00640">
          <tag name="PCSE00640_T0">
            <package version="01.01" size="1000" url="http://example.com/v101.pkg"/>
            <package version="01.05" size="5000" url="http://example.com/v105-delta.pkg">
              <hybrid_package version="01.05" size="9000" url="http://example.com/v105-hybrid.pkg"/>
            </package>
          </tag>
        </titlepatch>
        """
        let info = TitleUpdateParser.parseLatestPackage(xmlString: xml)
        #expect(info?.url.absoluteString == "http://example.com/v105-hybrid.pkg")
        #expect(info?.version == "01.05")
        #expect(info?.size == 9000)
    }

    @Test("Update XML falls back to standard package URL")
    func updateXMLStandardPackage() {
        let xml = """
        <titlepatch status="alive" titleid="PCSA00007">
          <tag name="PCSA00007_T0">
            <package version="01.01" size="13977360" url="http://example.com/p1.pkg"/>
          </tag>
        </titlepatch>
        """
        let info = TitleUpdateParser.parseLatestPackage(xmlString: xml)
        #expect(info?.url.absoluteString == "http://example.com/p1.pkg")
        #expect(info?.version == "01.01")
    }

    @Test("CompatPack parser handles packs, patches, and skips malformed lines")
    func compatPackParsing() {
        let packText = """
        PCSE00640/01.00-01.00.ppk=deadbeef

        """
        let packs = CompatPackParser.parse(data: packText, isPatch: false)
        #expect(packs.count == 1)
        #expect(packs[0].titleId == "PCSE00640")
        #expect(!packs[0].isPatch)
        #expect(packs[0].downloadURL.absoluteString.hasSuffix("PCSE00640/01.00-01.00.ppk"))

        let patchText = """
        patch/PCSE00640/01.00-01.05.ppk=cafebabe
        onlyonecomponent
        """
        let patches = CompatPackParser.parse(data: patchText, isPatch: true)
        #expect(patches.count == 1)
        #expect(patches[0].titleId == "PCSE00640")
        #expect(patches[0].isPatch)
    }
}

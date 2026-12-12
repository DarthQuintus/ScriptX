import XCTest
@testable import ScriptXKit

/// Update-Prüfung ohne Netz: nur Lesen der GitHub-Antwort und Vergleich der Versionen.
final class UpdateCheckerTests: XCTestCase {
    func testVersionCompare() {
        XCTAssertTrue(UpdateChecker.isNewer("0.8.0", than: "0.7.0"))
        XCTAssertTrue(UpdateChecker.isNewer("1.10", than: "1.9.3"))
        XCTAssertTrue(UpdateChecker.isNewer("1.0.1", than: "1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.0", than: "1.0.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.7.0", than: "0.7.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.6.9", than: "0.7.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.7.0-beta", than: "0.7.0"))
    }

    func testParseReleaseWithZip() throws {
        let json = """
        {"tag_name":"v0.8.0","html_url":"https://github.com/DarthQuintus/ScriptX/releases/tag/v0.8.0",
         "assets":[{"name":"notes.txt","browser_download_url":"https://example.com/notes.txt"},
                   {"name":"ScriptX-0.8.0.zip","browser_download_url":"https://example.com/ScriptX-0.8.0.zip"}]}
        """
        let r = try XCTUnwrap(UpdateChecker.parse(Data(json.utf8)))
        XCTAssertEqual(r.version, "0.8.0")
        XCTAssertEqual(r.download.absoluteString, "https://example.com/ScriptX-0.8.0.zip")
        XCTAssertEqual(r.page.absoluteString, "https://github.com/DarthQuintus/ScriptX/releases/tag/v0.8.0")
    }

    func testParseWithoutZipFallsBackToPage() throws {
        let json = #"{"tag_name":"0.9","html_url":"https://github.com/x/y/releases/tag/0.9","assets":[]}"#
        let r = try XCTUnwrap(UpdateChecker.parse(Data(json.utf8)))
        XCTAssertEqual(r.version, "0.9")
        XCTAssertEqual(r.download, r.page)
        XCTAssertNil(UpdateChecker.parse(Data(#"{"message":"Not Found"}"#.utf8)))
    }
}

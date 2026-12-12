import XCTest
@testable import ScriptXKit

/// Abrundung 8: Scripts teilen und importieren.
final class ScriptPackageTests: XCTestCase {
    let header = "// Variables used by Scriptable.\n// These must be at the very top of the file. Do not edit.\n// icon-color: blue; icon-glyph: magic;\n"
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])

    func testExportPutsExtrasAfterHeaderAndImportRestoresThem() throws {
        let source = header + "console.log('hi')\n"
        let shared = ScriptPackage.export(source: source, tileColor: "#F03A3A", symbolPNG: png)
        let lines = shared.components(separatedBy: "\n")
        XCTAssertTrue(lines[2].contains("icon-color: blue"), "Scriptable-Kopf bleibt oben")
        XCTAssertTrue(lines[3].hasPrefix(ScriptPackage.marker))
        // Noch einmal geteilt: nur eine Zusatzzeile
        let again = ScriptPackage.export(source: shared, tileColor: "#F03A3A", symbolPNG: png)
        XCTAssertEqual(again.components(separatedBy: ScriptPackage.marker).count, 2)

        let imported = try ScriptPackage.read(Data(shared.utf8), fileName: "Hallo Welt.js")
        XCTAssertEqual(imported, ScriptPackage.Imported(name: "Hallo Welt", source: source, tileColor: "#F03A3A", symbolPNG: png))
        // Ohne Extras bleibt der Text unverändert
        XCTAssertEqual(ScriptPackage.export(source: source, tileColor: nil, symbolPNG: nil), source)
        // Ohne Scriptable-Kopf steht die Zusatzzeile ganz oben
        XCTAssertTrue(ScriptPackage.export(source: "let a = 1", tileColor: "#000000", symbolPNG: nil).hasPrefix(ScriptPackage.marker))
    }

    func testImportRejectsBadExtrasAndReadsJSON() throws {
        let bad = ScriptPackage.marker + #"{"v":1,"tileColor":"red; x","symbol":"AAAA"}"# + "\nlet a = 1"
        let i = try ScriptPackage.read(Data(bad.utf8), fileName: "../.Böse:Name.js")
        XCTAssertNil(i.tileColor)
        XCTAssertNil(i.symbolPNG, "nur PNG-Daten")
        XCTAssertEqual(i.source, "let a = 1")
        XCTAssertEqual(i.name, "Böse-Name")

        let json = #"{"always_run_in_app":false,"icon":{"color":"deep-green","glyph":"leaf"},"name":"Garten/Plan","script":"log(1)","share_sheet_inputs":[]}"#
        let j = try ScriptPackage.read(Data(json.utf8), fileName: "egal.scriptable")
        XCTAssertEqual(j.name, "Garten-Plan")
        XCTAssertTrue(j.source.contains("// icon-color: deep-green; icon-glyph: leaf;"))
        XCTAssertTrue(j.source.hasSuffix("log(1)"))
        XCTAssertThrowsError(try ScriptPackage.read(Data([0xff, 0xfe, 0xfd]), fileName: "x.js"))
    }

    func testFreeName() throws {
        let dir = NSTemporaryDirectory() + "scriptx-pkg-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        XCTAssertEqual(ScriptPackage.freeName("A", in: dir), "A")
        try "".write(toFile: dir + "/A.js", atomically: true, encoding: .utf8)
        try "".write(toFile: dir + "/A 2.js", atomically: true, encoding: .utf8)
        XCTAssertEqual(ScriptPackage.freeName("A", in: dir), "A 3")
    }
}

import XCTest
@testable import ScriptXKit

/// Phase 6: Editor – Dokumente und Neuladen bei Dateiänderung.
final class Phase6Tests: XCTestCase {
    var dir: String!
    var path: String { dir + "/A.js" }

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-p6-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try put("eins\n")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(atPath: dir) }

    private func put(_ s: String) throws { try Data(s.utf8).write(to: URL(fileURLWithPath: path)) }
    private func get() throws -> String { String(decoding: try Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self) }
    private func open() throws -> ScriptDocument { try ScriptDocument(path: path, data: ScriptDocument.read(path)) }

    func testEditAndSave() throws {
        var d = try open()
        XCTAssertFalse(d.isDirty)
        d.edit("zwei – äöü\n")
        XCTAssertTrue(d.isDirty)
        try d.save()
        XCTAssertFalse(d.isDirty)
        XCTAssertEqual(try get(), "zwei – äöü\n")
    }

    func testReloadWhenClean() throws {
        var d = try open()
        try put("neu\n")
        XCTAssertEqual(try d.diskChanged(to: ScriptDocument.readIfExists(path)), .reloaded)
        XCTAssertEqual(d.text, "neu\n")
        XCTAssertFalse(d.isDirty)
    }

    func testConflictNeverOverwrites() throws {
        var d = try open()
        d.edit("meins\n")
        try put("fremd\n")
        XCTAssertThrowsError(try d.save())
        XCTAssertEqual(d.conflict, .changed)
        XCTAssertEqual(try get(), "fremd\n")
        XCTAssertThrowsError(try d.save())
        var other = d
        try other.useDisk()
        XCTAssertEqual(other.text, "fremd\n")
        XCTAssertFalse(other.isDirty)
        d.keepMine()
        try d.save()
        XCTAssertEqual(try get(), "meins\n")
    }

    func testConflictDisappearsWhenFileReverts() throws {
        var d = try open()
        d.edit("meins\n")
        XCTAssertEqual(try d.diskChanged(to: Data("x".utf8)), .conflict(.changed))
        XCTAssertEqual(try d.diskChanged(to: Data("eins\n".utf8)), .none)
        XCTAssertNil(d.conflict)
        XCTAssertTrue(d.isDirty)
    }

    func testDeleted() throws {
        var d = try open()
        d.edit("meins\n")
        try FileManager.default.removeItem(atPath: path)
        XCTAssertThrowsError(try d.save())
        XCTAssertEqual(d.conflict, .deleted)
        d.keepMine()
        XCTAssertTrue(d.isDirty)
        try d.save()
        XCTAssertEqual(try get(), "meins\n")
    }

    func testLineEndingsAndEncoding() throws {
        try put("a\r\nb\r\n")
        var d = try open()
        XCTAssertEqual(d.text, "a\nb\n")
        XCTAssertFalse(d.isDirty)
        d.edit("a\nb\nc\n")
        try d.save()
        XCTAssertEqual(Array(try get().utf8), Array("a\r\nb\r\nc\r\n".utf8))
        XCTAssertThrowsError(try ScriptDocument(path: path, data: Data([0xff, 0xfe, 0x00])))
    }

    func testWatcher() throws {
        let seen = expectation(description: "Änderung gemeldet")
        seen.assertForOverFulfill = false
        var written = false // FSEvents meldet anfangs noch das Anlegen des Ordners
        let w = FolderWatcher(path: dir, latency: 0.1) { if written { seen.fulfill() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            written = true
            try? self.put("geändert\n")
        }
        wait(for: [seen], timeout: 5)
        withExtendedLifetime(w) {}
    }
}

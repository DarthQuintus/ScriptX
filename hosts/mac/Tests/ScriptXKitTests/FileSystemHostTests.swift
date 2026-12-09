import XCTest
@testable import ScriptXKit

final class FileSystemHostTests: XCTestCase {
    var dir: String!
    let fs = FileSystemHost(downloadTimeout: 0.5)

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-fs-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private func code(_ body: () throws -> Void) -> String? {
        do { try body(); return nil } catch let e as WireError { return e.code } catch { return "andere" }
    }

    func testWriteReadUTF8AndBase64() throws {
        try fs.write(path: dir + "/a.txt", data: "Grüße", encoding: "utf8")
        XCTAssertEqual(try fs.read(path: dir + "/a.txt", encoding: "utf8")["data"] as? String, "Grüße")
        XCTAssertEqual(try fs.read(path: dir + "/a.txt", encoding: "base64")["data"] as? String, "R3LDvMOfZQ==")
        try fs.write(path: dir + "/b.bin", data: "AAH/", encoding: "base64")
        XCTAssertEqual(try fs.stat(path: dir + "/b.bin")["size"] as? Int, 3)
    }

    func testErrorsUseWireCodes() {
        XCTAssertEqual(code { _ = try fs.read(path: dir + "/fehlt", encoding: "utf8") }, "not_found")
        XCTAssertEqual(code { try fs.write(path: dir + "/kein/ordner.txt", data: "", encoding: "utf8") }, "not_found")
        XCTAssertEqual(code { _ = try fs.read(path: "relativ.txt", encoding: "utf8") }, "invalid_params")
        XCTAssertEqual(code { try fs.write(path: dir + "/x", data: "%%%", encoding: "base64") }, "invalid_params")
        XCTAssertEqual(code { try fs.remove(path: dir + "/fehlt") }, "not_found")
    }

    func testTreeOperations() throws {
        try fs.mkdir(path: dir + "/A/B", recursive: true)
        XCTAssertEqual(code { try fs.mkdir(path: dir + "/X/Y", recursive: false) }, "not_found")
        try fs.write(path: dir + "/A/B/f.js", data: "x", encoding: "utf8")
        try fs.copy(from: dir + "/A", to: dir + "/C")
        try fs.move(from: dir + "/C", to: dir + "/D")
        XCTAssertEqual(try fs.list(path: dir)["names"] as? [String], ["A", "D"])
        XCTAssertEqual(code { try fs.copy(from: dir + "/A", to: dir + "/D") }, "host_error")
        try fs.remove(path: dir + "/D")
        XCTAssertEqual(try fs.stat(path: dir + "/D")["exists"] as? Bool, false)
        XCTAssertEqual(try fs.stat(path: dir + "/A")["isDirectory"] as? Bool, true)
    }

    func testICloudPlaceholdersCountAsFiles() throws {
        // Nicht geladene iCloud-Datei „Weg.js“ liegt als „.Weg.js.icloud“ im Ordner
        try "".write(toFile: dir + "/.Weg.js.icloud", atomically: true, encoding: .utf8)
        try "1".write(toFile: dir + "/Da.js", atomically: true, encoding: .utf8)
        XCTAssertEqual(try fs.list(path: dir)["names"] as? [String], ["Da.js", "Weg.js"])
        XCTAssertEqual(try fs.stat(path: dir + "/Weg.js")["exists"] as? Bool, true)
        // Außerhalb von iCloud kann der Download nicht starten → klarer Fehler statt Hänger
        XCTAssertEqual(code { _ = try fs.read(path: dir + "/Weg.js", encoding: "utf8") }, "host_error")
        XCTAssertEqual(FileSystemHost.logicalName(".icloud"), ".icloud")
        XCTAssertEqual(FileSystemHost.logicalName(".X.icloud"), "X")
    }
}

import XCTest
@testable import ScriptXKit

/// Abrundung Abschnitt 7: Versionsverlauf, Fehlerbericht, Konsole (Zeilen, Netzanfragen).
final class DebuggingTests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-debug-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir + "/Scripts", withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private var history: ScriptHistory { ScriptHistory(directory: URL(fileURLWithPath: dir + "/Versions"), limit: 3) }

    func testHistoryKeepsDistinctVersionsNewestFirst() throws {
        let h = history
        let path = dir + "/Scripts/A.js"
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertNotNil(try h.record(path: path, text: "eins", reason: .before, date: t0))
        XCTAssertNil(try h.record(path: path, text: "eins", reason: .saved, date: t0 + 1), "gleich wie die neueste")
        try h.record(path: path, text: "zwei", reason: .saved, date: t0 + 2)
        let list = h.versions(for: path)
        XCTAssertEqual(list.map { try? $0.text() }, ["zwei", "eins"])
        XCTAssertEqual(list.map(\.reason), [.saved, .before])
        // Andere Datei, gleicher Name in anderem Ordner: getrennt
        XCTAssertTrue(h.versions(for: dir + "/Anders/A.js").isEmpty)
        // Nichts im Scripts-Ordner abgelegt
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir + "/Scripts"), [])
    }

    func testHistoryDropsOldestOverLimit() throws {
        let h = history
        let path = dir + "/Scripts/B.js"
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        for i in 0..<5 { try h.record(path: path, text: "v\(i)", reason: .saved, date: t0 + Double(i)) }
        XCTAssertEqual(h.versions(for: path).map { try? $0.text() }, ["v4", "v3", "v2"])
    }

    func testDeletedScriptsAreListed() throws {
        let h = history
        let kept = dir + "/Scripts/Da.js"
        try "x".write(toFile: kept, atomically: true, encoding: .utf8)
        try h.record(path: kept, text: "x", reason: .saved)
        try h.record(path: dir + "/Scripts/Weg.js", text: "alt", reason: .deleted)
        let deleted = h.deletedScripts(inFolder: dir + "/Scripts")
        XCTAssertEqual(deleted.map(\.path), [ScriptXRoots.clean(dir + "/Scripts/Weg.js")])
        XCTAssertEqual(try deleted.first?.latest.text(), "alt")
    }

    func testReportRedactsAndOnlyAddsSourceOnRequest() {
        let entries = [
            LogEntry(level: .log, text: "▶︎ alter Lauf"),
            LogEntry(level: .log, text: "weg"),
            LogEntry(level: .log, text: "▶︎ X gestartet"),
            LogEntry(level: .network, text: "GET https://api.example.com/v1?key=GEHEIM&q=1 → 200 · 1 KB · 12 ms"),
            LogEntry(level: .error, text: "Fehler in /Users/jemand/Docs/X.js", line: 3),
        ]
        let last = DebugReport.lastRun(entries)
        XCTAssertEqual(last.count, 3)
        var report = DebugReport(scriptName: "X", appVersion: "1.0 (1)", result: RunResult(failure: "kaputt"),
                                 entries: last, system: "macOS 26")
        report.source = nil
        let text = report.markdown
        XCTAssertFalse(text.contains("GEHEIM"))
        XCTAssertTrue(text.contains("https://api.example.com/v1?…"))
        XCTAssertTrue(text.contains("[net] GET"))
        XCTAssertFalse(text.contains("alter Lauf"))
        XCTAssertFalse(text.contains("```js"))
        XCTAssertTrue(DebugReport.redact("/Users/jemand/a", home: "/Users/jemand") == "~/a")
        report.source = "const u = 'https://x.de/?a=1'"
        XCTAssertTrue(report.markdown.contains("const u = 'https://x.de/?a=1'"), "Quelltext unverändert")
    }

    func testRequestLineForConsole() {
        let ok = HostDispatcher.describeRequest("GET https://x.de", .success(["status": 404, "body": "AAAA"]), since: Date())
        XCTAssertTrue(ok.hasPrefix("GET https://x.de → 404 · 3 Byte"), ok)
        XCTAssertTrue(ok.hasSuffix(" ms"))
        let failed = HostDispatcher.describeRequest("POST https://x.de", .failure(WireError("network", "Keine Verbindung")), since: Date())
        XCTAssertTrue(failed.hasPrefix("POST https://x.de → Keine Verbindung"), failed)
    }

    func testErrorEntryCarriesScriptLine() throws {
        let path = dir + "/Scripts/Zeile.js"
        try "let a = 1\nconsole.log('hallo')\nnull.x".write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir + "/Scripts", local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let collected = LineCollector()
        let engine = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: { logs.add($0); collected.add($0) })
        let result = engine.runAndWait(path: path)
        XCTAssertEqual(result.errorLine, 3)
        XCTAssertEqual(collected.lines, [nil, 3])
    }
}

private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int?] = []
    func add(_ e: LogEntry) { lock.lock(); values.append(e.line); lock.unlock() }
    var lines: [Int?] { lock.lock(); defer { lock.unlock() }; return values }
}

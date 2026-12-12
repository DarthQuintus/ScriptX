import XCTest
@testable import ScriptXKit

final class LogCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [LogEntry] = []
    func add(_ e: LogEntry) { lock.lock(); entries.append(e); lock.unlock() }
    var texts: [String] { lock.lock(); defer { lock.unlock() }; return entries.map(\.text) }
    /// Ohne die vom Host gemeldeten Netzanfragen
    var consoleTexts: [String] { lock.lock(); defer { lock.unlock() }; return entries.filter { $0.level != .network }.map(\.text) }
    var levels: [LogLevel] { lock.lock(); defer { lock.unlock() }; return entries.map(\.level) }
}

final class ScriptEngineTests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-tests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private func file(_ rel: String, _ content: String) throws {
        let p = dir + "/" + rel
        try FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try content.write(toFile: p, atomically: true, encoding: .utf8)
    }

    private func engine(_ logs: LogCollector) throws -> ScriptEngine {
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_local", cache: dir + "/_cache", temp: dir + "/_tmp")
        return try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: logs.add)
    }

    func testRunsScriptWithAwaitModulesArgsAndConfig() throws {
        try file("Main.js", """
        const lib = importModule('lib/rechnen')
        const x = await Promise.resolve(lib.add(40, 2))
        console.log('Ergebnis', x, args.queryParameters.q, config.runsInApp)
        console.warn('Achtung')
        """)
        try file("lib/rechnen.js", "module.exports = { add: (a, b) => a + b }")
        let logs = LogCollector()
        let result = try engine(logs).runAndWait(path: dir + "/Main.js", options: RunOptions(queryParameters: ["q": "hallo"]))
        XCTAssertTrue(result.ok, result.errorMessage ?? "")
        XCTAssertEqual(logs.texts, ["Ergebnis 42 hallo true", "Achtung"])
        XCTAssertEqual(logs.levels, [.log, .warn])
    }

    func testWidgetOptionsReachConfig() throws {
        try file("W.js", "console.log(config.runsInWidget, config.widgetFamily, args.widgetParameter)")
        let logs = LogCollector()
        _ = try engine(logs).runAndWait(path: dir + "/W.js", options: RunOptions(widgetParameter: "p", widgetFamily: "small"))
        XCTAssertEqual(logs.texts, ["true small p"])
    }

    func testErrorLinesMatchScriptInRealJSContext() throws {
        try file("Fehler.js", "let a = 1\n\nnull.x")
        try file("Syntax.js", "\nlet = = 1")
        let logs = LogCollector()
        let r1 = try engine(logs).runAndWait(path: dir + "/Fehler.js")
        XCTAssertFalse(r1.ok)
        XCTAssertEqual(r1.errorName, "TypeError")
        XCTAssertEqual(r1.errorLine, 3)
        let r2 = try engine(logs).runAndWait(path: dir + "/Syntax.js")
        XCTAssertEqual(r2.errorName, "SyntaxError")
        XCTAssertEqual(r2.errorLine, 2)
        XCTAssertTrue(logs.texts[0].hasPrefix("Fehler:3: TypeError"), logs.texts[0])
    }

    func testMissingCapabilityGivesClearMessage() throws {
        try file("Termin.js", "await CalendarEvent.today()")
        let logs = LogCollector()
        let r = try engine(logs).runAndWait(path: dir + "/Termin.js")
        XCTAssertEqual(r.errorName, "UnsupportedError")
        XCTAssertTrue(logs.texts.first?.hasPrefix("Termin") == true, logs.texts.joined())
    }

    func testAsyncHostCallsRoundTrip() throws {
        try file("da.txt", "x")
        let e = try engine(LogCollector())
        // fs.download läuft über post → Hintergrund-Queue → onMessage zurück in den JSContext
        XCTAssertEqual(e.callHostAsyncForTesting("fs.download", ["path": dir + "/da.txt"]), "ok")
        XCTAssertEqual(e.callHostAsyncForTesting("fs.download", ["path": dir + "/fehlt.txt"]), "HostError:not_found")
        // ui.* meldet der Mac-Host noch nicht → UnsupportedError, ohne den Host zu fragen
        XCTAssertEqual(e.callHostAsyncForTesting("ui.alert", ["title": "x"]), "UnsupportedError:unsupported")
    }

    func testListScriptsReadsHeader() throws {
        try file("B.js", "// Variables used by Scriptable.\n// These must be at the very top of the file. Do not edit.\n// icon-color: teal; icon-glyph: search-dollar;\n")
        try file("a.js", "1")
        try file("Ordner/C.js", "1")
        try file("daten.json", "{}")
        let list = try engine(LogCollector()).listScripts()
        XCTAssertEqual(list.map(\.name), ["a", "B"])
        XCTAssertEqual(list[1].iconGlyph, "search-dollar")
        XCTAssertEqual(list[1].iconColor, "teal")
    }

    func testListFailsClearlyForMissingRoot() throws {
        let roots = ScriptXRoots(icloud: dir + "/gibtsnicht", local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let e = try ScriptEngine(roots: roots)
        XCTAssertThrowsError(try e.listScripts()) { err in
            XCTAssertTrue(err.localizedDescription.contains("nicht gefunden"), err.localizedDescription)
        }
    }

    func testMissingFileReported() throws {
        let logs = LogCollector()
        let r = try engine(logs).runAndWait(path: dir + "/Weg.js")
        XCTAssertFalse(r.ok)
        XCTAssertTrue(logs.texts.first?.contains("Nicht gefunden") ?? false, logs.texts.description)
    }
}

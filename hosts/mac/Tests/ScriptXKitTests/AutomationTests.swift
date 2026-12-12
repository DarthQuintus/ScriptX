import XCTest
@testable import ScriptXKit

/// Abrundung 8: Menüleiste und Zeitpläne (Rechnung und Weg durch die Engine).
final class AutomationTests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-auto-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private func run(_ source: String, _ options: RunOptions, logs: LogCollector = LogCollector()) throws -> RunResult {
        try source.write(toFile: dir + "/A.js", atomically: true, encoding: .utf8)
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_local", cache: dir + "/_cache", temp: dir + "/_tmp")
        return try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: logs.add).runAndWait(path: dir + "/A.js", options: options)
    }

    func testMenuBarRunDeliversContentAndAction() throws {
        var options = RunOptions()
        options.menuBar = true
        options.menuBarAction = "plus"
        let logs = LogCollector()
        let r = try run("""
        console.log(config.runsInMenuBar, config.runsInApp, args.menuBarAction)
        ScriptX.setMenuBar({ title: "3", symbol: "bolt", items: ["Eins", "-", { title: "Mehr", action: "plus", checked: true,
          items: [{ title: "Web", url: "https://example.com" }] }], refreshAfter: new Date(Date.now() + 120000) })
        """, options, logs: logs)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs.texts, ["true false plus"])
        let m = try XCTUnwrap(r.menuBar)
        XCTAssertEqual(m.title, "3")
        XCTAssertEqual(m.symbol, "bolt")
        XCTAssertEqual(m.items.count, 3)
        XCTAssertTrue(m.items[1].separator)
        XCTAssertEqual(m.items[2].action, "plus")
        XCTAssertTrue(m.items[2].checked)
        XCTAssertEqual(m.items[2].items?.first?.url, "https://example.com")
        let next = m.nextRefresh(after: Date())
        XCTAssertGreaterThan(next.timeIntervalSinceNow, 100)
    }

    func testMenuBarFromWidgetAndRefreshLimits() throws {
        var options = RunOptions()
        options.menuBar = true
        let r = try run("const w = new ListWidget(); w.addText('1.234 kcal'); w.addText('Ziel 2.000'); Script.setWidget(w)", options)
        XCTAssertEqual(r.menuBar?.title, "1.234 kcal")
        XCTAssertEqual(r.menuBar?.items.map(\.title), ["Ziel 2.000"])
        // Normaler Lauf: kein Menüleisten-Eintrag
        XCTAssertNil(try run("Script.setWidget(new ListWidget())", RunOptions()).menuBar)

        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(MenuBarContent(title: "").nextRefresh(after: now), now.addingTimeInterval(300))
        XCTAssertEqual(MenuBarContent(title: "", refreshAfter: 0).nextRefresh(after: now), now.addingTimeInterval(30))
        XCTAssertEqual(MenuBarContent(title: "", refreshAfter: 1_003_600_000).nextRefresh(after: now), now.addingTimeInterval(3600))
    }

    func testScheduledRunSeesTrigger() throws {
        var options = RunOptions()
        options.trigger = .wake
        let logs = LogCollector()
        _ = try run("console.log(config.runsOnSchedule, config.runsInApp, args.trigger)", options, logs: logs)
        XCTAssertEqual(logs.texts, ["true false wake"])
    }

    func testScheduleNextRun() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let date = { (d: Int, h: Int, m: Int) in cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }
        var s = ScriptSchedule()
        XCTAssertFalse(s.isActive)
        XCTAssertNil(s.nextRun(after: date(12, 9, 0), lastRun: date(12, 9, 0), calendar: cal))

        s.repeats = .interval
        s.intervalMinutes = 30
        XCTAssertEqual(s.nextRun(after: date(12, 9, 10), lastRun: date(12, 9, 0), calendar: cal), date(12, 9, 30))
        // Verpasst (Mac schlief): sofort einmal nachholen
        XCTAssertEqual(s.nextRun(after: date(12, 12, 0), lastRun: date(12, 9, 0), calendar: cal), date(12, 12, 0))

        s.repeats = .daily
        s.hour = 8
        s.minute = 15
        XCTAssertEqual(s.nextRun(after: date(12, 7, 0), lastRun: date(12, 7, 0), calendar: cal), date(12, 8, 15))
        XCTAssertEqual(s.nextRun(after: date(12, 8, 15), lastRun: date(12, 8, 15), calendar: cal), date(13, 8, 15))
        // 12.12.2026 ist ein Samstag; nur montags (2) → 14.12.
        s.weekdays = [2]
        XCTAssertEqual(s.nextRun(after: date(12, 9, 0), lastRun: date(12, 9, 0), calendar: cal), date(14, 8, 15))

        var events = ScriptSchedule()
        events.afterWake = true
        XCTAssertTrue(events.isActive)
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(ScriptSchedule.self, from: data), s)
    }

    func testCancelledFlagDoesNotDependOnLanguage() throws {
        XCTAssertFalse(RunResult(failure: "x").wasCancelled)
        XCTAssertTrue(RunResult(json: #"{"ok":false,"cancelled":true,"error":{"name":"HostError","message":"Script was cancelled."}}"#).wasCancelled)
        XCTAssertFalse(RunResult(json: #"{"ok":false,"error":{"name":"HostError","message":"Script wurde abgebrochen."}}"#).wasCancelled)
    }
}

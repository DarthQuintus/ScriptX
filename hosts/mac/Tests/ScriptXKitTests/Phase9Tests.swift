import AppKit
import Contacts
import EventKit
import XCTest
@testable import ScriptXKit
import ScriptXWidgetKit

/// Ersetzt Kalender, Kontakte … – die Tests fassen nie echte Daten an.
private final class FakeSystemServices: SystemServices, @unchecked Sendable {
    let capabilities = ["calendar", "contacts", "location", "speech"]
    private let lock = NSLock()
    private var list: [String] = []
    private(set) var ended = 0
    var calls: [String] { lock.withLock { list } }

    func callSync(_ name: String, _ params: [String: Any]) throws -> Any? {
        lock.withLock { list.append(name) }
        return ["id": "neu", "occurrence": NSNull()]
    }

    func call(_ name: String, _ params: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        lock.withLock { list.append(name) }
        switch name {
        case "cal.events": done(.success(["calendars": [["id": "k", "title": "Privat", "color": "#FF0000"]], "events": [["id": "e", "title": "Termin", "calendarId": "k", "start": 0, "end": 1000]]]))
        case "sys.location": done(.failure(MacSystemServices.denied("deinen Standort", "Ortungsdienste")))
        default: done(.success(nil))
        }
    }

    func endRun() { lock.withLock { ended += 1 } }
}

final class Phase9Tests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-p9-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(atPath: dir) }

    /// QuickLook beendet das Programm, wenn die Vorschau zweimal geschlossen wird (Fenster + `close()`).
    @MainActor
    func testVorschauSchliessenStuerztNichtAb() async throws {
        try XCTSkipIf(NSScreen.main == nil, "ohne Bildschirm")
        _ = NSApplication.shared
        let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
        for stoppen in [false, true] {
            let ui = MacUIHost { _, _ in }
            let name = "Vorschau-\(UUID().uuidString).png"
            let zu = expectation(description: "geschlossen")
            ui.call("ui.quicklook", ["name": name, "data": png]) { _ in zu.fulfill() }
            var fenster: NSWindow?
            for _ in 0 ..< 100 where fenster == nil {
                try await Task.sleep(nanoseconds: 20_000_000)
                fenster = NSApp.windows.first { $0.title == name }
            }
            let w = try XCTUnwrap(fenster)
            try await Task.sleep(nanoseconds: 300_000_000)
            if stoppen { ui.closeAll() } else { w.performClose(nil) }
            await fulfillment(of: [zu], timeout: 5)
        }
    }

    private var roots: ScriptXRoots { ScriptXRoots(icloud: dir, local: dir + "/_local", cache: dir + "/_cache", temp: dir + "/_tmp") }

    private func run(_ source: String, options: RunOptions = RunOptions(), system: SystemServices? = nil) throws -> (RunResult, [String]) {
        let path = dir + "/T.js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), system: system, onLog: logs.add)
        return (e.runAndWait(path: path, options: options, timeout: 20), logs.texts)
    }

    // MARK: Systemdienste

    func testSystemServicesReachTheScript() throws {
        let fake = FakeSystemServices()
        let (r, logs) = try run("""
        const [e] = await CalendarEvent.today(); console.log(e.title, e.calendar.title)
        e.title = "x"; e.save(); console.log(e.identifier)
        try { await Location.current() } catch (err) { console.log(err.message.includes("Ortungsdienste")) }
        try { await Dictation.start() } catch (err) { console.log(err.name) }
        Speech.speak("x")
        """, system: fake)
        XCTAssertTrue(r.ok, logs.joined(separator: "\n"))
        XCTAssertEqual(logs, ["Termin Privat", "neu", "true", "UnsupportedError"]) // Diktat braucht ein Fenster
        XCTAssertEqual(fake.calls, ["cal.events", "cal.saveEvent", "sys.location", "sys.speak"])
        XCTAssertEqual(fake.ended, 1)
    }

    func testWithoutServicesScriptsGetAClearError() throws {
        let (r, logs) = try run("try { await CalendarEvent.today() } catch (e) { console.log(e.name) }")
        XCTAssertTrue(r.ok)
        XCTAssertEqual(logs, ["UnsupportedError"])
    }

    /// Ohne Begründung in der Info.plist beendet macOS den Prozess beim Zugriff – dann darf es die Fähigkeit nicht geben.
    func testCapabilitiesNeedUsageDescription() throws {
        XCTAssertEqual(MacSystemServices.capabilities { _ in false }, ["speech"])
        let plist = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Support/ScriptX-Info.plist").standardized
        let keys = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any])
        XCTAssertEqual(MacSystemServices.capabilities { keys[$0] != nil }, ["speech", "calendar", "contacts", "location", "photosRead"])
        for k in ["NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"] { XCTAssertNotNil(keys[k], k) }
    }

    func testRecurrenceRules() throws {
        let r = try XCTUnwrap(CalendarHost.rule(["frequency": "weekly", "interval": 2, "daysOfTheWeek": [2, 9, 4], "setPositions": [], "count": 5]))
        XCTAssertEqual(r.frequency, .weekly)
        XCTAssertEqual(r.interval, 2)
        XCTAssertEqual(r.daysOfTheWeek?.map(\.dayOfTheWeek.rawValue), [2, 4])
        XCTAssertNil(r.setPositions)
        XCTAssertEqual(r.recurrenceEnd?.occurrenceCount, 5)
        XCTAssertNotNil(CalendarHost.rule(["frequency": "daily", "interval": 1, "endDate": 1_000_000])?.recurrenceEnd?.endDate)
        XCTAssertNil(CalendarHost.rule(["frequency": "nie"]))
    }

    func testCalendarColors() {
        XCTAssertEqual(CalendarHost.hex(CalendarHost.color("#12AB9F")), "#12AB9F")
        XCTAssertEqual(CalendarHost.hex(nil), "#8E8E93")
    }

    func testContactRoundTrip() {
        let c = CNMutableContact()
        ContactsHost.apply([
            "givenName": "Ada", "familyName": "L", "note": "egal", "birthday": 1_000_000_000_000,
            "emailAddresses": [["label": "Privat", "value": "a@example.com"]], "phoneNumbers": [["value": "123"]],
            "postalAddresses": [["street": "Weg 1", "city": "Ort"]], "socialProfiles": [["service": "X", "username": "ada"]],
            "urlAddresses": [["value": "https://example.com"]], "dates": [["label": "Jubiläum", "date": 0]],
        ], to: c)
        let w = ContactsHost.wireContact(c)
        XCTAssertEqual(w["givenName"] as? String, "Ada")
        XCTAssertNil(w["note"])
        func first(_ k: String, _ f: String) -> String? { (w[k] as? [[String: Any]])?.first?[f] as? String }
        XCTAssertEqual(first("emailAddresses", "value"), "a@example.com")
        XCTAssertEqual(first("emailAddresses", "label"), "Privat")
        XCTAssertEqual(first("phoneNumbers", "value"), "123")
        XCTAssertEqual(first("postalAddresses", "city"), "Ort")
        XCTAssertEqual(first("socialProfiles", "username"), "ada")
        XCTAssertEqual(c.birthday?.year, 2001)
        XCTAssertNotNil(w["birthday"])
        XCTAssertTrue(JSONSerialization.isValidJSONObject(w))
        ContactsHost.apply(["givenName": "Ada", "birthday": NSNull()], to: c) // gelöschter Geburtstag
        XCTAssertNil(c.birthday)
    }

    // MARK: Dateien

    func testTagsAndExtendedAttributes() throws {
        let (r, logs) = try run("""
        const fm = FileManager.iCloud(), f = fm.joinPath(fm.documentsDirectory(), "a.txt")
        fm.writeString(f, "x")
        fm.addTag(f, "Wichtig"); console.log(fm.allTags(f).join()); fm.removeTag(f, "Wichtig"); console.log(fm.allTags(f).length)
        fm.writeExtendedAttribute(f, "Grüße", "local.test"); console.log(fm.readExtendedAttribute(f, "local.test"), fm.allExtendedAttributes(f).includes("local.test"))
        fm.removeExtendedAttribute(f, "local.test"); console.log(fm.readExtendedAttribute(f, "local.test"), fm.readString(f))
        fm.removeExtendedAttribute(f, "local.test")
        console.log(fm.bookmarkExists("gibt es sicher nicht"))
        """)
        XCTAssertTrue(r.ok, logs.joined(separator: "\n"))
        XCTAssertEqual(logs, ["Wichtig", "0", "Grüße true", "null x", "false"])
    }

    // MARK: Neues Script

    func testScriptNames() throws {
        XCTAssertEqual(try ScriptTemplate.cleanName("  Mein Script.js "), "Mein Script")
        for bad in ["", "  ", ".js", "../x", "a/b", "a:b", ".versteckt", "a\nb", String(repeating: "x", count: 300)] {
            XCTAssertThrowsError(try ScriptTemplate.cleanName(bad), bad)
        }
    }

    func testNewScriptsNeverOverwrite() throws {
        let path = try ScriptTemplate.widget.create(named: "Neu", in: dir)
        let info = try XCTUnwrap(try ScriptEngine(roots: roots, secrets: MemorySecretStore()).listScripts().first)
        XCTAssertEqual(info.name, "Neu")
        XCTAssertEqual(info.iconColor, "blue")
        try Data("meins".utf8).write(to: URL(fileURLWithPath: path))
        XCTAssertThrowsError(try ScriptTemplate.empty.create(named: "Neu.js", in: dir)) { XCTAssertTrue($0.localizedDescription.contains("gibt schon")) }
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "meins")
        // nur in iCloud vorhanden, noch nicht geladen
        FileManager.default.createFile(atPath: dir + "/.Wolke.js.icloud", contents: nil)
        XCTAssertThrowsError(try ScriptTemplate.empty.create(named: "Wolke", in: dir))
        XCTAssertThrowsError(try ScriptTemplate.empty.create(named: "x", in: dir + "/fehlt"))
    }

    func testTemplatesRun() throws {
        for t in ScriptTemplate.allCases {
            let path = try t.create(named: "Vorlage-\(t.rawValue)", in: dir)
            let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore())
            let r = e.runAndWait(path: path, options: RunOptions(widgetFamily: "small"), timeout: 20)
            XCTAssertTrue(r.ok, r.errorMessage ?? "")
            XCTAssertEqual(r.widgetJSON != nil, t == .widget)
        }
    }

    func testRootsKnowTheirFolder() {
        var r = roots
        XCTAssertTrue(r.folderExists)
        XCTAssertFalse(r.isScriptableFolder)
        r.icloud = dir + "/fehlt"
        XCTAssertFalse(r.folderExists)
        r.icloud = ScriptXRoots.clean(ScriptXRoots.scriptableICloudFolder)
        XCTAssertTrue(r.isScriptableFolder)
    }

    // MARK: Bedienelemente in Widgets

    func testInteractiveElementsDecodeAndRender() async throws {
        let (r, logs) = try run("""
        const w = new ListWidget(); w.backgroundStyle = "transparent"
        const p = w.addProgress(70, { progressColor: Color.red() }); p.addText("70")
        w.addProgress(30, { style: "linear" })
        w.addButton("Los", { id: "go" }); w.addRefreshButton("Neu"); w.addToggle("An", true, { id: "t" })
        const s = w.addStack(); s.setAction("Tipp", { id: "s" }); s.addText("x")
        Script.setWidget(w)
        """, options: RunOptions(widgetFamily: "large"))
        XCTAssertTrue(r.ok, logs.joined())
        let tree = try WidgetTree.decode(Data(try XCTUnwrap(r.widgetJSON).utf8))
        XCTAssertTrue(tree.isTransparent)
        guard case .stack(let ring) = tree.children[0], case .stack(let bar) = tree.children[1], case .control(let button) = tree.children[2],
              case .control(let refresh) = tree.children[3], case .control(let toggle) = tree.children[4], case .stack(let tap) = tree.children[5] else {
            return XCTFail("falscher Baum")
        }
        XCTAssertEqual(ring.progress?.value, 70)
        XCTAssertEqual(bar.progress?.style, "linear")
        XCTAssertEqual([button.action, refresh.action, toggle.action, tap.action?.id], ["go", nil, "t", "s"])
        XCTAssertEqual([button.isOn, toggle.isOn], [nil, true])
        let png = await MainActor.run { WidgetImageExport.png(tree: tree, family: .large, dark: false) }
        XCTAssertNotNil(png)
        if let out = ProcessInfo.processInfo.environment["SCRIPTX_TEST_PNG"] { try png?.write(to: URL(fileURLWithPath: out)) }
    }

    func testWidgetActionReachesTheScript() throws {
        let script = """
        const fm = FileManager.local(), f = fm.joinPath(fm.documentsDirectory(), "an.txt")
        if (args.widgetAction) fm.writeString(f, String(args.widgetAction.id + args.widgetAction.isOn))
        const w = new ListWidget(); w.addText(fm.fileExists(f) ? fm.readString(f) : "nichts"); Script.setWidget(w)
        """
        try script.write(toFile: dir + "/W.js", atomically: true, encoding: .utf8)
        let store = WidgetStore(directory: URL(fileURLWithPath: dir + "/_widgets"))
        let u = WidgetUpdater(roots: roots, store: store)
        let request = WidgetRequest(script: "W", parameter: nil, family: "small")
        XCTAssertTrue(try XCTUnwrap(u.update(request).tree).contains("nichts"))
        XCTAssertTrue(try XCTUnwrap(u.update(request, action: WidgetAction(id: "t", isOn: true)).tree).contains("ttrue"))
        XCTAssertTrue(try XCTUnwrap(u.update(request).tree).contains("ttrue"))
    }

    func testActionHandshake() async throws {
        let store = WidgetStore(directory: URL(fileURLWithPath: dir + "/_widgets"))
        let a = WidgetStore.ActionRequest(script: "A", parameter: "p", family: "small", action: WidgetAction(id: "x", isOn: false))
        // ScriptX nimmt sie an und erledigt sie
        let file = try store.postAction(a)
        async let waited = store.waitForAction(file)
        let claimed = store.claimActions()
        XCTAssertEqual(claimed.map(\.action.action), [WidgetAction(id: "x", isOn: false)])
        XCTAssertTrue(store.claimActions().isEmpty) // jede nur einmal
        store.finishAction(claimed[0].file)
        let done = await waited
        XCTAssertTrue(done)
        // ScriptX läuft nicht: verfällt, statt später noch etwas umzuschalten
        let lost = try store.postAction(a)
        let ok = await store.waitForAction(lost, claim: 0.1)
        XCTAssertFalse(ok)
        XCTAssertTrue(store.claimActions().isEmpty)
        // veraltet
        var old = a
        old.date = Date(timeIntervalSinceNow: -60)
        _ = try store.postAction(old)
        XCTAssertTrue(store.claimActions().isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.actionsDirectory.path), [])
    }
}

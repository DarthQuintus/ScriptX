import UserNotifications
import XCTest
@testable import ScriptXKit
import ScriptXWidgetKit

/// Merkt sich Mitteilungen, ohne sie anzuzeigen.
private final class FakeNotificationService: NotificationService, @unchecked Sendable {
    private let lock = NSLock()
    private var list: [(String, [String: Any])] = []
    var calls: [(String, [String: Any])] { lock.withLock { list } }

    func call(_ name: String, _ params: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        lock.withLock { list.append((name, params)) }
        done(.success(name == "sys.notifications" ? ["notifications": [["id": "p", "title": "Geplant"]]] : ["id": "x"]))
    }
}

final class Phase5Tests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-p5-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private var roots: ScriptXRoots {
        ScriptXRoots(icloud: dir, local: dir + "/_local", cache: dir + "/_cache", temp: dir + "/_tmp")
    }

    private func run(_ source: String, options: RunOptions = RunOptions(), notifier: NotificationService? = nil,
                     callbacks: CallbackCenter = CallbackCenter()) throws -> (RunResult, [String]) {
        let path = dir + "/T.js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), notifier: notifier, callbacks: callbacks, onLog: logs.add)
        return (e.runAndWait(path: path, options: options, timeout: 20), logs.texts)
    }

    private func link(_ s: String) -> ScriptXLink? { URL(string: s).flatMap { ScriptXLink($0) } }

    func testLinks() {
        XCTAssertEqual(link("scriptx:///run/Mein%20Script?p=24.12.%3BX"), .run(script: "Mein Script", parameters: ["p": "24.12.;X"]))
        XCTAssertEqual(link("scriptx://run/A"), .run(script: "A", parameters: [:]))
        XCTAssertEqual(link("scriptx://run?scriptName=A%20B&x=1"), .run(script: "A B", parameters: ["x": "1"]))
        XCTAssertEqual(link("scriptable:///run/A"), .run(script: "A", parameters: [:]))
        XCTAssertEqual(link("scriptable:///run?scriptName=A&openEditor=true"), .open(script: "A"))
        XCTAssertEqual(link("scriptx:///open/A"), .open(script: "A"))
        XCTAssertEqual(link("scriptx://x-callback/ID/success?result=ok"), .callback(id: "ID", status: "success", parameters: ["result": "ok"]))
        for bad in ["https://run/A", "scriptx://run", "scriptx:///run/..%2Fgeheim", "scriptx://unbekannt/x", "scriptable://x-callback/ID/success"] {
            XCTAssertNil(link(bad), bad)
        }
    }

    func testScriptableLinksAreRedirected() {
        XCTAssertEqual(ScriptXLink.url(for: "scriptable:///run/A?x=1")?.absoluteString, "scriptx:///run/A?x=1")
        XCTAssertEqual(ScriptXLink.url(for: "https://example.com")?.absoluteString, "https://example.com")
        XCTAssertEqual(ScriptXLink.url(for: "scriptable:///add")?.absoluteString, "scriptable:///add")
    }

    func testScriptPathStaysInFolder() throws {
        try "".write(toFile: dir + "/A.js", atomically: true, encoding: .utf8)
        XCTAssertEqual(roots.scriptPath(named: "A"), dir + "/A.js")
        XCTAssertNil(roots.scriptPath(named: "../A"))
        XCTAssertNil(roots.scriptPath(named: "fehlt"))
        XCTAssertEqual(roots.scriptNames(), ["A"])
    }

    func testShortcutOptions() throws {
        var o = RunOptions(shortcutParameter: #"{"a": [1, 2]}"#)
        o.inBackground = true
        o.fileURLs = ["/x/y.txt"]
        let source = "console.log(typeof args.shortcutParameter, args.fileURLs[0], config.runsInApp, config.runsWithSiri); Script.setShortcutOutput({ ok: args.shortcutParameter.a || null })"
        var (r, logs) = try run(source, options: o)
        XCTAssertEqual(logs, ["string /x/y.txt false true"])
        o.shortcutParameterIsJSON = true
        (r, logs) = try run(source, options: o)
        XCTAssertEqual(logs, ["object /x/y.txt false true"])
        let out = try JSONSerialization.jsonObject(with: Data(try XCTUnwrap(r.shortcutOutput).utf8)) as? [String: [Int]]
        XCTAssertEqual(out, ["ok": [1, 2]])
    }

    func testNotificationReachesHost() throws {
        let n = FakeNotificationService()
        var o = RunOptions()
        o.notificationJSON = #"{"id":"alt","title":"Start","userInfo":{"k":1}}"#
        let (r, logs) = try run("""
        const n = new Notification(); n.identifier = "x"; n.title = "Hallo"; n.sound = "default"; n.setDailyTrigger(8, 15, true)
        await n.schedule()
        console.log((await Notification.allPending())[0].title, args.notification.title, args.notification.userInfo.k)
        """, options: o, notifier: n)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(logs, ["Geplant Start 1"])
        XCTAssertEqual(n.calls.map(\.0), ["sys.notify", "sys.notifications"])
        XCTAssertEqual(n.calls[0].1["title"] as? String, "Hallo")
    }

    func testNotificationContentTriggerAndTap() throws {
        let p: [String: Any] = [
            "id": "x", "title": "T", "body": "B", "sound": "default", "threadId": "t", "openURL": "scriptx:///run/A", "scriptName": "A",
            "userInfo": ["k": 1], "actions": [["title": "Öffnen", "url": "https://example.com", "destructive": false], ["title": "Weg", "url": NSNull(), "destructive": true]],
            "trigger": ["type": "calendar", "weekday": 2, "hour": 8, "minute": 30, "repeats": true],
        ]
        let c = MacNotificationService.content(p)
        XCTAssertEqual([c.title, c.body, c.threadIdentifier], ["T", "B", "t"])
        XCTAssertNotNil(c.sound)
        XCTAssertEqual(c.categoryIdentifier, MacNotificationService.category(p)?.identifier)
        let t = try XCTUnwrap(MacNotificationService.trigger(p) as? UNCalendarNotificationTrigger)
        XCTAssertEqual([t.dateComponents.weekday, t.dateComponents.hour, t.dateComponents.minute], [2, 8, 30])
        XCTAssertTrue(t.repeats)

        XCTAssertEqual(MacNotificationService.tap(c, action: UNNotificationDefaultActionIdentifier)?.openURL, "scriptx:///run/A")
        XCTAssertEqual(MacNotificationService.tap(c, action: "action0")?.openURL, "https://example.com")
        let second = try XCTUnwrap(MacNotificationService.tap(c, action: "action1"))
        XCTAssertNil(second.openURL)
        XCTAssertEqual(second.scriptName, "A")
        XCTAssertNil(MacNotificationService.tap(c, action: UNNotificationDismissActionIdentifier))

        let d = MacNotificationService.describe(UNNotificationRequest(identifier: "x", content: c, trigger: t), delivered: nil)
        XCTAssertEqual((d["userInfo"] as? [String: Int]), ["k": 1])
        XCTAssertNotNil(d["nextTriggerDate"] as? Double)

        let past: [String: Any] = ["trigger": ["type": "date", "date": 1000]]
        XCTAssertNil(MacNotificationService.trigger(past))
    }

    func testCommandLineNotificationPassesTextAsArguments() {
        let args = CommandLineNotificationService.arguments(["title": "A\" & quit", "body": "B"])
        XCTAssertEqual(Array(args.dropFirst(2)), ["B", "A\" & quit", ""])
        XCTAssertFalse(args[1].contains("quit"))
    }

    func testCallbackURL() throws {
        let center = CallbackCenter()
        center.isActive = true
        center.opener = { url in
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let status = q.first { $0.name == "name" }?.value ?? ""
            guard let back = q.first(where: { $0.name == "x-" + status })?.value, let u = URL(string: back + "?result=fertig&errorMessage=kaputt"),
                  case .callback(let id, let s, let p)? = ScriptXLink(u) else { return false }
            DispatchQueue.global().async { center.handle(id: id, status: s, parameters: p) }
            return true
        }
        let (r, logs) = try run("""
        for (const status of ["success", "error", "cancel", "niemand"]) {
          const cb = new CallbackURL("x://x-callback-url/y"); cb.addParameter("name", status)
          try { console.log((await cb.open()).result) } catch (e) { console.log(e.code, e.message) }
        }
        """, callbacks: center)
        XCTAssertTrue(r.ok, r.errorMessage ?? "")
        XCTAssertEqual(Array(logs.prefix(3)), ["fertig", "host_error kaputt", "cancelled Abgebrochen"])
        XCTAssertTrue(logs.last?.hasPrefix("host_error Keine App") == true)
        XCTAssertFalse(center.handle(id: "unbekannt", status: "success", parameters: [:]))
    }
}

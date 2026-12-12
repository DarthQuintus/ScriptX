import XCTest
@testable import ScriptXKit

/// KI über das Abo: ein nachgebautes „claude“ (Shell-Script) statt echter Anfragen.
final class AITests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-ai-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private let login = #"{"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"pro"}"#
    private let start = #"echo '{"type":"system","subtype":"init","session_id":"S1","model":"m","apiKeySource":"none"}'"#

    private func provider(login: String? = nil, body: String) throws -> ClaudeCodeProvider {
        let path = dir + "/claude"
        let script = """
        #!/bin/sh
        if [ "$1" = auth ]; then echo '\(login ?? self.login)'; exit 0; fi
        printf '%s\\n' "$@" > args.txt
        env > env.txt
        \(body)
        """
        try script.write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return ClaudeCodeProvider(path: path, folder: dir + "/leer")
    }

    private func run(_ source: String, _ provider: AIProvider, stopAfter: TimeInterval? = nil) throws -> (RunResult, [String]) {
        try run(source, AIHost(providers: [provider]), stopAfter: stopAfter)
    }

    private func run(_ source: String, _ ai: AIHost, stopAfter: TimeInterval? = nil) throws -> (RunResult, [String]) {
        let path = dir + "/T.js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), ai: ai, onLog: logs.add)
        if let stopAfter { DispatchQueue.global().asyncAfter(deadline: .now() + stopAfter) { e.stop() } }
        return (e.runAndWait(path: path, timeout: 20), logs.texts)
    }

    private func read(_ name: String) throws -> String { try String(contentsOfFile: dir + "/leer/" + name, encoding: .utf8) }

    private let catching = "try { console.log(await new AI().ask('Hallo')) } catch (e) { console.log(e.code, e.message) }"

    func testAnswerStreamAndFollowUp() throws {
        let p = try provider(body: """
        cat > eingabe.txt
        \(start)
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Grü"}}}'
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"ße"}}}'
        echo '{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","unifiedWindows":{"five_hour":{"utilization":0.5,"resetsAt":100}}}}'
        printf '{"type":"result","subtype":"success","is_error":false,"result":"Grüße","session_id":"S1"}'
        """)
        let (result, logs) = try run("""
        const ai = new AI()
        ai.instructions = "Regel"
        ai.onText = (t, all) => console.log("+" + t, all)
        console.log(await ai.ask("Wie geht's?\\nZeile 2"), ai.limits.fiveHour.used, ai.limits.fiveHour.resetsAt, ai.limits.sevenDay)
        ai.onText = null
        await ai.ask("weiter")
        console.log(ScriptX.platform, (await AI.providers())[0].plan)
        """, p)
        XCTAssertTrue(result.ok, "\(logs)")
        XCTAssertEqual(logs, ["+Grü Grü", "+ße Grüße", "Grüße 0.5 100000 null", "mac pro"])
        let args = try read("args.txt")
        XCTAssertTrue(args.contains("--resume=S1\n"), args)
        XCTAssertTrue(args.contains("--tools\n\n"), "keine Werkzeuge: \(args)")
        XCTAssertTrue(args.contains("--system-prompt\nRegel\n"), args)
        XCTAssertTrue(try read("eingabe.txt").contains("weiter"))
    }

    func testNoKeysInEnvironment() throws {
        let env = ClaudeCodeProvider.environment(["HOME": "/h", "USER": "u", "ANTHROPIC_API_KEY": "x", "ANTHROPIC_BASE_URL": "y", "OPENAI_API_KEY": "z"])
        XCTAssertEqual(env, ["HOME": "/h", "USER": "u", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"])
    }

    func testApiKeyIsRefused() throws {
        let p = try provider(body: #"echo '{"type":"system","subtype":"init","apiKeySource":"ANTHROPIC_API_KEY"}'; exec sleep 15"#)
        let begin = Date()
        let (_, logs) = try run(catching, p)
        XCTAssertTrue(logs.first?.hasPrefix("login_required") == true, "\(logs)")
        XCTAssertLessThan(Date().timeIntervalSince(begin), 8)
    }

    func testPermissionIsAskedWithScriptName() throws {
        let p = try provider(body: "echo lief > lief.txt\n\(start)\nprintf '{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"Ja\",\"session_id\":\"S1\"}'")
        let asked = LogCollector()
        defer { AIPermission.ask = nil }
        AIPermission.ask = { script, provider, _, done in asked.add(LogEntry(level: .log, text: script + "/" + provider)); done(false) }
        let denied = try run(catching, p).1
        XCTAssertEqual(asked.texts, ["T/Claude"])
        XCTAssertTrue(denied.first?.hasPrefix("cancelled") == true, "\(denied)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir + "/leer/lief.txt"), "ohne Erlaubnis startet claude nicht")
        AIPermission.ask = { _, _, _, done in DispatchQueue.global().async { done(true) } }
        XCTAssertEqual(try run(catching, p).1, ["Ja"])
    }

    func testLoginProblems() throws {
        let keyLogin = try provider(login: #"{"loggedIn":true,"authMethod":"api_key"}"#, body: "echo nie > lief.txt")
        XCTAssertTrue(try run(catching, keyLogin).1.first?.hasPrefix("login_required") == true)
        let out = try provider(login: #"{"loggedIn":false}"#, body: "echo nie > lief.txt")
        XCTAssertTrue(try run(catching, out).1.first?.hasPrefix("login_required") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir + "/leer/lief.txt"))
        let missing = ClaudeCodeProvider(path: dir + "/fehlt", folder: dir + "/leer")
        XCTAssertEqual(try run(catching, missing).1, ["login_required Claude Code ist nicht installiert."])
    }

    func testSetupStatusAndTestRequest() async throws {
        let ok = try provider(body: """
        cat > /dev/null
        \(start)
        printf '{"type":"result","subtype":"success","is_error":false,"result":" OK ","session_id":"S1"}'
        """)
        let status = ok.status()
        XCTAssertEqual(status.state, .ready)
        XCTAssertEqual(status.plan, "pro")
        XCTAssertEqual(status.location, dir + "/claude")
        let answer = try await AIProviders.test(ok)
        XCTAssertEqual(answer, "OK")

        XCTAssertEqual(try provider(login: #"{"loggedIn":false}"#, body: "").status().state, .notLoggedIn)
        XCTAssertEqual(try provider(login: #"{"loggedIn":true,"authMethod":"api_key"}"#, body: "").status().state, .wrongLogin)
        let missing = ClaudeCodeProvider(path: dir + "/fehlt", folder: dir + "/leer")
        XCTAssertEqual(missing.status().state, .notInstalled)
        do {
            _ = try await AIProviders.test(missing)
            XCTFail("ohne Programm keine Antwort")
        } catch let error as AIProviderError {
            XCTAssertEqual(error.code, "login_required")
        }
        XCTAssertEqual(AIProviders.list.map(\.id), ["claude", "chatgpt", "ollama", "apple"])
        XCTAssertFalse(missing.setup.installCommand.isEmpty)
    }

    func testTestRequestCanBeCancelled() async throws {
        let slow = try provider(body: "cat > /dev/null; sleep 30")
        let task = Task { try await AIProviders.test(slow) }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("abgebrochen")
        } catch let error as AIProviderError {
            XCTAssertEqual(error.code, "cancelled")
        }
    }

    func testChosenProviderIsUsedAndKeptForFollowUps() throws {
        let choice = Choice()
        choice.set("b")
        let host = AIHost(providers: [FakeProvider(id: "a"), FakeProvider(id: "b")], chosen: { choice.value })
        let (result, logs) = try run("""
        console.log((await AI.providers()).map(p => p.id + ":" + p.preferred).join(" "))
        const ai = new AI()
        console.log(ai.provider, await ai.ask("1"), ai.provider)
        """, host)
        XCTAssertTrue(result.ok, "\(logs)")
        XCTAssertEqual(logs, ["a:false b:true", "null b:1 b"])

        // Rückfrage bleibt beim Anbieter des Gesprächs; reset() nimmt wieder den gewählten; feste Angabe gewinnt
        choice.set("b")
        let (r2, logs2) = try run("""
        const ai = new AI()
        await ai.ask("1")
        console.log(await ai.ask("2"))
        ai.reset()
        console.log(await ai.ask("3"))
        console.log(await new AI("b").ask("4"))
        """, AIHost(providers: [FakeProvider(id: "a"), FakeProvider(id: "b", onAsk: { if $0 == "1" { choice.set("a") } })], chosen: { choice.value }))
        XCTAssertTrue(r2.ok, "\(logs2)")
        XCTAssertEqual(logs2, ["b:2", "a:3", "b:4"])

        // Unbekannte gespeicherte Wahl: der erste Anbieter
        XCTAssertEqual(AIProviders.preferred("weg", in: [FakeProvider(id: "a"), FakeProvider(id: "b")]), "a")
        XCTAssertEqual(AIProviders.preferred(nil, in: [FakeProvider(id: "a")]), "a")
    }

    func testLimitRefusalAndCrash() throws {
        let limit = try provider(body: """
        echo '{"type":"rate_limit_event","rate_limit_info":{"status":"rejected"}}'
        echo '{"type":"result","subtype":"success","is_error":true,"result":"Reset um 15 Uhr"}'
        """)
        XCTAssertTrue(try run(catching, limit).1.first?.hasPrefix("limit_reached") == true)
        let refusal = try provider(body: #"echo '{"type":"result","subtype":"success","is_error":false,"result":"","stop_reason":"refusal"}'"#)
        XCTAssertTrue(try run(catching, refusal).1.first?.hasPrefix("refused") == true)
        let crash = try provider(body: "echo kaputt >&2; exit 3")
        let text = try run(catching, crash).1.first ?? ""
        XCTAssertTrue(text.hasPrefix("host_error") && text.contains("Code 3"), text)
    }

    func testCancelAndStopEndTheProcess() throws {
        let slow = try provider(body: "\(start)\necho $$ > pid.txt\nexec sleep 60")
        let (result, logs) = try run("""
        const ai = new AI()
        Timer.schedule(1500, false, () => ai.cancel())
        try { await ai.ask("x") } catch (e) { console.log(e.code) }
        """, slow)
        XCTAssertTrue(result.ok)
        XCTAssertEqual(logs, ["cancelled"])
        try assertProcessEnds()

        let (stopped, _) = try run("await new AI().ask('x')", slow, stopAfter: 1.5)
        XCTAssertTrue(stopped.wasCancelled)
        try assertProcessEnds()
    }

    private func assertProcessEnds() throws {
        let pid = try XCTUnwrap(Int32(try read("pid.txt").trimmingCharacters(in: .whitespacesAndNewlines)))
        for _ in 0..<50 where kill(pid, 0) == 0 { usleep(100_000) }
        XCTAssertNotEqual(kill(pid, 0), 0, "claude läuft noch")
        try FileManager.default.removeItem(atPath: dir + "/leer/pid.txt")
    }
}

private final class Choice: @unchecked Sendable {
    private let lock = NSLock()
    private var id: String?
    var value: String? { lock.withLock { id } }
    func set(_ new: String) { lock.withLock { id = new } }
}

/// Anbieter ohne Programm: antwortet sofort mit „<id>:<Frage>“.
private final class FakeProvider: AIProvider, @unchecked Sendable {
    let id: String
    var name: String { id.uppercased() }
    let onAsk: @Sendable (String) -> Void

    init(id: String, onAsk: @escaping @Sendable (String) -> Void = { _ in }) {
        self.id = id
        self.onAsk = onAsk
    }

    var setup: AIProviderSetup {
        AIProviderSetup(program: id, subscription: "", vendor: "", installCommand: "", loginCommand: "", loginHint: "",
                        locations: [], guide: URL(string: "https://example.com")!)
    }

    func status() -> AIProviderStatus { AIProviderStatus(id: id, name: name) }

    func ask(_ request: AIRequest, onText: @escaping @Sendable (String) -> Void, done: @escaping @Sendable (AIResult) -> Void) -> AITask {
        onAsk(request.prompt)
        done(.success(["text": "\(id):\(request.prompt)", "session": "S-\(id)", "model": NSNull(), "limits": NSNull()] as [String: Any]))
        return Done()
    }

    private final class Done: AITask { func cancel() {} }
}

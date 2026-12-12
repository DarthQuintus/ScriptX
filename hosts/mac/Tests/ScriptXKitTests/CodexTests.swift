import XCTest
@testable import ScriptXKit

/// ChatGPT über das Abo: ein nachgebautes „codex“ (Shell-Script) statt echter Anfragen.
final class CodexTests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-codex-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private let start = #"echo '{"type":"thread.started","thread_id":"T1"}'; echo '{"type":"turn.started"}'"#
    private let finish = #"echo '{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}'"#

    private func message(_ text: String) -> String {
        #"echo '{"type":"item.completed","item":{"id":"i","type":"agent_message","text":"\#(text)"}}'"#
    }

    /// `login`: Ausgabe von `codex login status` (nach stderr) und Rückgabewert
    private func provider(login: (String, Int32) = ("Logged in using ChatGPT", 0), body: String) throws -> CodexProvider {
        let path = dir + "/codex"
        let script = """
        #!/bin/sh
        if [ "$1" = login ]; then echo '\(login.0)' >&2; exit \(login.1); fi
        printf '%s\\n' "$@" > args.txt
        env > env.txt
        for f in bild-*; do [ -f "$f" ] && echo "$f" >> bilder.txt; done
        \(body)
        """
        try script.write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return CodexProvider(path: path, folder: dir + "/leer")
    }

    private func run(_ source: String, _ provider: AIProvider, stopAfter: TimeInterval? = nil) throws -> (RunResult, [String]) {
        let path = dir + "/T.js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), ai: AIHost(providers: [provider]), onLog: logs.add)
        if let stopAfter { DispatchQueue.global().asyncAfter(deadline: .now() + stopAfter) { e.stop() } }
        return (e.runAndWait(path: path, timeout: 20), logs.texts)
    }

    private func read(_ name: String) throws -> String { try String(contentsOfFile: dir + "/leer/" + name, encoding: .utf8) }
    private func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: dir + "/leer/" + name) }

    private let catching = "try { console.log(await new AI('chatgpt').ask('Hallo')) } catch (e) { console.log(e.code, e.message) }"

    func testAnswerFollowUpAndArguments() throws {
        let p = try provider(body: """
        cat > eingabe.txt
        \(start)
        echo '{"type":"item.completed","item":{"id":"r","type":"reasoning","text":"denke"}}'
        \(message("Hallo"))
        \(message("Welt"))
        \(finish)
        """)
        let (result, logs) = try run("""
        const ai = new AI("chatgpt")
        ai.instructions = 'Regel "eins"\\nzwei'
        ai.model = "gpt-5"
        ai.onText = (t, all) => console.log("+" + JSON.stringify(t), JSON.stringify(all))
        const img = Image.fromData(Data.fromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
        console.log(JSON.stringify(await ai.ask("Frage", [img])), ai.limits)
        ai.onText = null
        await ai.ask("weiter")
        const list = await AI.providers()
        console.log(list[0].id, list[0].name, list[0].available)
        """, p)
        XCTAssertTrue(result.ok, "\(logs)")
        XCTAssertEqual(logs, [#"+"Hallo" "Hallo""#, #"+"\n\nWelt" "Hallo\n\nWelt""#, #""Hallo\n\nWelt" null"#, "chatgpt ChatGPT true"])
        let args = try read("args.txt").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        // Zweite Anfrage: Rückfrage im selben Gespräch
        XCTAssertTrue(args.contains("resume") && args.contains("T1"), "\(args)")
        XCTAssertEqual(args.suffix(2), ["-", ""])
        for needed in ["exec", "--json", "--skip-git-repo-check", "--ignore-user-config", "sandbox_mode=\"read-only\"",
                       "web_search=\"disabled\"", "features.shell_tool=false", "approval_policy=\"never\"", "model=\"gpt-5\"",
                       #"developer_instructions="Regel \"eins\"\nzwei""#] {
            XCTAssertTrue(args.contains(needed), "\(needed) fehlt: \(args)")
        }
        XCTAssertLessThan(args.firstIndex(of: "-c")!, args.firstIndex(of: "exec")!, "Einstellungen vor exec")
        XCTAssertEqual(try read("eingabe.txt"), "weiter")
        // Das Bild lag während der ersten Anfrage als Datei vor und ist danach weg
        let images = try read("bilder.txt").split(separator: "\n")
        XCTAssertEqual(images.count, 1)
        XCTAssertTrue(images[0].hasSuffix(".png"))
        XCTAssertFalse(exists(String(images[0])))
    }

    func testNoKeysInEnvironment() throws {
        let env = CodexProvider.environment(program: "/x/bin/codex",
                                            ["HOME": "/h", "USER": "u", "OPENAI_API_KEY": "a", "CODEX_API_KEY": "b", "CODEX_ACCESS_TOKEN": "c", "CODEX_HOME": "/c"])
        XCTAssertEqual(env, ["HOME": "/h", "USER": "u", "PATH": "/x/bin:/usr/bin:/bin:/usr/sbin:/sbin"])
    }

    func testLoginStates() throws {
        let ok = try provider(body: "")
        XCTAssertEqual(ok.status().state, .ready)
        XCTAssertEqual(ok.status().location, dir + "/codex")
        let key = try provider(login: ("API key configured - sk-proj-***abcde", 0), body: "echo nie > lief.txt")
        XCTAssertEqual(key.status().state, .wrongLogin)
        XCTAssertTrue(try run(catching, key).1.first?.hasPrefix("login_required") == true)
        let out = try provider(login: ("Not logged in", 1), body: "echo nie > lief.txt")
        XCTAssertEqual(out.status().state, .notLoggedIn)
        XCTAssertTrue(try run(catching, out).1.first?.hasPrefix("login_required") == true)
        XCTAssertFalse(exists("lief.txt"), "ohne ChatGPT-Anmeldung startet codex exec nicht")
        let missing = CodexProvider(path: dir + "/fehlt", folder: dir + "/leer")
        XCTAssertEqual(missing.status().state, .notInstalled)
        XCTAssertEqual(try run(catching, missing).1, ["login_required Codex ist nicht installiert."])
    }

    func testToolUseIsStopped() throws {
        let p = try provider(body: """
        \(start)
        echo '{"type":"item.started","item":{"id":"c","type":"command_execution","command":"ls","aggregated_output":"","status":"in_progress"}}'
        echo $$ > pid.txt
        exec sleep 15
        """)
        let begin = Date()
        let logs = try run(catching, p).1
        XCTAssertTrue(logs.first?.hasPrefix("refused") == true, "\(logs)")
        XCTAssertLessThan(Date().timeIntervalSince(begin), 8)
        try assertProcessEnds()
    }

    func testFailures() throws {
        let limit = try provider(body: """
        \(start)
        echo '{"type":"turn.failed","error":{"message":"You have hit your usage limit. Try again later."}}'
        """)
        XCTAssertTrue(try run(catching, limit).1.first?.hasPrefix("limit_reached") == true)
        let fatal = try provider(body: #"echo '{"type":"error","message":"stream disconnected"}'; exit 1"#)
        let text = try run(catching, fatal).1.first ?? ""
        XCTAssertTrue(text.hasPrefix("host_error") && text.contains("stream disconnected"), text)
        let crash = try provider(body: "echo kaputt >&2; exit 3")
        let crashText = try run(catching, crash).1.first ?? ""
        XCTAssertTrue(crashText.hasPrefix("host_error") && crashText.contains("Code 3") && crashText.contains("kaputt"), crashText)
    }

    func testCancelEndsTheProcess() throws {
        let slow = try provider(body: "\(start)\necho $$ > pid.txt\nexec sleep 60")
        let (result, logs) = try run("""
        const ai = new AI("chatgpt")
        Timer.schedule(1500, false, () => ai.cancel())
        try { await ai.ask("x") } catch (e) { console.log(e.code) }
        """, slow)
        XCTAssertTrue(result.ok)
        XCTAssertEqual(logs, ["cancelled"])
        try assertProcessEnds()
    }

    func testSetupTestRequest() async throws {
        let ok = try provider(body: "cat > /dev/null\n\(start)\n\(message(" OK "))\n\(finish)")
        let answer = try await AIProviders.test(ok)
        XCTAssertEqual(answer, "OK")
        XCTAssertEqual(CodexProvider.tomlString("a\u{1}\"\\"), #""a\u0001\"\\""#)
    }

    private func assertProcessEnds() throws {
        let pid = try XCTUnwrap(Int32(try read("pid.txt").trimmingCharacters(in: .whitespacesAndNewlines)))
        for _ in 0..<50 where kill(pid, 0) == 0 { usleep(100_000) }
        XCTAssertNotEqual(kill(pid, 0), 0, "codex läuft noch")
    }
}

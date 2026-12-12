import XCTest
@testable import ScriptXKit

/// Lokale KI über Ollama: ein nachgebauter Ollama-Dienst (URLProtocol) statt echter Anfragen.
final class OllamaTests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-ollama-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        FakeOllama.reset()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private func provider(installed: Bool = true, chosen: String? = nil) -> OllamaProvider {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [FakeOllama.self]
        let program = dir + "/ollama"
        if installed { FileManager.default.createFile(atPath: program, contents: Data()) } else { try? FileManager.default.removeItem(atPath: program) }
        return OllamaProvider(base: URL(string: "http://ollama.test")!, session: URLSession(configuration: c),
                              programs: [program], chosenModel: { chosen })
    }

    private func run(_ source: String, _ provider: AIProvider) throws -> (RunResult, [String]) {
        let path = dir + "/T.js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), ai: AIHost(providers: [provider]), onLog: logs.add)
        return (e.runAndWait(path: path, timeout: 20), logs.texts)
    }

    private let catching = "try { console.log(await new AI('ollama').ask('Hallo')) } catch (e) { console.log(e.code, e.message) }"

    private static func lines(_ objects: [[String: Any]]) -> Data {
        objects.reduce(into: Data()) { $0 += (try! JSONSerialization.data(withJSONObject: $1)) + Data("\n".utf8) }
    }

    func testStreamFollowUpImagesAndModel() throws {
        FakeOllama.models = ["nomic-embed-text:latest", "gemma3:4b", "llama3.2:latest"]
        FakeOllama.chat = { _ in (200, Self.lines([
            ["message": ["role": "assistant", "content": "Grü"], "done": false],
            ["message": ["role": "assistant", "content": "ße"], "done": false],
            ["message": ["role": "assistant", "content": ""], "done": true, "done_reason": "stop"],
        ])) }
        let (result, logs) = try run("""
        const ai = new AI("ollama")
        ai.instructions = "Regel"
        ai.onText = (t, all) => console.log("+" + t, all)
        const img = Image.fromData(Data.fromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
        console.log(await ai.ask("Wie geht's?", [img]), ai.limits)
        ai.onText = null
        ai.model = "llama3.2"
        await ai.ask("weiter")
        const p = (await AI.providers())[0]
        console.log(p.id, p.available, p.models.join(","))
        """, provider(chosen: "gemma3:4b"))
        XCTAssertTrue(result.ok, "\(logs)")
        XCTAssertEqual(logs, ["+Grü Grü", "+ße Grüße", "Grüße null", "ollama true gemma3:4b,llama3.2:latest"])
        let bodies = FakeOllama.bodies
        XCTAssertEqual(bodies.count, 2)
        XCTAssertEqual(bodies[0]["model"] as? String, "gemma3:4b")
        XCTAssertNil(bodies[0]["tools"], "keine Werkzeuge")
        let first = bodies[0]["messages"] as! [[String: Any]]
        XCTAssertEqual(first.map { $0["role"] as! String }, ["system", "user"])
        XCTAssertEqual(first[0]["content"] as? String, "Regel")
        XCTAssertEqual((first[1]["images"] as? [String])?.count, 1)
        // Rückfrage: Verlauf mitgeschickt, Modell aus ai.model („:latest“ ergänzt)
        XCTAssertEqual(bodies[1]["model"] as? String, "llama3.2:latest")
        let second = bodies[1]["messages"] as! [[String: Any]]
        XCTAssertEqual(second.map { $0["role"] as! String }, ["system", "user", "assistant", "user"])
        XCTAssertEqual(second[2]["content"] as? String, "Grüße")
        XCTAssertEqual(second[3]["content"] as? String, "weiter")
    }

    func testStates() throws {
        FakeOllama.models = nil
        XCTAssertEqual(provider().status().state, .notRunning)
        XCTAssertEqual(provider(installed: false).status().state, .notInstalled)
        XCTAssertTrue(try run(catching, provider()).1.first?.hasPrefix("login_required") == true)
        FakeOllama.models = []
        XCTAssertEqual(provider().status().state, .noModel)
        XCTAssertTrue(try run(catching, provider()).1.first?.hasPrefix("login_required") == true)
        FakeOllama.models = ["gemma3:4b"]
        let ready = provider().status()
        XCTAssertEqual(ready.state, .ready)
        XCTAssertEqual(ready.models, ["gemma3:4b"])
        XCTAssertTrue(FakeOllama.bodies.isEmpty, "ohne Modell keine Anfrage")
        XCTAssertTrue(provider().setup.local)
    }

    func testMissingModelAndErrors() throws {
        FakeOllama.models = ["gemma3:4b"]
        let logs = try run("try { const ai = new AI('ollama'); ai.model = 'qwen3'; await ai.ask('x') } catch (e) { console.log(e.code, e.message) }", provider()).1
        XCTAssertTrue(logs.first?.hasPrefix("invalid_params") == true && logs.first?.contains("ollama pull qwen3") == true, "\(logs)")
        FakeOllama.chat = { _ in (500, Data(#"{"error":"model runner has unexpectedly stopped"}"#.utf8)) }
        let failed = try run(catching, provider()).1.first ?? ""
        XCTAssertTrue(failed.hasPrefix("host_error") && failed.contains("unexpectedly stopped"), failed)
        FakeOllama.chat = { _ in (200, Self.lines([["message": ["content": "a"], "done": false], ["error": "kaputt"]])) }
        let midway = try run(catching, provider()).1.first ?? ""
        XCTAssertTrue(midway.hasPrefix("host_error") && midway.contains("kaputt"), midway)
    }

    func testCancelClosesTheConnection() throws {
        FakeOllama.models = ["gemma3:4b"]
        FakeOllama.chat = { _ in (200, nil) }   // antwortet nie
        let begin = Date()
        let (result, logs) = try run("""
        const ai = new AI("ollama")
        Timer.schedule(800, false, () => ai.cancel())
        try { await ai.ask("x") } catch (e) { console.log(e.code) }
        """, provider())
        XCTAssertTrue(result.ok)
        XCTAssertEqual(logs, ["cancelled"])
        XCTAssertLessThan(Date().timeIntervalSince(begin), 8)
        for _ in 0..<30 where !FakeOllama.stopped { usleep(100_000) }
        XCTAssertTrue(FakeOllama.stopped, "Verbindung zu Ollama geschlossen")
    }

    func testPickModel() {
        let models = ["gemma3:4b", "llama3.2:latest"]
        XCTAssertEqual(OllamaProvider.pick(nil, chosen: nil, from: models), "gemma3:4b")
        XCTAssertEqual(OllamaProvider.pick(nil, chosen: "llama3.2", from: models), "llama3.2:latest")
        XCTAssertEqual(OllamaProvider.pick(nil, chosen: "weg", from: models), "gemma3:4b")
        XCTAssertNil(OllamaProvider.pick("qwen3", chosen: "gemma3:4b", from: models))
    }
}

/// Nachgebauter Ollama-Dienst: /api/tags und /api/chat.
final class FakeOllama: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _models: [String]? = nil
    nonisolated(unsafe) private static var _chat: (@Sendable ([String: Any]) -> (Int, Data?))? = nil
    nonisolated(unsafe) private static var _bodies: [[String: Any]] = []
    nonisolated(unsafe) private static var _stopped = false

    /// nil = Dienst nicht erreichbar
    static var models: [String]? { get { lock.withLock { _models } } set { lock.withLock { _models = newValue } } }
    /// (Status, Antwort); Antwort nil = hängt
    static var chat: (@Sendable ([String: Any]) -> (Int, Data?))? { get { lock.withLock { _chat } } set { lock.withLock { _chat = newValue } } }
    static var bodies: [[String: Any]] { lock.withLock { _bodies } }
    static var stopped: Bool { lock.withLock { _stopped } }

    static func reset() {
        lock.withLock { _models = nil; _chat = nil; _bodies = []; _stopped = false }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let models = Self.models else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let path = request.url?.path ?? ""
        if path == "/api/tags" {
            let body = try! JSONSerialization.data(withJSONObject: ["models": models.map { ["name": $0, "model": $0] }])
            respond(200, body)
            return
        }
        var raw = request.httpBody ?? Data()
        if raw.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: buf.count); if n <= 0 { break }; raw.append(buf, count: n) }
            stream.close()
        }
        let body = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] ?? [:]
        Self.lock.withLock { Self._bodies.append(body) }
        let (code, data) = Self.chat?(body) ?? (404, Data(#"{"error":"not found"}"#.utf8))
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/x-ndjson"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        guard let data else { return }
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func respond(_ code: Int, _ data: Data) {
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        Self.lock.withLock { Self._stopped = true }
    }
}

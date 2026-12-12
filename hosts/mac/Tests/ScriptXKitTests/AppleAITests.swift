import XCTest
@testable import ScriptXKit

/// Werkzeuge des Scripts für die KI (`ai.tools`, Apple Intelligence): Brücke im Host mit einem nachgebauten Anbieter,
/// dazu die Übersetzung der JSON-Schemas. Keine echten Anfragen an das Modell.
final class AppleAITests: XCTestCase {
    var dir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-apple-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private func run(_ source: String, _ ai: AIHost) throws -> (RunResult, [String]) {
        let path = dir + "/T.js"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let e = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), ai: ai, onLog: logs.add)
        return (e.runAndWait(path: path, timeout: 20), logs.texts)
    }

    private let tools = """
    ai.tools = [
      { name: "summe", parameters: { type: "object", properties: { a: { type: "number" }, b: { type: "number" } } },
        run: ({ a, b }) => { console.log("summe", a, b); return { summe: a + b } } },
      { name: "kaputt", run: () => { throw new Error("geht nicht") } },
    ]
    """

    func testToolCallsReachTheScript() throws {
        let provider = ToolProvider { request in
            let a = try await request.callTool!("summe", #"{"a":2,"b":3}"#)
            let b = try await request.callTool!("kaputt", "{}")
            return "\(a) | \(b)"
        }
        let (result, logs) = try run("""
        const ai = new AI("tooly")
        \(tools)
        console.log(await ai.ask("Rechne"))
        """, AIHost(providers: [provider]))
        XCTAssertTrue(result.ok, result.errorMessage ?? "")
        XCTAssertEqual(logs.first, "summe 2 3")
        XCTAssertEqual(logs.last, #"{"summe":5} | Fehler: geht nicht"#)
        XCTAssertEqual(provider.toolNames, ["summe", "kaputt"])
    }

    func testCancelEndsAWaitingToolCall() throws {
        let provider = ToolProvider { request in
            try await request.callTool!("warten", "{}")
        }
        let (result, logs) = try run("""
        const ai = new AI("tooly")
        ai.tools = [{ name: "warten", run: () => new Promise(() => {}) }]
        const p = ai.ask("Los")
        Timer.schedule(200, false, () => ai.cancel())
        try { await p } catch (e) { console.log(e.code) }
        Script.complete()
        """, AIHost(providers: [provider]))
        XCTAssertTrue(result.ok, result.errorMessage ?? "")
        XCTAssertEqual(logs, ["cancelled"])
        XCTAssertTrue(provider.sawCancellation)
    }

    func testProviderWithoutToolsRefusesThem() throws {
        let provider = ToolProvider(tools: false) { _ in "nie" }
        let (_, logs) = try run("""
        const ai = new AI("tooly")
        \(tools)
        try { await ai.ask("Hallo") } catch (e) { console.log(e.code) }
        ai.tools = []
        console.log(await ai.ask("Ohne"))
        const list = await AI.providers()
        console.log(list[0].tools)
        """, AIHost(providers: [provider]))
        XCTAssertEqual(logs, ["invalid_params", "nie", "false"])
    }

    func testAppleProviderIsListedWithTools() {
        let apple = AIProviders.all.first { $0.id == "apple" }
        XCTAssertNotNil(apple)
        XCTAssertTrue(apple?.supportsTools ?? false)
        XCTAssertTrue(apple?.setup.builtIn ?? false)
        XCTAssertFalse(AIProviders.all.filter { $0.id != "apple" }.contains { $0.supportsTools })
    }

    func testJSONSchemaTranslation() throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("FoundationModels erst ab macOS 26") }
        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "ort": ["type": "string", "description": "Stadt"],
                "tage": ["type": "integer"],
                "einheit": ["type": "string", "enum": ["C", "F"]],
                "genau": ["type": ["boolean", "null"]],
                "orte": ["type": "array", "items": ["type": "object", "properties": ["name": ["type": "string"]]], "maxItems": 3],
                "frei": [:] as [String: Any],
            ],
            "required": ["ort", "tage"],
        ]
        let made = try AppleSchema.make(schema, name: "wetter")
        let json = String(decoding: try JSONEncoder().encode(made), as: UTF8.self)
        for key in ["ort", "tage", "einheit", "genau", "orte", "frei", "Stadt"] {
            XCTAssertTrue(json.contains("\"\(key)\""), "\(key) fehlt in \(json)")
        }
        XCTAssertNoThrow(try AppleSchema.make(["type": "object"], name: "leer"))
    }
}

/// Anbieter mit Werkzeugen, aber ohne Modell: `answer` ruft die Werkzeuge über `request.callTool` auf.
private final class ToolProvider: AIProvider, @unchecked Sendable {
    let id = "tooly"
    let name = "Tooly"
    let supportsTools: Bool
    let answer: @Sendable (AIRequest) async throws -> String
    private let lock = NSLock()
    private var _names: [String] = []
    private var _cancelled = false
    var toolNames: [String] { lock.withLock { _names } }
    var sawCancellation: Bool { lock.withLock { _cancelled } }

    init(tools: Bool = true, answer: @escaping @Sendable (AIRequest) async throws -> String) {
        supportsTools = tools
        self.answer = answer
    }

    var setup: AIProviderSetup {
        AIProviderSetup(program: id, subscription: "", vendor: "", installCommand: "", loginCommand: "", loginHint: "",
                        locations: [], guide: URL(string: "https://example.com")!)
    }

    func status() -> AIProviderStatus { AIProviderStatus(id: id, name: name) }

    func ask(_ request: AIRequest, onText: @escaping @Sendable (String) -> Void, done: @escaping @Sendable (AIResult) -> Void) -> AITask {
        lock.withLock { _names = request.tools.map(\.name) }
        let task = AsyncAITask(done: done)
        let answer = answer
        task.run(Task { [weak self] in
            do {
                let text = try await answer(request)
                return .success(["text": text, "session": "S", "model": NSNull(), "limits": NSNull()] as [String: Any])
            } catch {
                if error is CancellationError { self?.lock.withLock { self?._cancelled = true } }
                return .failure(WireError("cancelled", "Abgebrochen"))
            }
        })
        return task
    }
}

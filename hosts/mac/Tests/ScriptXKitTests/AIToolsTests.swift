import XCTest
@testable import ScriptXKit

/// Werkzeuge laufender Scripts für KI-Apps: Socket, MCP-Server (JSON-RPC über stdio) und AITools im Script.
/// Alles in einem eigenen Ordner – die echten Sockets und die echte Claude-App bleiben unberührt.
final class AIToolsTests: XCTestCase {
    var dir: String!
    var socketDir: String!

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx-tools-" + UUID().uuidString
        // Kurz halten: Socket-Pfade dürfen höchstens 103 Zeichen lang sein.
        socketDir = NSTemporaryDirectory() + "sx-" + UUID().uuidString.prefix(8)
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
        try? FileManager.default.removeItem(atPath: socketDir)
    }

    /// MCP-Server mit gesammelter Ausgabe; `request` schickt eine Anfrage und wartet auf die Antwort mit dieser id.
    final class Client: @unchecked Sendable {
        let lock = NSLock()
        var lines: [[String: Any]] = []
        var server: MCPServer!

        init(directory: String) {
            server = MCPServer(directory: directory) { [weak self] line in
                guard let self, let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return }
                self.lock.withLock { self.lines.append(obj) }
            }
        }

        func request(_ id: Int, _ method: String, _ params: [String: Any] = [:], timeout: Double = 10) -> [String: Any]? {
            let data = try! JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "method": method, "params": params])
            server.handle(line: String(decoding: data, as: UTF8.self))
            let end = Date().addingTimeInterval(timeout)
            while Date() < end {
                if let hit = lock.withLock({ lines.first { ($0["id"] as? Int) == id } }) { return hit }
                Thread.sleep(forTimeInterval: 0.02)
            }
            return nil
        }

        func notify(_ method: String) {
            server.handle(line: #"{"jsonrpc":"2.0","method":"\#(method)"}"#)
        }
    }

    func testRegistryAndMCPServer() throws {
        let registry = ToolRegistry(directory: socketDir)
        try registry.add(id: "A", name: "Kcal", tools: [["name": "heute", "description": "Kalorien", "inputSchema": ["type": "object"]]]) { tool, args, reply in
            reply(["content": [["type": "text", "text": "\(tool) \(args["x"] ?? "-")"]], "isError": false])
        }
        try registry.add(id: "B", name: "Zweites", tools: [["name": "heute", "description": "", "inputSchema": ["type": "object"]]]) { _, _, reply in
            reply(["content": [["type": "text", "text": "B"]], "isError": false])
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: registry.socketPath))

        let client = Client(directory: socketDir)
        let initialize = client.request(1, "initialize", ["protocolVersion": "2025-03-26", "capabilities": [:], "clientInfo": ["name": "t"]])
        let result = initialize?["result"] as? [String: Any]
        XCTAssertEqual(result?["protocolVersion"] as? String, "2025-03-26")
        XCTAssertEqual(((result?["capabilities"] as? [String: Any])?["tools"] as? [String: Any])?["listChanged"] as? Bool, true)
        client.notify("notifications/initialized")
        XCTAssertNotNil(client.request(2, "ping")?["result"])
        XCTAssertEqual((client.request(3, "resources/list")?["error"] as? [String: Any])?["code"] as? Int, -32601)

        let tools = ((client.request(4, "tools/list")?["result"] as? [String: Any])?["tools"] as? [[String: Any]]) ?? []
        XCTAssertEqual(tools.map { $0["name"] as? String }, ["heute", "heute_2"])
        XCTAssertTrue((tools[0]["description"] as? String ?? "").hasPrefix("Kalorien ("), "\(tools[0])")
        XCTAssertTrue((tools[1]["description"] as? String ?? "").contains("Zweites"), "\(tools[1])")

        let call = client.request(5, "tools/call", ["name": "heute", "arguments": ["x": 7]])?["result"] as? [String: Any]
        XCTAssertEqual((call?["content"] as? [[String: Any]])?.first?["text"] as? String, "heute 7")
        XCTAssertEqual(call?["isError"] as? Bool, false)
        let second = client.request(6, "tools/call", ["name": "heute_2"])?["result"] as? [String: Any]
        XCTAssertEqual((second?["content"] as? [[String: Any]])?.first?["text"] as? String, "B")

        // Script B endet: Liste ändert sich, die KI-App wird benachrichtigt; ein Aufruf meldet einen Fehler.
        registry.remove(id: "B")
        client.server.checkForChanges()
        XCTAssertTrue(client.lock.withLock { client.lines.contains { $0["method"] as? String == "notifications/tools/list_changed" } })
        let gone = client.request(7, "tools/call", ["name": "heute_2"])?["result"] as? [String: Any]
        XCTAssertEqual(gone?["isError"] as? Bool, true)

        registry.remove(id: "A")
        XCTAssertFalse(FileManager.default.fileExists(atPath: registry.socketPath), "Socket wird mit dem letzten Werkzeug entfernt")
        let empty = (client.request(8, "tools/list")?["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        XCTAssertEqual(empty?.count, 0)
    }

    func testStaleSocketIsRemoved() throws {
        try FileManager.default.createDirectory(atPath: socketDir, withIntermediateDirectories: true)
        // Prozess 999999 gibt es nicht: Die Datei ist ein Überbleibsel.
        let stale = socketDir + "/999999.sock"
        FileManager.default.createFile(atPath: stale, contents: Data())
        XCTAssertEqual(MCPServer(directory: socketDir) { _ in }.sockets(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stale))
    }

    func testScriptToolsEndToEnd() throws {
        let registry = ToolRegistry(directory: socketDir)
        let path = dir + "/Kcal.js"
        try """
        const tools = new AITools()
        let calls = 0
        tools.add({ name: "addiere", description: "Summe", parameters: { type: "object", properties: { a: { type: "number" }, b: { type: "number" } } },
          run: async ({ a, b }) => { calls++; return { summe: a + b } } })
        tools.add({ name: "fehler", run: () => { throw new Error("kaputt") } })
        tools.add({ name: "ende", run: () => { Timer.schedule(50, false, () => tools.close()); return "tschüss" } })
        tools.open()
        console.log("bereit", ScriptX.supports("tools"))
        """.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let engine = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), tools: AIToolsHost(registry: registry), onLog: logs.add)
        let finished = expectation(description: "Lauf zu Ende")
        let box = ResultBox()
        engine.run(path: path) { box.result = $0; finished.fulfill() }

        let client = Client(directory: socketDir)
        var tools: [[String: Any]] = []
        for _ in 0..<100 where tools.isEmpty {
            tools = ((client.request(1, "tools/list")?["result"] as? [String: Any])?["tools"] as? [[String: Any]]) ?? []
            client.lock.withLock { client.lines.removeAll() }
            if tools.isEmpty { Thread.sleep(forTimeInterval: 0.05) }
        }
        XCTAssertEqual(tools.map { $0["name"] as? String }, ["addiere", "fehler", "ende"])
        let schema = tools[0]["inputSchema"] as? [String: Any]
        XCTAssertNotNil((schema?["properties"] as? [String: Any])?["a"])

        let sum = client.request(2, "tools/call", ["name": "addiere", "arguments": ["a": 2, "b": 3]])?["result"] as? [String: Any]
        XCTAssertEqual((sum?["content"] as? [[String: Any]])?.first?["text"] as? String, "{\n  \"summe\": 5\n}")
        let failed = client.request(3, "tools/call", ["name": "fehler"])?["result"] as? [String: Any]
        XCTAssertEqual(failed?["isError"] as? Bool, true)
        XCTAssertEqual((failed?["content"] as? [[String: Any]])?.first?["text"] as? String, "kaputt")
        let bye = client.request(4, "tools/call", ["name": "ende"])?["result"] as? [String: Any]
        XCTAssertEqual((bye?["content"] as? [[String: Any]])?.first?["text"] as? String, "tschüss")

        wait(for: [finished], timeout: 10)
        XCTAssertEqual(box.result?.ok, true, "\(logs.texts)")
        XCTAssertEqual(logs.consoleTexts, ["bereit true", "AITools fehler: Error: kaputt"])
        XCTAssertEqual(logs.texts.filter { $0.contains("addiere") }.count, 1, "Aufruf steht in der Konsole: \(logs.texts)")
        XCTAssertFalse(registry.isListening, "nach dem Lauf keine Werkzeuge mehr")
    }

    func testRunEndClosesToolsAndAnswersOpenCalls() throws {
        let registry = ToolRegistry(directory: socketDir)
        let path = dir + "/Haengt.js"
        try """
        const tools = new AITools()
        tools.add({ name: "warte", run: () => new Promise(() => {}) })
        tools.open()
        """.write(toFile: path, atomically: true, encoding: .utf8)
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let engine = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), tools: AIToolsHost(registry: registry))
        let finished = expectation(description: "Lauf zu Ende")
        engine.run(path: path) { _ in finished.fulfill() }
        let client = Client(directory: socketDir)
        for _ in 0..<100 where !registry.isListening { Thread.sleep(forTimeInterval: 0.05) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { engine.stop() }
        let answer = client.request(1, "tools/call", ["name": "warte"])?["result"] as? [String: Any]
        XCTAssertEqual(answer?["isError"] as? Bool, true, "offener Aufruf endet mit Fehler, wenn das Script abbricht")
        wait(for: [finished], timeout: 10)
        XCTAssertFalse(registry.isListening)
    }

    func testClaudeConfigEntryKeepsOtherSettings() throws {
        let config = URL(fileURLWithPath: dir + "/Claude/claude_desktop_config.json")
        XCTAssertFalse(MCPSetup.claudeEntry(config: config).present)
        try FileManager.default.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #"{"mcpServers":{"andere":{"command":"/x"}},"preferences":{"a":true,"n":1.5}}"#.write(to: config, atomically: true, encoding: .utf8)
        try MCPSetup.addToClaude(config: config)
        XCTAssertEqual(MCPSetup.claudeEntry(config: config).present, true)
        XCTAssertEqual(MCPSetup.claudeEntry(config: config).current, true)
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: config)) as? [String: Any]
        let servers = root?["mcpServers"] as? [String: Any]
        XCTAssertNotNil(servers?["andere"])
        XCTAssertEqual((servers?["scriptx"] as? [String: Any])?["args"] as? [String], ["mcp"])
        XCTAssertEqual((root?["preferences"] as? [String: Any])?["a"] as? Bool, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: config.path + ".scriptx-backup"))
        try MCPSetup.removeFromClaude(config: config)
        XCTAssertFalse(MCPSetup.claudeEntry(config: config).present)
        XCTAssertTrue(MCPSetup.claudeCodeCommand.hasPrefix("claude mcp add --scope user scriptx -- "))
        XCTAssertTrue(MCPSetup.codexSnippet.hasPrefix("[mcp_servers.scriptx]\ncommand = \""))
    }
}

private final class ResultBox: @unchecked Sendable {
    var result: RunResult?
}

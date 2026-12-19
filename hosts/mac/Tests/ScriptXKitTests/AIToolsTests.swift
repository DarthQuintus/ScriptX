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
        try registry.add(id: "A", name: "Kcal", offer: ToolOffer(tools: [["name": "heute", "description": "Kalorien", "inputSchema": ["type": "object"]]])) { call in
            call.finish(text: "\(call.tool) \(call.arguments["x"] ?? "-")")
        }
        try registry.add(id: "B", name: "Zweites", offer: ToolOffer(tools: [["name": "heute", "description": "", "inputSchema": ["type": "object"]]])) { call in
            call.finish(text: "B")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: registry.socketPath))

        let client = Client(directory: socketDir)
        let initialize = client.request(1, "initialize", ["protocolVersion": "2025-03-26", "capabilities": [:], "clientInfo": ["name": "t"]])
        let result = initialize?["result"] as? [String: Any]
        XCTAssertEqual(result?["protocolVersion"] as? String, "2025-03-26")
        XCTAssertEqual(((result?["capabilities"] as? [String: Any])?["tools"] as? [String: Any])?["listChanged"] as? Bool, true)
        client.notify("notifications/initialized")
        XCTAssertNotNil(client.request(2, "ping")?["result"])
        XCTAssertEqual((client.request(3, "completion/complete")?["error"] as? [String: Any])?["code"] as? Int, -32601)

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

    /// Neue Protokollfassung (2026-07-28): ohne `initialize`, Änderungen über `subscriptions/listen`.
    func testModernProtocol() throws {
        let registry = ToolRegistry(directory: socketDir)
        try registry.add(id: "A", name: "Kcal", offer: ToolOffer(tools: [["name": "heute", "inputSchema": ["type": "object"], "outputSchema": ["type": "object"]]])) { call in
            call.finish(["content": [], "isError": false, "structuredContent": ["kcal": 5]])
        }
        defer { registry.remove(id: "A") }
        let client = Client(directory: socketDir)
        func meta(_ version: String = "2026-07-28") -> [String: Any] {
            ["_meta": ["io.modelcontextprotocol/protocolVersion": version, "io.modelcontextprotocol/clientCapabilities": [String: Any]()] as [String: Any]]
        }
        func code(_ answer: [String: Any]?) -> Int? { (answer?["error"] as? [String: Any])?["code"] as? Int }

        let discover = client.request(1, "server/discover", meta())?["result"] as? [String: Any]
        XCTAssertEqual(discover?["supportedVersions"] as? [String], ["2026-07-28"])
        XCTAssertEqual(discover?["resultType"] as? String, "complete")
        XCTAssertEqual(code(client.request(2, "server/discover")), -32602)
        let wrong = client.request(3, "tools/list", meta("1900-01-01"))
        XCTAssertEqual(code(wrong), -32022)
        XCTAssertEqual(((wrong?["error"] as? [String: Any])?["data"] as? [String: Any])?["supported"] as? [String], ["2026-07-28"])
        XCTAssertEqual(code(client.request(4, "ping", meta())), -32601)

        let list = client.request(5, "tools/list", meta())?["result"] as? [String: Any]
        XCTAssertEqual(list?["ttlMs"] as? Int, 0)
        XCTAssertEqual(list?["cacheScope"] as? String, "private")
        XCTAssertNotNil((list?["tools"] as? [[String: Any]])?.first?["outputSchema"])
        let call = client.request(6, "tools/call", meta().merging(["name": "heute"]) { $1 })?["result"] as? [String: Any]
        XCTAssertEqual((call?["structuredContent"] as? [String: Any])?["kcal"] as? Int, 5)
        XCTAssertEqual(call?["resultType"] as? String, "complete")

        // Eine Änderung vor dem Abo geht nicht verloren.
        func changes() -> [[String: Any]] { client.lock.withLock { client.lines.filter { $0["method"] as? String == "notifications/tools/list_changed" } } }
        registry.update(id: "A", offer: ToolOffer(tools: [["name": "morgen", "inputSchema": ["type": "object"]]]))
        client.server.checkForChanges()
        XCTAssertEqual(changes().count, 0)
        XCTAssertNil(client.request(7, "subscriptions/listen", meta().merging(["notifications": ["toolsListChanged": true]]) { $1 }, timeout: 0.1))
        XCTAssertEqual(client.lock.withLock { client.lines.last?["method"] as? String }, "notifications/subscriptions/acknowledged")
        client.server.checkForChanges()
        client.server.checkForChanges()
        XCTAssertEqual(changes().count, 1)
        let id = ((changes().first?["params"] as? [String: Any])?["_meta"] as? [String: Any])?["io.modelcontextprotocol/subscriptionId"] as? Int
        XCTAssertEqual(id, 7)

        // Abgemeldet: keine Meldung mehr, auch keine Antwort am Ende.
        client.server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":7}}"#)
        registry.update(id: "A", offer: ToolOffer(tools: []))
        client.server.checkForChanges()
        XCTAssertEqual(changes().count, 1)
        XCTAssertNil(client.request(8, "subscriptions/listen", meta(), timeout: 0.1))
        client.server.endSubscriptions()
        XCTAssertEqual(client.lock.withLock { client.lines.compactMap { $0["result"] == nil ? nil : $0["id"] as? Int }.suffix(1) }, [8])
        XCTAssertFalse(client.lock.withLock { client.lines.contains { $0["id"] as? Int == 7 } })
    }

    /// Ressourcen und Prompts eines echten Scripts, in der alten und der neuen Protokollfassung.
    func testResourcesAndPrompts() throws {
        let registry = ToolRegistry(directory: socketDir)
        let path = dir + "/Meine Notizen.js"
        try """
        const tools = new AITools()
        tools.addResource({ name: "notizen", title: "Notizen", mimeType: "text/markdown", read: () => "- Milch" })
        tools.addResource({ name: "kaputt", read: () => { throw new Error("geht nicht") } })
        tools.addPrompt({ name: "plan", description: "Plant", arguments: [{ name: "woche", required: true }], run: ({ woche }) => "Plane " + woche })
        tools.add({ name: "mehr", run: () => { tools.addPrompt({ name: "neu", run: () => "x" }); return "ok" } })
        tools.add({ name: "ende", run: () => { Timer.schedule(50, false, () => tools.close()); return "ok" } })
        tools.open()
        """.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let engine = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), tools: AIToolsHost(registry: registry), onLog: logs.add)
        let finished = expectation(description: "Lauf zu Ende")
        engine.run(path: path) { _ in finished.fulfill() }
        for _ in 0..<100 where !registry.isOpen(script: "Meine Notizen") { Thread.sleep(forTimeInterval: 0.05) }

        let modern: [String: Any] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": [String: Any]()]
        for meta in [nil, modern] {
            let client = Client(directory: socketDir)
            var id = 0
            func ask(_ method: String, _ params: [String: Any] = [:]) -> [String: Any] {
                id += 1
                return client.request(id, method, meta.map { params.merging(["_meta": $0]) { $1 } } ?? params) ?? [:]
            }
            func result(_ method: String, _ params: [String: Any] = [:]) -> [String: Any] { ask(method, params)["result"] as? [String: Any] ?? [:] }
            func code(_ method: String, _ params: [String: Any]) -> Int? { (ask(method, params)["error"] as? [String: Any])?["code"] as? Int }

            let start = meta == nil ? result("initialize", ["protocolVersion": "2025-11-25"]) : result("server/discover")
            XCTAssertEqual(Set((start["capabilities"] as? [String: Any] ?? [:]).keys), ["tools", "resources", "prompts"])
            let list = result("resources/list")
            let resources = list["resources"] as? [[String: Any]] ?? []
            XCTAssertEqual(resources.map { $0["uri"] as? String }, ["script://Meine%20Notizen/notizen", "script://Meine%20Notizen/kaputt"])
            XCTAssertEqual(resources[0]["title"] as? String, "Notizen")
            XCTAssertNil(resources[1]["title"])
            XCTAssertNil(resources[1]["mimeType"])
            XCTAssertEqual((result("resources/templates/list")["resourceTemplates"] as? [Any])?.count, 0)
            let read = result("resources/read", ["uri": "script://Meine%20Notizen/notizen"])
            XCTAssertEqual(read["contents"] as? [[String: String]], [["uri": "script://Meine%20Notizen/notizen", "mimeType": "text/markdown", "text": "- Milch"]])
            XCTAssertEqual(code("resources/read", ["uri": "script://x/y"]), meta == nil ? -32002 : -32602)
            XCTAssertEqual(code("resources/read", ["uri": "script://Meine%20Notizen/kaputt"]), -32603)

            let prompt = (result("prompts/list")["prompts"] as? [[String: Any]])?.first
            XCTAssertEqual((prompt?["arguments"] as? [[String: Any]])?.first?["required"] as? Bool, true)
            let got = result("prompts/get", ["name": "plan", "arguments": ["woche": "KW 52"]])
            XCTAssertEqual(((got["messages"] as? [[String: Any]])?.first?["content"] as? [String: Any])?["text"] as? String, "Plane KW 52")
            XCTAssertEqual(code("prompts/get", ["name": "plan"]), -32602)
            XCTAssertEqual(code("prompts/get", ["name": "fehlt"]), -32602)

            // Zwischenspeicher-Hinweise verlangt die neue Fassung bei Listen und Ressourcen, nicht bei Prompts.
            XCTAssertEqual(list["ttlMs"] as? Int, meta == nil ? nil : 0)
            XCTAssertEqual(read["cacheScope"] as? String, meta == nil ? nil : "private")
            XCTAssertEqual(got["resultType"] as? String, meta == nil ? nil : "complete")
            XCTAssertNil(got["ttlMs"])

            guard meta != nil else { continue }
            // Nur bestellte Listen melden: Der neue Prompt geht hinaus, die Ressourcen blieben gleich.
            _ = result("tools/list")
            _ = client.request(50, "subscriptions/listen", ["_meta": modern, "notifications": ["promptsListChanged": true, "resourcesListChanged": true]], timeout: 0.1)
            _ = result("tools/call", ["name": "mehr"])
            client.server.checkForChanges()
            XCTAssertEqual(client.lock.withLock { client.lines.compactMap { $0["method"] as? String } },
                           ["notifications/subscriptions/acknowledged", "notifications/prompts/list_changed"])
            _ = result("tools/call", ["name": "ende"])
        }
        wait(for: [finished], timeout: 10)
        XCTAssertTrue(logs.texts.contains { $0.contains("notizen") }, "Zugriff steht in der Konsole: \(logs.texts)")
    }

    /// Ressourcen auf Abruf: aus dem Katalog gelistet, beim Lesen startet die App; die Adressen zweier Scripts stören sich nicht.
    func testCatalogOffersResources() throws {
        let registry = ToolRegistry(directory: socketDir)
        let offer = ToolOffer(resources: [["name": "heute"]], prompts: [["name": "plan"]])
        let catalog = ToolCatalog(scripts: ["A/B", "Kcal"].map { .init(script: $0, name: $0, offer: offer) })
        try catalog.write(directory: socketDir)
        XCTAssertEqual(ToolCatalog.read(directory: socketDir).scripts.map { $0.offer.names(.prompt) }, [["plan"], ["plan"]])
        let client = Client(directory: socketDir)
        client.server = MCPServer(directory: socketDir, launchApp: {
            try? registry.setAppTools { call in
                call.finish(["contents": [["mimeType": "text/plain", "text": "\(call.kind) \(call.script ?? "-") \(call.tool)"]]])
            }
        }) { line in
            let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            client.lock.withLock { client.lines.append(obj ?? [:]) }
        }
        let list = (client.request(1, "resources/list")?["result"] as? [String: Any])?["resources"] as? [[String: Any]]
        XCTAssertEqual(list?.map { $0["uri"] as? String }, ["script://A%2FB/heute", "script://Kcal/heute"])
        let prompts = (client.request(2, "prompts/list")?["result"] as? [String: Any])?["prompts"] as? [[String: Any]]
        XCTAssertEqual(prompts?.map { $0["name"] as? String }, ["plan", "plan_2"])
        let read = client.request(3, "resources/read", ["uri": "script://Kcal/heute"])?["result"] as? [String: Any]
        XCTAssertEqual((read?["contents"] as? [[String: Any]])?.first?["text"] as? String, "resource Kcal heute")
        try registry.setAppTools(nil)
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
          returns: { type: "object", required: ["summe"] }, run: async ({ a, b }) => { calls++; return { summe: a + b } } })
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
        XCTAssertEqual((sum?["structuredContent"] as? [String: Any])?["summe"] as? Int, 5)
        XCTAssertNotNil(tools[0]["outputSchema"])
        XCTAssertNil(tools[1]["outputSchema"])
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

    private func toolNames(_ client: Client, _ id: Int) -> [String] {
        (((client.request(id, "tools/list")?["result"] as? [String: Any])?["tools"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
    }

    private func text(_ answer: [String: Any]?) -> String? {
        (((answer?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first)?["text"] as? String
    }

    func testNamesStayWithTheirScript() throws {
        let registry = ToolRegistry(directory: socketDir)
        let tool: [[String: Any]] = [["name": "heute"]]
        try registry.add(id: "1", script: "Mitte", name: "Mitte", offer: ToolOffer(tools: tool)) { $0.finish(text: "Mitte") }
        let client = Client(directory: socketDir)
        XCTAssertEqual(toolNames(client, 1), ["heute"])
        // Ein Script, das in der Reihenfolge davor liegt, nimmt den Namen nicht weg.
        try registry.add(id: "2", script: "Anfang", name: "Anfang", offer: ToolOffer(tools: tool)) { $0.finish(text: "Anfang") }
        XCTAssertEqual(Set(toolNames(client, 2)), ["heute", "heute_2"])
        XCTAssertEqual(text(client.request(3, "tools/call", ["name": "heute"])), "Mitte")
        // Auch nach seinem Ende zeigt der Name nicht auf das andere Script; nach einem Neustart ist er wieder da.
        registry.remove(id: "1")
        XCTAssertEqual(toolNames(client, 4), ["heute_2"])
        XCTAssertEqual((client.request(5, "tools/call", ["name": "heute"])?["result"] as? [String: Any])?["isError"] as? Bool, true)
        try registry.add(id: "3", script: "Mitte", name: "Mitte", offer: ToolOffer(tools: tool)) { $0.finish(text: "Mitte neu") }
        XCTAssertEqual(text(client.request(6, "tools/call", ["name": "heute"])), "Mitte neu")
        // Dasselbe Script zweimal: zwei Namen.
        try registry.add(id: "4", script: "Mitte", name: "Mitte", offer: ToolOffer(tools: tool)) { $0.finish(text: "zweiter Lauf") }
        XCTAssertEqual(Set(toolNames(client, 7)).count, 3)
        ["2", "3", "4"].forEach(registry.remove)
    }

    func testHintsProgressAndCancelEndToEnd() throws {
        let registry = ToolRegistry(directory: socketDir)
        let path = dir + "/Lang.js"
        try """
        const tools = new AITools()
        tools.add({ name: "lesen", readOnly: true, run: (a, call) => { call.progress(0.5, "Hälfte"); return "fertig" } })
        tools.add({ name: "lang", destructive: true, run: (a, call) => new Promise((r) => call.onCancel(() => { console.log("abgebrochen"); r(); tools.close() })) })
        tools.open()
        """.write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        let engine = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), tools: AIToolsHost(registry: registry), onLog: logs.add)
        let finished = expectation(description: "Lauf zu Ende")
        engine.run(path: path) { _ in finished.fulfill() }
        for _ in 0..<100 where !registry.isOpen(script: "Lang") { Thread.sleep(forTimeInterval: 0.05) }
        let client = Client(directory: socketDir)
        let tools = ((client.request(1, "tools/list")?["result"] as? [String: Any])?["tools"] as? [[String: Any]]) ?? []
        XCTAssertEqual((tools.first?["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool, true)
        XCTAssertEqual((tools.last?["annotations"] as? [String: Any])?["destructiveHint"] as? Bool, true)

        XCTAssertEqual(text(client.request(2, "tools/call", ["name": "lesen", "_meta": ["progressToken": "p1"]])), "fertig")
        let progress = client.lock.withLock { client.lines.first { $0["method"] as? String == "notifications/progress" } }?["params"] as? [String: Any]
        XCTAssertEqual(progress?["progressToken"] as? String, "p1")
        XCTAssertEqual(progress?["progress"] as? Double, 0.5)
        XCTAssertEqual(progress?["message"] as? String, "Hälfte")

        client.server.handle(line: #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"lang"}}"#)
        Thread.sleep(forTimeInterval: 0.2)
        client.server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":3}}"#)
        wait(for: [finished], timeout: 10)
        client.server.waitForOpenRequests()
        XCTAssertTrue(logs.consoleTexts.contains("abgebrochen"), "\(logs.texts)")
        XCTAssertFalse(client.lock.withLock { client.lines.contains { $0["id"] as? Int == 3 } }, "auf Abgebrochenes keine Antwort")
    }

    func testProgressExtendsWaiting() {
        let call = ToolCall(tool: "t", arguments: [:])
        for i in 1...4 { DispatchQueue.global().asyncAfter(deadline: .now() + Double(i) * 0.2) { call.progress(Double(i) / 10) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { call.finish(text: "da") }
        XCTAssertNotNil(call.wait(seconds: 0.5))
        XCTAssertNil(ToolCall(tool: "t", arguments: [:]).wait(seconds: 0.1))
    }

    /// Eingebaute Werkzeuge und Scripts auf Abruf stehen in der Liste, auch wenn ScriptX nicht läuft; ein Aufruf startet es.
    func testCatalogStartsAppOnDemand() throws {
        let registry = ToolRegistry(directory: socketDir)
        let client = Client(directory: socketDir)
        XCTAssertEqual(toolNames(client, 1), [])
        try ToolCatalog(builtin: [.read], scripts: [.init(script: "Kcal", name: "Kcal", offer: ToolOffer(tools: [["name": "heute"], ["name": "scriptx_read_script"]]))])
            .write(directory: socketDir)
        let launches = LogCollector()
        client.server = MCPServer(directory: socketDir, launchApp: {
            launches.add(LogEntry(level: .log, text: "start"))
            try? registry.setAppTools { call in call.finish(text: "\(call.script ?? "App"): \(call.tool)") }
        }) { line in
            let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            client.lock.withLock { client.lines.append(obj ?? [:]) }
        }
        // Ein Script kann kein eingebautes Werkzeug verdrängen; ausgeschaltete Gruppen fehlen.
        XCTAssertEqual(toolNames(client, 2), ["scriptx_list_scripts", "scriptx_read_script", "scriptx_api_reference", "heute", "scriptx_read_script_2"])
        XCTAssertEqual(text(client.request(3, "tools/call", ["name": "heute"])), "Kcal: heute")
        XCTAssertEqual(text(client.request(4, "tools/call", ["name": "scriptx_list_scripts"])), "App: scriptx_list_scripts")
        XCTAssertEqual(launches.texts, ["start"], "läuft die App schon, wird sie nicht noch einmal gestartet")
        // Läuft das Script, geht der Aufruf direkt dorthin – unter demselben Namen.
        try registry.add(id: "1", script: "Kcal", name: "Kcal", offer: ToolOffer(tools: [["name": "heute"]])) { $0.finish(text: "direkt") }
        _ = client.server.refresh()
        XCTAssertEqual(text(client.request(5, "tools/call", ["name": "heute"])), "direkt")
        // Endet es unbemerkt, startet derselbe Aufruf es wieder.
        registry.remove(id: "1")
        XCTAssertEqual(text(client.request(6, "tools/call", ["name": "heute"])), "Kcal: heute")
        try registry.setAppTools(nil)
        XCTAssertFalse(registry.isListening)
        try ToolCatalog().write(directory: socketDir)
        XCTAssertEqual(toolNames(client, 7), [])
    }

    func testRunForToolsConfig() throws {
        let path = dir + "/Config.js"
        try "console.log(config.runsForTools, config.runsInApp)".write(toFile: path, atomically: true, encoding: .utf8)
        let logs = LogCollector()
        let roots = ScriptXRoots(icloud: dir, local: dir + "/_l", cache: dir + "/_c", temp: dir + "/_t")
        var options = RunOptions()
        options.forTools = true
        _ = try ScriptEngine(roots: roots, secrets: MemorySecretStore(), onLog: logs.add).runAndWait(path: path, options: options)
        XCTAssertEqual(logs.consoleTexts, ["true false"])
    }

    func testLineDiff() {
        let old = (1...20).map { "Zeile \($0)" }
        var new = old
        new[9] = "neu"
        let d = LineDiff(from: old.joined(separator: "\n"), to: new.joined(separator: "\n"), context: 1)
        XCTAssertEqual([d.added, d.removed], [1, 1])
        XCTAssertEqual(d.lines.map(\.kind), [.skipped, .same, .removed, .added, .same, .skipped])
        XCTAssertEqual(d.lines.map(\.number), [8, 9, 10, 10, 11, 9])
        XCTAssertEqual(LineDiff(from: "", to: "a\nb").lines.map(\.kind), [.added, .added])
        // Unsichtbares, das den Leser täuschen könnte, wird sichtbar.
        XCTAssertEqual(LineDiff(from: "", to: "a\u{202E}b").lines.first?.text, "a⟨U+202E⟩b")
    }

    func testAPIReference() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../..").standardized
        let api = APIReference(types: try String(contentsOf: root.appendingPathComponent("types/scriptable.d.ts"), encoding: .utf8), guide: "Anleitung")
        XCTAssertTrue(api.lookup(nil).contains("ListWidget, "))
        XCTAssertTrue(api.lookup("new Alert()").hasPrefix("declare class Alert {"))
        XCTAssertTrue(api.lookup("ListWidget.addText").contains("addText("))
        XCTAssertFalse(api.lookup("ListWidget.addText").contains("addSpacer"))
        XCTAssertTrue(api.lookup("importModule").contains("declare function importModule"))
        XCTAssertTrue(api.lookup("ScriptX").hasSuffix("Anleitung"))
        XCTAssertFalse(api.lookup("gibtesnicht").contains("declare"))
        // Zu den eigenen Klassen von ScriptX gehört der Abschnitt der Anleitung, zu den übrigen nicht.
        let guide = try String(contentsOf: root.appendingPathComponent("docs/scripting.md"), encoding: .utf8)
        let full = APIReference(types: try String(contentsOf: root.appendingPathComponent("types/scriptable.d.ts"), encoding: .utf8), guide: guide)
        XCTAssertTrue(full.lookup("AITools").hasPrefix("declare class AITools {"))
        XCTAssertTrue(full.lookup("AITools").contains("## 3. Offer tools"))
        XCTAssertFalse(full.lookup("AITools").contains("## 2. Ask an AI"))
        XCTAssertTrue(full.lookup("AI").contains("## 2. Ask an AI"))
        XCTAssertTrue(full.lookup("MCPClient").contains("## 4. Use tools of other MCP servers"))
        XCTAssertFalse(full.lookup("ListWidget").contains("## "))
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

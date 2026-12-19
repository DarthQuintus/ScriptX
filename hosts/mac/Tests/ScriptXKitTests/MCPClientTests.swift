import XCTest
@testable import ScriptXKit

/// MCPClient: Scripts nutzen fremde MCP-Server. Der Server ist ein kleines Shell-Script, nichts geht ins Netz oder in den Schlüsselbund.
final class MCPClientTests: XCTestCase {
    private var dir: String!
    private let secrets = MemorySecretStore()

    private static let server = """
    #!/bin/sh
    echo "$$" >> "$PIDS"
    echo "Start, kein JSON"
    while IFS= read -r line; do
      id=$(printf '%s' "$line" | sed -nE 's/.*"id":([0-9]+).*/\\1/p')
      case "$line" in
        *'"initialize"'*) echo '{"jsonrpc":"2.0","id":99,"method":"ping"}'
          echo "{\\"jsonrpc\\":\\"2.0\\",\\"id\\":$id,\\"result\\":{\\"protocolVersion\\":\\"${VERSION:-2025-06-18}\\",\\"capabilities\\":{}}}" ;;
        *'"cursor":"2"'*) echo "{\\"jsonrpc\\":\\"2.0\\",\\"id\\":$id,\\"result\\":{\\"tools\\":[{\\"name\\":\\"zwei\\"}]}}" ;;
        *tools*list*) echo "{\\"jsonrpc\\":\\"2.0\\",\\"id\\":$id,\\"result\\":{\\"tools\\":[{\\"name\\":\\"eins\\",\\"annotations\\":{\\"readOnlyHint\\":true}}],\\"nextCursor\\":\\"2\\"}}" ;;
        *'"haengt"'*) : ;;
        *'"stirbt"'*) echo "kein Speicher" >&2; exit 3 ;;
        *'"fehler"'*) echo "{\\"jsonrpc\\":\\"2.0\\",\\"id\\":$id,\\"error\\":{\\"code\\":-32602,\\"message\\":\\"falsch\\"}}" ;;
        *tools*call*) echo "{\\"jsonrpc\\":\\"2.0\\",\\"id\\":$id,\\"result\\":{\\"content\\":[{\\"type\\":\\"text\\",\\"text\\":\\"$TOKEN $1\\"}]}}" ;;
      esac
    done
    """

    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "scriptx mcp-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try Self.server.write(toFile: dir + "/server.sh", atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir + "/server.sh")
        try secrets.set("test/TOKEN", "geheim")
        try secrets.set("test/PIDS", dir + "/pids")
    }

    override func tearDownWithError() throws {
        MCPPermission.ask = nil
        try? FileManager.default.removeItem(atPath: dir)
    }

    private func config(_ variables: [String] = ["TOKEN", "PIDS"]) -> MCPServerConfig {
        MCPServerConfig(name: "test", command: "'\(dir!)/server.sh' \"a b\"", variables: variables)
    }

    private func run(_ source: String, config: MCPServerConfig? = nil) throws -> (RunResult, LogBoxLines) {
        let root = dir + "/root"
        let roots = ScriptXRoots(icloud: root, local: dir + "/local", cache: dir + "/cache", temp: dir + "/temp")
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        try source.write(toFile: root + "/Probe.js", atomically: true, encoding: .utf8)
        let logs = LogBoxLines()
        let used = config ?? self.config()
        let engine = try ScriptEngine(roots: roots, secrets: MemorySecretStore(),
                                      mcp: MCPClientHost(servers: { [used] }, secrets: secrets, folder: dir + "/lauf"), onLog: logs.add)
        return (engine.runAndWait(path: root + "/Probe.js", timeout: 30), logs)
    }

    final class LogBoxLines: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [LogEntry] = []
        func add(_ e: LogEntry) { lock.withLock { entries.append(e) } }
        var console: [String] { lock.withLock { entries.filter { $0.level != .network }.map(\.text) } }
        var network: [String] { lock.withLock { entries.filter { $0.level == .network }.map(\.text) } }
    }

    private var pids: [Int32] {
        ((try? String(contentsOfFile: dir + "/pids", encoding: .utf8)) ?? "").split(separator: "\n").compactMap { Int32($0) }
    }

    private func waitUntilGone(_ pid: Int32, _ seconds: Double = 6) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if kill(pid, 0) != 0 { return true }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return false
    }

    func testScriptUsesServer() throws {
        let (result, logs) = try run("""
        console.log((await MCPClient.servers()).join())
        const c = new MCPClient("test")
        const [tools, r] = await Promise.all([c.listTools(), c.callTool("echo", { a: 1 })])
        console.log(tools.map((t) => t.name + ":" + t.readOnly).join())
        console.log(r.text)
        try { await c.callTool("fehler") } catch (e) { console.log(e.code, e.message) }
        try { await new MCPClient("fremd").listTools() } catch (e) { console.log(e.code) }
        """)
        XCTAssertTrue(result.ok, result.errorMessage ?? "")
        XCTAssertEqual(logs.console.count, 5)
        XCTAssertEqual(Array(logs.console.prefix(3)), ["test", "eins:true,zwei:null", "geheim a b"])
        XCTAssertTrue(logs.console[3].hasPrefix("host_error") && logs.console[3].hasSuffix("falsch"), logs.console[3])
        XCTAssertEqual(logs.console[4], "not_found")
        XCTAssertTrue(logs.network.contains { $0.hasPrefix("MCP test: echo · ") }, "\(logs.network)")
        XCTAssertFalse(logs.network.joined().contains("geheim"))
        // Gleichzeitige Aufrufe teilen sich einen Server; er endet mit dem Lauf.
        XCTAssertEqual(pids.count, 1)
        XCTAssertTrue(waitUntilGone(pids[0]))
    }

    func testServerDiesAndRestarts() throws {
        let (_, logs) = try run("""
        const c = new MCPClient("test")
        try { await c.callTool("stirbt") } catch (e) { console.log(e.code, e.message) }
        console.log((await c.callTool("echo")).text)
        c.close()
        console.log((await c.callTool("echo")).text)
        """)
        XCTAssertEqual(logs.console.count, 3)
        XCTAssertTrue(logs.console[0].hasPrefix("host_error") && logs.console[0].hasSuffix("kein Speicher"), logs.console[0])
        XCTAssertEqual(Array(logs.console.suffix(2)), ["geheim a b", "geheim a b"])
        XCTAssertEqual(pids.count, 3)
    }

    func testStopEndsServer() throws {
        let host = MCPClientHost(servers: { [config = config()] in [config] }, secrets: secrets, folder: dir + "/lauf")
        host.startRun(script: "Probe")
        let ended = expectation(description: "Aufruf endet")
        host.call("mcp.callTool", ["server": "test", "tool": "haengt"]) { result in
            if case .failure(let e as WireError) = result { XCTAssertEqual(e.code, "cancelled") } else { XCTFail("\(result)") }
            ended.fulfill()
        }
        let end = Date().addingTimeInterval(5)
        while pids.isEmpty, Date() < end { Thread.sleep(forTimeInterval: 0.02) }
        Thread.sleep(forTimeInterval: 0.3)
        host.endRun()
        wait(for: [ended], timeout: 5)
        XCTAssertTrue(waitUntilGone(try XCTUnwrap(pids.first)))
    }

    func testPermission() throws {
        let asked = LogBoxLines()
        MCPPermission.ask = { script, server, command, done in
            asked.add(LogEntry(level: .log, text: "\(script) \(server) \(command.hasSuffix("\"a b\""))"))
            done(false)
        }
        let (_, logs) = try run("""
        try { await new MCPClient("test").listTools() } catch (e) { console.log(e.code) }
        """)
        XCTAssertEqual(logs.console, ["cancelled"])
        XCTAssertEqual(asked.console, ["Probe test true"])
        XCTAssertTrue(pids.isEmpty, "Ohne Zustimmung darf der Server nicht starten")
    }

    /// Endet der Lauf, während die Rückfrage offen ist, startet auch eine späte Zustimmung nichts mehr.
    func testLatePermissionStartsNothing() throws {
        let box = AnswerBox()
        MCPPermission.ask = { _, _, _, done in box.set(done) }
        let host = MCPClientHost(servers: { [config = config()] in [config] }, secrets: secrets, folder: dir + "/lauf")
        host.startRun(script: "Probe")
        let ended = expectation(description: "Aufruf endet")
        host.call("mcp.listTools", ["server": "test"]) { _ in ended.fulfill() }
        let end = Date().addingTimeInterval(5)
        while box.value == nil, Date() < end { Thread.sleep(forTimeInterval: 0.02) }
        host.endRun()
        box.value?(true)
        wait(for: [ended], timeout: 5)
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertTrue(pids.isEmpty)
    }

    private final class AnswerBox: @unchecked Sendable {
        private let lock = NSLock()
        private var done: (@Sendable (Bool) -> Void)?
        var value: (@Sendable (Bool) -> Void)? { lock.withLock { done } }
        func set(_ d: @escaping @Sendable (Bool) -> Void) { lock.withLock { done = d } }
    }

    func testStartProblems() throws {
        let source = "try { await new MCPClient('test').listTools() } catch (e) { console.log(e.code, e.message) }"
        let missing = try run(source, config: MCPServerConfig(name: "test", command: "gibt-es-nicht-xyz")).1.console
        XCTAssertTrue(missing.first?.contains("gibt-es-nicht-xyz") == true, "\(missing)")
        let noValue = try run(source, config: config(["TOKEN", "PIDS", "FEHLT"])).1.console
        XCTAssertTrue(noValue.first?.contains("FEHLT") == true, "\(noValue)")
        try secrets.set("test/VERSION", "1999-01-01")
        let version = try run(source, config: config(["TOKEN", "PIDS", "VERSION"])).1.console
        XCTAssertTrue(version.first?.contains("1999-01-01") == true, "\(version)")
    }

    func testCommandLineAndEnvironment() throws {
        XCTAssertEqual(MCPServerConfig.split(#"npx -y "@a/b c" 'x $HOME' d\ e "" "#), ["npx", "-y", "@a/b c", "x $HOME", "d e", ""])
        XCTAssertNil(MCPServerConfig.split("npx \"offen"))
        XCTAssertNil(MCPServerConfig.locate("./relativ"))
        XCTAssertEqual(MCPServerConfig.locate("sh"), "/bin/sh")
        let env = MCPServerConfig.environment(program: "/x/bin/node", values: ["TOKEN": "t"], ["HOME": "/h", "ANTHROPIC_API_KEY": "k"])
        XCTAssertNil(env["ANTHROPIC_API_KEY"])
        XCTAssertEqual(env["TOKEN"], "t")
        XCTAssertTrue(env["PATH"]!.hasPrefix("/x/bin:"))
    }

    func testChecksInput() {
        XCTAssertNoThrow(try MCPServers.check(MCPServerConfig(name: "GitHub 2", command: "npx x", variables: ["A_B"])))
        XCTAssertThrowsError(try MCPServers.check(MCPServerConfig(name: "a/b", command: "npx")))
        XCTAssertThrowsError(try MCPServers.check(MCPServerConfig(name: "a", command: "  ")))
        XCTAssertThrowsError(try MCPServers.check(MCPServerConfig(name: "a", command: "x", variables: ["A B"])))
    }
}

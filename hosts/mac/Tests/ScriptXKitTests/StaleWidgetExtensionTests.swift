import XCTest
@testable import ScriptXKit

/// Veraltete Widget-Erweiterung nach einem Update – mit einem eigenen kleinen Programm, nie mit der echten Erweiterung.
final class StaleWidgetExtensionTests: XCTestCase {
    private var dir: URL!
    private var process: Process?

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("scriptx-stale-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let process, process.isRunning { process.terminate() }
        try? FileManager.default.removeItem(at: dir)
    }

    private func run(_ path: String, _ arguments: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0, path)
    }

    /// Wie beim Installieren: alte Datei weg, neue hin.
    private func install(_ program: URL, seconds: Int) throws {
        let source = dir.appendingPathComponent("main.c")
        try Data("#include <unistd.h>\nint main(void) { sleep(\(seconds)); return 0; }\n".utf8).write(to: source)
        try? FileManager.default.removeItem(at: program)
        try run("/usr/bin/xcrun", ["clang", "-o", program.path, source.path])
        try run("/usr/bin/codesign", ["--force", "--sign", "-", program.path])
    }

    func testOnlyEndsReplacedProgram() throws {
        let name = "sxstale" + String(UInt32.random(in: 0 ... .max), radix: 16)
        let program = dir.appendingPathComponent(name)
        try install(program, seconds: 60)
        let p = Process()
        p.executableURL = program
        try p.run()
        process = p
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(StaleWidgetExtension.processes(named: name), [p.processIdentifier])
        XCTAssertFalse(StaleWidgetExtension.terminate(named: name), "aktuelles Programm läuft weiter")
        XCTAssertTrue(p.isRunning)

        try install(program, seconds: 61)
        XCTAssertTrue(StaleWidgetExtension.terminate(named: name), "ersetztes Programm wird beendet")
        p.waitUntilExit()
        XCTAssertEqual(p.terminationReason, .uncaughtSignal)
        XCTAssertFalse(StaleWidgetExtension.terminate(named: name), "nichts mehr zu tun")
    }
}

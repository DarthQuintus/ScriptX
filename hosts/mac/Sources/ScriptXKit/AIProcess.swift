import Foundation

/// Was ein Anbieter aus einer Ausgabezeile seines Programms liest.
enum AIStreamEvent {
    case text(String)
    case finished(AIResult)
}

/// Liest die Ausgabe (eine JSON-Zeile je Ereignis) eines KI-Programms.
protocol AIStreamParser {
    mutating func line(_ data: Data) -> AIStreamEvent?
    /// Das Programm hat sich beendet, ohne ein Ergebnis zu melden.
    mutating func ended(status: Int32, errorOutput: String) -> AIResult
}

/// Ein laufendes KI-Programm (Claude Code, Codex): schreibt die Anfrage in die Standardeingabe,
/// liest die Ausgabe zeilenweise und beendet das Programm beim Abbrechen.
final class AIProcessTask: AITask, @unchecked Sendable {
    private let lock = NSLock()
    private var done: (@Sendable (AIResult) -> Void)?
    private var process: Process?
    /// Läuft genau einmal nach dem Ergebnis (z. B. Bilddateien löschen).
    private var cleanup: (@Sendable () -> Void)?

    init(done: @escaping @Sendable (AIResult) -> Void, cleanup: (@Sendable () -> Void)? = nil) {
        self.done = done
        self.cleanup = cleanup
    }

    func start<P: AIStreamParser>(_ p: Process, input: Data, parser: P, onText: @escaping @Sendable (String) -> Void) {
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = stderr
        // Beendet sich das Programm früh, soll das Schreiben fehlschlagen statt ScriptX mit SIGPIPE zu beenden.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let started = lock.withLock { () -> Error? in
            guard done != nil else { return WireError("cancelled", "Abgebrochen") }
            do { try p.run() } catch { return error }
            process = p
            return nil
        }
        if let started {
            finish(.failure(started))
            return
        }
        let errorText = LockedText()
        let queue = DispatchQueue.global(qos: .userInitiated)
        queue.async {
            try? stdin.fileHandleForWriting.write(contentsOf: input)
            try? stdin.fileHandleForWriting.close()
        }
        queue.async { errorText.set(String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)) }
        let box = UncheckedBox(value: p)
        queue.async { [self] in
            var parser = parser
            var buffer = Data()
            func handle(_ line: Data) {
                switch parser.line(line) {
                case .text(let t): if isOpen { onText(t) }
                case .finished(let result):
                    finish(result)
                    // Nach dem Ergebnis kommt nichts Nötiges mehr; bei einem Abbruch (API-Schlüssel, Werkzeug) sofort stoppen.
                    if case .failure = result { kill() }
                case nil: break
                }
            }
            while true {
                let chunk = stdout.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let nl = buffer.firstIndex(of: 0x0A) {
                    handle(buffer.subdata(in: buffer.startIndex..<nl))
                    buffer.removeSubrange(buffer.startIndex...nl)
                }
            }
            if !buffer.isEmpty { handle(buffer) }
            box.value.waitUntilExit()
            // stderr ist evtl. noch nicht ganz gelesen; kurz warten
            for _ in 0..<20 where !errorText.isSet { usleep(10_000) }
            let detail = String(errorText.value.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))
            finish(parser.ended(status: box.value.terminationStatus, errorOutput: detail))
        }
    }

    private var isOpen: Bool { lock.withLock { done != nil } }

    /// Meldet das Ergebnis; nur das erste zählt.
    func finish(_ result: AIResult) {
        let (d, c) = lock.withLock { () -> ((@Sendable (AIResult) -> Void)?, (@Sendable () -> Void)?) in
            defer { done = nil; cleanup = nil }
            return (done, cleanup)
        }
        c?()
        d?(result)
    }

    func abort(_ error: Error) {
        guard isOpen else { return }
        finish(.failure(error))
        kill()
    }

    func cancel() { abort(WireError("cancelled", "Abgebrochen")) }

    private func kill() {
        guard let p = lock.withLock({ process }), p.isRunning else { return }
        p.interrupt()
        let box = UncheckedBox(value: p)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if box.value.isRunning { box.value.terminate() } }
    }
}

private final class LockedText: @unchecked Sendable {
    private let lock = NSLock()
    private var text: String?
    var value: String { lock.withLock { text ?? "" } }
    var isSet: Bool { lock.withLock { text != nil } }
    func set(_ t: String) { lock.withLock { text = t } }
}

/// Startet ein Hilfsprogramm kurz (Anmeldestand) und liefert Ausgabe und Rückgabewert; hängt es, nach `timeout` beenden.
func runBriefly(_ p: Process, timeout: TimeInterval = 20) -> (output: Data, error: Data, status: Int32)? {
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    p.standardInput = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    let box = UncheckedBox(value: p)
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if box.value.isRunning { box.value.terminate() } }
    let errData = LockedData()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().async {
        errData.set(err.fileHandleForReading.readDataToEndOfFile())
        group.leave()
    }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    group.wait()
    p.waitUntilExit()
    return (data, errData.value, p.terminationStatus)
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    var value: Data { lock.withLock { data } }
    func set(_ d: Data) { lock.withLock { data = d } }
}

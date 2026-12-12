import Foundation

/// Claude über das Abo: startet das unveränderte Claude Code (`claude -p`) des Nutzers.
///
/// - Ohne Werkzeuge, MCP-Server und Einstellungen, in einem eigenen leeren Ordner: Claude sieht nur die Anfrage.
/// - Die Umgebung enthält keine API-Schlüssel; meldet Claude Code trotzdem einen, bricht die Anfrage ab, bevor sie etwas kostet.
final class ClaudeCodeProvider: AIProvider {
    let id = "claude"
    let name = "Claude"
    static let timeout: TimeInterval = 600

    /// Fester Pfad (Tests); sonst wird an den üblichen Orten gesucht.
    private let fixedPath: String?
    private let folder: String

    init(path: String? = nil, folder: String? = nil) {
        fixedPath = path
        self.folder = folder ?? NSHomeDirectory() + "/Library/Application Support/ScriptX/AI"
    }

    /// Übliche Orte: Installer von Anthropic, Homebrew (Apple-Chip, Intel)
    static let locations = ["~/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]

    private var executable: String? {
        let candidates = fixedPath.map { [$0] } ?? Self.locations.map { NSString(string: $0).expandingTildeInPath }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var setup: AIProviderSetup {
        AIProviderSetup(
            program: "Claude Code",
            subscription: String(localized: "Claude Pro oder Max", bundle: .module),
            vendor: "Anthropic",
            installCommand: "curl -fsSL https://claude.ai/install.sh | bash",
            loginCommand: "claude",
            loginHint: String(localized: "Beim ersten Start fragt Claude Code nach der Anmeldung: das Claude-Konto mit Abo wählen, nicht die Anmeldung über die API (Console). Ist Claude Code schon anders angemeldet, in Claude Code „/login“ eingeben.", bundle: .module),
            locations: Self.locations,
            guide: URL(string: "https://code.claude.com/docs/en/setup")!)
    }

    /// Nur das Nötigste weitergeben – so kommt kein ANTHROPIC_API_KEY o. Ä. zum Zug.
    static func environment(_ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG"].contains($0.key) }
        env["HOME"] = env["HOME"] ?? NSHomeDirectory()
        env["USER"] = env["USER"] ?? NSUserName()
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        return env
    }

    private func process(_ path: String, _ arguments: [String]) -> Process {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.environment = Self.environment()
        p.currentDirectoryURL = URL(fileURLWithPath: folder)
        return p
    }

    // MARK: Zustand

    func status() -> AIProviderStatus {
        var status = AIProviderStatus(id: id, name: "Claude")
        guard let path = executable else {
            status.fail(.notInstalled, "Claude Code ist nicht installiert.")
            return status
        }
        status.location = path
        let p = process(path, ["auth", "status"])
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else {
            status.fail(.broken, "Claude Code lässt sich nicht starten.")
            return status
        }
        // Hängt Claude Code, nicht ewig warten
        let box = UncheckedBox(value: p)
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if box.value.isRunning { box.value.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if (info["loggedIn"] as? Bool) != true {
            status.fail(.notLoggedIn, "Claude Code ist nicht angemeldet. Im Terminal „claude“ starten und mit dem Claude-Abo anmelden.")
        } else if (info["authMethod"] as? String) != "claude.ai" {
            status.fail(.wrongLogin, "Claude Code ist nicht mit einem Claude-Abo angemeldet.")
        } else {
            status.plan = info["subscriptionType"] as? String
        }
        return status
    }

    // MARK: Anfrage

    static func arguments(_ r: AIRequest) -> [String] {
        var a = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                 "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands",
                 "--system-prompt", r.instructions ?? "Antworte auf Deutsch."]
        if let model = r.model { a += ["--model=\(model)"] }
        if let session = r.session { a += ["--resume=\(session)"] }
        return a
    }

    /// Die Anfrage als eine Zeile für die Standardeingabe.
    static func input(_ r: AIRequest) -> Data {
        var content: [[String: Any]] = r.images.map {
            ["type": "image", "source": ["type": "base64", "media_type": $0.mediaType, "data": $0.data]]
        }
        content.append(["type": "text", "text": r.prompt])
        let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": content]]
        var data = (try? JSONSerialization.data(withJSONObject: message)) ?? Data()
        data.append(0x0A)
        return data
    }

    func ask(_ request: AIRequest, onText: @escaping @Sendable (String) -> Void,
             done: @escaping @Sendable (AIResult) -> Void) -> AITask {
        let task = ClaudeTask(done: done)
        let status = status()
        guard status.reason == nil, let path = executable else {
            task.finish(.failure(WireError("login_required", status.reason ?? "Claude Code fehlt.")))
            return task
        }
        task.start(process(path, Self.arguments(request)), input: Self.input(request), onText: onText)
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.timeout) { [weak task] in
            task?.abort(WireError("host_error", "Claude hat nach \(Int(Self.timeout / 60)) Minuten nicht geantwortet."))
        }
        return task
    }
}

/// Wertet die Ausgabezeilen (stream-json) von Claude Code aus.
struct ClaudeStreamParser {
    enum Event {
        case text(String)
        case finished(AIResult)
    }

    private var limits: [String: Any]?
    private var model: String?
    private var session: String?
    private var limitReached = false
    private var authFailed = false

    mutating func line(_ data: Data) -> Event? {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let type = o["type"] as? String else { return nil }
        switch type {
        case "system" where o["subtype"] as? String == "init":
            model = o["model"] as? String
            session = o["session_id"] as? String
            let source = o["apiKeySource"] as? String ?? "none"
            if source != "none" {
                return .finished(.failure(WireError("login_required", "Claude Code will über einen API-Schlüssel abrechnen (\(source)). Anfrage abgebrochen.")))
            }
        case "stream_event":
            if let e = o["event"] as? [String: Any], let d = e["delta"] as? [String: Any],
               d["type"] as? String == "text_delta", let t = d["text"] as? String { return .text(t) }
        case "assistant":
            switch o["error"] as? String {
            case "rate_limit", "billing_error": limitReached = true
            case "authentication_failed", "oauth_org_not_allowed": authFailed = true
            default: break
            }
        case "rate_limit_event":
            if let info = o["rate_limit_info"] as? [String: Any] {
                if info["status"] as? String == "rejected" { limitReached = true }
                if let w = info["unifiedWindows"] as? [String: Any] {
                    limits = ["fiveHour": Self.window(w["five_hour"]), "sevenDay": Self.window(w["seven_day"])]
                }
            }
        case "result":
            return .finished(result(o))
        default: break
        }
        return nil
    }

    private func result(_ o: [String: Any]) -> AIResult {
        let text = o["result"] as? String ?? ""
        if o["stop_reason"] as? String == "refusal" {
            return .failure(WireError("refused", "Claude hat die Anfrage abgelehnt."))
        }
        if o["is_error"] as? Bool == true || o["subtype"] as? String != "success" {
            if authFailed { return .failure(WireError("login_required", "Die Anmeldung bei Claude ist abgelaufen. Im Terminal „claude“ starten und neu anmelden.")) }
            if limitReached { return .failure(WireError("limit_reached", "Dein Claude-Kontingent ist aufgebraucht. \(text)")) }
            let errors = (o["errors"] as? [String])?.joined(separator: " ") ?? ""
            let detail = [text, errors].first { !$0.isEmpty } ?? "unbekannter Fehler"
            return .failure(WireError("host_error", "Claude meldet: \(detail)"))
        }
        return .success([
            "text": text,
            "session": o["session_id"] as? String ?? session ?? NSNull(),
            "model": model ?? NSNull(),
            "limits": limits ?? NSNull(),
        ] as [String: Any])
    }

    private static func window(_ raw: Any?) -> Any {
        guard let w = raw as? [String: Any], let used = w["utilization"] as? NSNumber else { return NSNull() }
        let reset = (w["resetsAt"] as? NSNumber).map { $0.doubleValue * 1000 as Any } ?? NSNull()
        return ["used": used, "resetsAt": reset] as [String: Any]
    }
}

/// Ein laufendes `claude -p`.
private final class ClaudeTask: AITask, @unchecked Sendable {
    private let lock = NSLock()
    private var done: (@Sendable (AIResult) -> Void)?
    private var process: Process?

    init(done: @escaping @Sendable (AIResult) -> Void) {
        self.done = done
    }

    func start(_ p: Process, input: Data, onText: @escaping @Sendable (String) -> Void) {
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = stderr
        // Beendet sich Claude früh, soll das Schreiben fehlschlagen statt ScriptX mit SIGPIPE zu beenden.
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
            var parser = ClaudeStreamParser()
            var buffer = Data()
            func handle(_ line: Data) {
                switch parser.line(line) {
                case .text(let t): if isOpen { onText(t) }
                case .finished(let result):
                    finish(result)
                    // Nach dem Ergebnis kommt nichts mehr; bei einem Abbruch (API-Schlüssel) sofort stoppen.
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
            let detail = errorText.value.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300)
            finish(.failure(WireError("host_error", "Claude Code wurde unerwartet beendet (Code \(box.value.terminationStatus)). \(detail)")))
        }
    }

    private var isOpen: Bool { lock.withLock { done != nil } }

    /// Meldet das Ergebnis; nur das erste zählt.
    func finish(_ result: AIResult) {
        let d = lock.withLock { () -> (@Sendable (AIResult) -> Void)? in
            defer { done = nil }
            return done
        }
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
    private var text = ""
    var value: String { lock.withLock { text } }
    func set(_ t: String) { lock.withLock { text = t } }
}

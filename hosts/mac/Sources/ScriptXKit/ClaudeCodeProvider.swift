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
        guard let run = runBriefly(process(path, ["auth", "status"])) else {
            status.fail(.broken, "Claude Code lässt sich nicht starten.")
            return status
        }
        let data = run.output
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
        let task = AIProcessTask(done: done)
        let status = status()
        guard status.reason == nil, let path = executable else {
            task.finish(.failure(WireError("login_required", raw: status.reason ?? String(localized: "Claude Code fehlt.", bundle: .module))))
            return task
        }
        task.start(process(path, Self.arguments(request)), input: Self.input(request), parser: ClaudeStreamParser(), onText: onText)
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.timeout) { [weak task] in
            task?.abort(WireError("host_error", "Claude hat nach \(Int(Self.timeout / 60)) Minuten nicht geantwortet."))
        }
        return task
    }
}

/// Wertet die Ausgabezeilen (stream-json) von Claude Code aus.
struct ClaudeStreamParser: AIStreamParser {
    private var limits: [String: Any]?
    private var model: String?
    private var session: String?
    private var limitReached = false
    private var authFailed = false

    mutating func line(_ data: Data) -> AIStreamEvent? {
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

    func ended(status: Int32, errorOutput: String) -> AIResult {
        .failure(WireError("host_error", "Claude Code wurde unerwartet beendet (Code \(status)). \(errorOutput)"))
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

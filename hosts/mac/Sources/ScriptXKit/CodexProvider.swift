import Foundation

/// ChatGPT über das Abo: startet das unveränderte Codex (`codex exec --json`) des Nutzers.
///
/// - Nur mit der eigenen ChatGPT-Anmeldung in Codex; eine Anmeldung per API-Schlüssel nutzt ScriptX nicht.
/// - Ohne Benutzer-Einstellungen, ohne Shell-Werkzeug und Websuche, nur lesend, in einem eigenen leeren Ordner.
///   Will Codex trotzdem ein Werkzeug benutzen, bricht ScriptX die Anfrage ab.
/// - `codex exec` liefert jeden Antworttext erst fertig und keine Angaben zum Kontingent (`limits` bleibt null).
/// - OpenAI gibt diesen Weg weder ausdrücklich frei noch verbietet es ihn (geprüft am 2026-12-12, docs/ki-plan.md).
final class CodexProvider: AIProvider {
    let id = "chatgpt"
    let name = "ChatGPT"
    static let timeout: TimeInterval = 600

    /// Fester Pfad (Tests); sonst wird an den üblichen Orten gesucht.
    private let fixedPath: String?
    private let folder: String

    init(path: String? = nil, folder: String? = nil) {
        fixedPath = path
        self.folder = folder ?? NSHomeDirectory() + "/Library/Application Support/ScriptX/AI-Codex"
    }

    /// Übliche Orte: Installer von OpenAI, Homebrew/npm (Apple-Chip, Intel)
    static let locations = ["~/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex"]

    private var executable: String? {
        let candidates = fixedPath.map { [$0] } ?? Self.locations.map { NSString(string: $0).expandingTildeInPath }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var setup: AIProviderSetup {
        AIProviderSetup(
            program: "Codex",
            subscription: String(localized: "ChatGPT Free, Plus, Pro …", bundle: .module),
            vendor: "OpenAI",
            installCommand: "curl -fsSL https://chatgpt.com/codex/install.sh | sh",
            loginCommand: "codex login",
            loginHint: String(localized: "Öffnet den Browser: mit dem ChatGPT-Konto anmelden, nicht mit einem API-Schlüssel. OpenAI gibt die Nutzung von Codex durch andere Apps nicht ausdrücklich frei; ScriptX startet nur dein eigenes Codex mit deiner Anmeldung.", bundle: .module),
            locations: Self.locations,
            guide: URL(string: "https://developers.openai.com/codex/cli")!)
    }

    /// Nur das Nötigste weitergeben – so kommt kein OPENAI_API_KEY, CODEX_API_KEY o. Ä. zum Zug.
    /// Der Ordner des Programms kommt in den PATH (die npm-Fassung startet über `env node`).
    static func environment(program: String, _ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG"].contains($0.key) }
        env["HOME"] = env["HOME"] ?? NSHomeDirectory()
        env["USER"] = env["USER"] ?? NSUserName()
        let dir = ((program as NSString).resolvingSymlinksInPath as NSString).deletingLastPathComponent
        let linkDir = (program as NSString).deletingLastPathComponent
        env["PATH"] = ([linkDir, dir] + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).reduce(into: [String]()) {
            if !$0.contains($1) { $0.append($1) }
        }.joined(separator: ":")
        return env
    }

    private func process(_ path: String, _ arguments: [String]) -> Process {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.environment = Self.environment(program: path)
        p.currentDirectoryURL = URL(fileURLWithPath: folder)
        return p
    }

    // MARK: Zustand

    func status() -> AIProviderStatus {
        var status = AIProviderStatus(id: id, name: name)
        guard let path = executable else {
            status.fail(.notInstalled, "Codex ist nicht installiert.")
            return status
        }
        status.location = path
        guard let run = runBriefly(process(path, ["login", "status"])) else {
            status.fail(.broken, "Codex lässt sich nicht starten.")
            return status
        }
        // Codex schreibt den Stand nach stderr; „Logged in using ChatGPT“ = Abo, „API key configured“ = Schlüssel
        let text = String(decoding: run.error + run.output, as: UTF8.self)
        if text.contains("Logged in using ChatGPT") {
            return status
        }
        if run.status != 0 || text.contains("Not logged in") {
            status.fail(.notLoggedIn, "Codex ist nicht angemeldet. Im Terminal „codex login“ ausführen und mit dem ChatGPT-Konto anmelden.")
        } else {
            status.fail(.wrongLogin, "Codex ist nicht mit einem ChatGPT-Konto angemeldet (z. B. mit einem API-Schlüssel). Im Terminal „codex logout“ und dann „codex login“ ausführen.")
        }
        return status
    }

    // MARK: Anfrage

    /// Werkzeuge von Codex, die ScriptX abschaltet (Namen aus `codex features list`, Codex 0.177).
    /// Unbekannte Namen stören nicht; neue Werkzeuge fängt `CodexStreamParser.forbidden` ab.
    static let disabledFeatures = ["shell_tool", "computer_use", "browser_use", "browser_use_external", "in_app_browser", "apps",
                                   "plugins", "remote_plugin", "image_generation", "view_image", "code_mode_host", "sleep_tool",
                                   "tool_suggest", "multi_agent_v2", "memories"]

    /// Einstellungen für jede Anfrage (`-c` vor `exec`): nur lesen, keine Werkzeuge, nie nachfragen.
    static func configuration(_ r: AIRequest) -> [String] {
        var c = ["sandbox_mode=\"read-only\"", "approval_policy=\"never\"", "web_search=\"disabled\"",
                 "developer_instructions=\(tomlString(r.instructions ?? "Antworte auf Deutsch."))"]
        c += disabledFeatures.map { "features.\($0)=false" }
        if let model = r.model { c.append("model=\(tomlString(model))") }
        return c.flatMap { ["-c", $0] }
    }

    static func arguments(_ r: AIRequest, images: [String]) -> [String] {
        var a = configuration(r) + ["exec", "--json", "--skip-git-repo-check", "--ignore-user-config"]
        if let session = r.session { a += ["resume", session] }
        for image in images { a += ["-i", image] }
        a.append("-")
        return a
    }

    /// Zeichenkette für TOML (Codex liest `-c`-Werte als TOML).
    static func tomlString(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where u.value < 0x20 || u.value == 0x7F: out += String(format: "\\u%04X", u.value)
            default: out.unicodeScalars.append(u)
            }
        }
        return out + "\""
    }

    /// Bilder als Dateien im Arbeitsordner ablegen (Codex nimmt sie nur so); nach der Antwort wieder löschen.
    private func writeImages(_ images: [AIRequest.Image]) throws -> [String] {
        try images.map { image in
            guard let data = Data(base64Encoded: image.data) else { throw WireError("invalid_params", "Bild lässt sich nicht lesen") }
            let ext = image.mediaType.split(separator: "/").last.map(String.init) ?? "png"
            let path = folder + "/bild-\(UUID().uuidString).\(ext == "jpeg" ? "jpg" : ext)"
            try data.write(to: URL(fileURLWithPath: path))
            return path
        }
    }

    func ask(_ request: AIRequest, onText: @escaping @Sendable (String) -> Void,
             done: @escaping @Sendable (AIResult) -> Void) -> AITask {
        let status = status()
        guard status.reason == nil, let path = executable else {
            let task = AIProcessTask(done: done)
            task.finish(.failure(WireError("login_required", raw: status.reason ?? String(localized: "Codex fehlt.", bundle: .module))))
            return task
        }
        let images: [String]
        do { images = try writeImages(request.images) } catch {
            let task = AIProcessTask(done: done)
            task.finish(.failure(error))
            return task
        }
        let task = AIProcessTask(done: done, cleanup: { images.forEach { try? FileManager.default.removeItem(atPath: $0) } })
        task.start(process(path, Self.arguments(request, images: images)), input: Data(request.prompt.utf8),
                   parser: CodexStreamParser(model: request.model), onText: onText)
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.timeout) { [weak task] in
            task?.abort(WireError("host_error", "ChatGPT hat nach \(Int(Self.timeout / 60)) Minuten nicht geantwortet."))
        }
        return task
    }
}

/// Wertet die Ausgabezeilen von `codex exec --json` aus.
struct CodexStreamParser: AIStreamParser {
    let model: String?
    private var session: String?
    /// Antworttexte (agent_message) in der Reihenfolge, in der sie kamen
    private var texts: [String] = []
    private var lastError: String?

    init(model: String?) {
        self.model = model
    }

    /// Werkzeuge, die ScriptX nicht zulässt (der KI keine Werkzeuge geben)
    static let forbidden: Set<String> = ["command_execution", "file_change", "mcp_tool_call", "tool_call", "web_search"]

    mutating func line(_ data: Data) -> AIStreamEvent? {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let type = o["type"] as? String else { return nil }
        switch type {
        case "thread.started":
            session = o["thread_id"] as? String
        case "item.started", "item.updated", "item.completed":
            guard let item = o["item"] as? [String: Any], let kind = item["type"] as? String else { break }
            if Self.forbidden.contains(kind) {
                return .finished(.failure(WireError("refused", "ChatGPT wollte ein Werkzeug benutzen (\(kind)); ScriptX erlaubt das nicht. Anfrage abgebrochen.")))
            }
            if kind == "error", let m = item["message"] as? String { lastError = m }
            // codex exec liefert jeden Text erst fertig; als laufenden Text weitergeben
            if type == "item.completed", kind == "agent_message", let t = item["text"] as? String, !t.isEmpty {
                defer { texts.append(t) }
                return .text(texts.isEmpty ? t : "\n\n" + t)
            }
        case "turn.completed":
            let answer = texts.joined(separator: "\n\n")
            return .finished(.success([
                "text": answer,
                "session": session ?? NSNull(),
                "model": model ?? NSNull(),
                "limits": NSNull(),
            ] as [String: Any]))
        case "turn.failed":
            let message = (o["error"] as? [String: Any])?["message"] as? String ?? lastError ?? ""
            return .finished(.failure(Self.failure(message)))
        case "error":
            lastError = o["message"] as? String
        default: break
        }
        return nil
    }

    func ended(status: Int32, errorOutput: String) -> AIResult {
        if let lastError { return .failure(Self.failure(lastError)) }
        return .failure(WireError("host_error", "Codex wurde unerwartet beendet (Code \(status)). \(errorOutput)"))
    }

    /// Codex meldet Fehler nur als Text; Kontingent und Anmeldung daran erkennen.
    static func failure(_ message: String) -> WireError {
        let lower = message.lowercased()
        if lower.contains("usage limit") || lower.contains("rate limit") || lower.contains("usagelimit") {
            return WireError("limit_reached", "Dein ChatGPT-Kontingent ist aufgebraucht. \(message)")
        }
        if lower.contains("401") || lower.contains("unauthorized") || lower.contains("log in") || lower.contains("login") {
            return WireError("login_required", "Die Anmeldung bei ChatGPT ist abgelaufen. Im Terminal „codex login“ ausführen. \(message)")
        }
        return WireError("host_error", "ChatGPT meldet: \(message.isEmpty ? "unbekannter Fehler" : message)")
    }
}

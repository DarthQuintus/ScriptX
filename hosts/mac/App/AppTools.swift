import CryptoKit
import Foundation
import ScriptXKit
import ScriptXWidgetKit

/// Eingebaute Werkzeuge für KI-Apps (`BuiltinTool`): Scripts lesen, ausführen und Änderungen vorschlagen.
/// Jede Gruppe ist aus, bis der Nutzer sie einschaltet (Einstellungen › KI). Ausgeführt wird nur, was der Nutzer in genau
/// dieser Fassung freigegeben hat; geschrieben wird nur, was er gesehen und übernommen hat.
@MainActor
final class AppTools: ObservableObject {
    static let shared = AppTools()
    private static let key = "mcpTools"

    @Published private(set) var enabled: Set<BuiltinTool.Group>
    private var reference: APIReference?
    /// So lange wartet ein Aufruf auf den Nutzer – kürzer als die Geduld der KI-Apps (meist 4–5 Minuten).
    private static let patience: TimeInterval = 230

    private init() {
        enabled = Set((UserDefaults.standard.stringArray(forKey: Self.key) ?? []).compactMap(BuiltinTool.Group.init))
    }

    func start() {
        ToolRegistry.shared.onOpen { script, name, offer in
            let entry = ToolCatalog.Script(script: script, name: name, offer: offer)
            let box = Box(entry)
            Task { @MainActor in AppModel.shared.toolScripts.opened(box.value) }
        }
        publish()
    }

    func set(_ group: BuiltinTool.Group, enabled on: Bool) {
        if on { enabled.insert(group) } else { enabled.remove(group) }
        UserDefaults.standard.set(enabled.map(\.rawValue).sorted(), forKey: Self.key)
        publish()
    }

    /// Liste für `scriptx mcp` ablegen und – wenn es etwas anzubieten gibt – auf Aufrufe hören.
    func publish() {
        let catalog = ToolCatalog(builtin: enabled, scripts: AppModel.shared.toolScripts.catalog)
        do {
            try catalog.write()
            let handler: @Sendable (ToolCall) -> Void = { call in
                Task { @MainActor in await AppTools.shared.handle(call) }
            }
            try ToolRegistry.shared.setAppTools(catalog.isEmpty ? nil : handler)
        } catch {
            NSLog("ScriptX: Werkzeuge für KI-Apps nicht bereit: %@", String(describing: error))
        }
    }

    private struct Box<T>: @unchecked Sendable {
        let value: T
        init(_ value: T) { self.value = value }
    }

    /// Meldung, die als Fehler an die KI-App geht.
    private struct Problem: Error {
        let text: String
        init(_ text: String) { self.text = text }
    }

    // MARK: Aufrufe

    private func handle(_ call: ToolCall) async {
        if let script = call.script {
            await AppModel.shared.toolScripts.handle(call, script: script)
            return
        }
        guard call.kind == .tool, let tool = BuiltinTool(rawValue: call.tool), enabled.contains(tool.group) else {
            call.fail(String(localized: "Dieses Werkzeug ist in ScriptX ausgeschaltet (Einstellungen › KI)."))
            return
        }
        do {
            switch tool {
            case .listScripts: call.finish(text: list())
            case .readScript: call.finish(text: try await text(of: script(call)))
            case .apiReference: call.finish(text: api().lookup(call.arguments["query"] as? String))
            case .readConsole: call.finish(text: console(try script(call).path))
            case .runScript: try await run(call)
            case .previewWidget: try await preview(call)
            case .proposeScript: try await propose(call)
            }
        } catch let p as Problem {
            call.fail(p.text)
        } catch {
            call.fail(error.localizedDescription)
        }
    }

    /// Nur Scripts aus der Liste des gewählten Ordners – nie ein Pfad.
    private func script(_ call: ToolCall) throws -> (name: String, path: String) {
        var name = (call.arguments["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if name.hasSuffix(".js") { name = String(name.dropLast(3)) }
        let roots = AppModel.shared.roots
        guard roots.scriptNames().contains(name), let path = roots.scriptPath(named: name) else {
            throw Problem(String(localized: "Script „\(name)“ nicht gefunden"))
        }
        return (name, path)
    }

    private func list() -> String {
        let model = AppModel.shared
        let names = model.roots.scriptNames()
        guard !names.isEmpty else { return String(localized: "Im Scripts-Ordner liegen keine Scripts.") }
        let modified = Dictionary(model.scripts.map { ($0.name, $0.modified) }, uniquingKeysWith: { a, _ in a })
        return names.map { name in
            var line = "- " + name
            if let ms = modified[name] ?? nil { line += " · " + Date(timeIntervalSince1970: ms / 1000).formatted(.iso8601.year().month().day()) }
            if model.running.contains(model.roots.icloud + "/" + name + ".js") { line += " · " + String(localized: "läuft") }
            return line
        }.joined(separator: "\n")
    }

    private func text(of script: (name: String, path: String)) async throws -> String {
        try await Self.read(script.path) ?? { throw Problem(String(localized: "Script „\(script.name)“ nicht gefunden")) }()
    }

    /// Stand der Datei (lädt sie bei Bedarf aus iCloud); nil = gibt es nicht.
    private static func read(_ path: String) async throws -> String? {
        try await Task.detached {
            guard let data = try ScriptDocument.readIfExists(path) else { return nil }
            return try ScriptDocument(path: path, data: data).text
        }.value
    }

    private func api() -> APIReference {
        if let reference { return reference }
        func resource(_ name: String, _ ext: String) -> String? {
            Bundle.main.url(forResource: name, withExtension: ext).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
        let r = APIReference(types: resource("scriptable", "dts") ?? "", guide: resource("scripting-guide", "md"))
        reference = r
        return r
    }

    // MARK: Ausführen

    static func fingerprint(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Fragt nach, wenn der Nutzer diese Fassung noch nicht freigegeben hat.
    private func approve(_ call: ToolCall, _ script: (name: String, path: String)) async throws {
        let source = try await text(of: script)
        let print = Self.fingerprint(source)
        if ScriptTrust.shared.mayAIRun(script.name, fingerprint: print) { return }
        let decision = await AIRequests.shared.askRun(script: script.name, source: source, call: call, timeout: Self.patience)
        switch decision {
        case .accepted(let always, _):
            // Zwischen Ansehen und Starten darf sich nichts geändert haben (iCloud, anderer Editor).
            guard try await text(of: script) == source else {
                throw Problem(String(localized: "„\(script.name)“ hat sich inzwischen geändert. Bitte erneut versuchen."))
            }
            if always { ScriptTrust.shared.allowAIRun(script.name, fingerprint: print) }
        case .rejected(let comment):
            throw Problem(Self.rejection(String(localized: "Der Nutzer hat den Start abgelehnt."), comment))
        case .unanswered:
            throw Problem(String(localized: "Der Nutzer hat nicht rechtzeitig geantwortet; das Script wurde nicht gestartet."))
        }
    }

    private static func rejection(_ text: String, _ comment: String) -> String {
        comment.isEmpty ? text : text + " " + String(localized: "Anmerkung: \(comment)")
    }

    /// Startet das Script und wartet höchstens `limit` Sekunden; nil = es läuft noch.
    private func execute(_ call: ToolCall, _ path: String, _ options: RunOptions, limit: TimeInterval) async throws -> RunResult? {
        let model = AppModel.shared
        guard !model.running.contains(path) else {
            throw Problem(String(localized: "„\(((path as NSString).lastPathComponent as NSString).deletingPathExtension)“ läuft bereits"))
        }
        guard !call.isCancelled else { throw Problem("") }
        var result: RunResult?
        model.runApproved(path: path, options: options) { result = $0 }
        call.onCancel { Task { @MainActor in if result == nil { model.stop(path: path) } } }
        let start = Date()
        var beat = 0
        while result == nil, !call.isCancelled {
            let waited = Date().timeIntervalSince(start)
            if waited >= limit { return nil }
            if Int(waited) / 5 > beat {
                beat = Int(waited) / 5
                call.progress(waited / limit, String(localized: "Script läuft …"))
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return result
    }

    private func run(_ call: ToolCall) async throws {
        let script = try script(call)
        try await approve(call, script)
        var options = RunOptions()
        options.shortcutParameter = call.arguments["parameter"] as? String
        for (k, v) in call.arguments["query"] as? [String: Any] ?? [:] { options.queryParameters[k] = v as? String ?? "\(v)" }
        let limit = min(240, max(1, (call.arguments["timeout"] as? NSNumber)?.doubleValue ?? 60))
        let result = try await execute(call, script.path, options, limit: limit)
        call.finish(["content": [["type": "text", "text": console(script.path)]], "isError": result.map { !$0.ok } ?? false])
    }

    private func preview(_ call: ToolCall) async throws {
        let script = try script(call)
        let wanted = call.arguments["family"] as? String ?? "medium"
        guard let family = WidgetFamilyName(rawValue: wanted) else {
            throw Problem(String(localized: "Unbekannte Widget-Größe: \(wanted)"))
        }
        try await approve(call, script)
        let options = RunOptions(widgetParameter: call.arguments["parameter"] as? String, widgetFamily: family.rawValue)
        let result = try await execute(call, script.path, options, limit: 60)
        var content: [[String: Any]] = []
        if let json = result?.widgetJSON, let tree = try? WidgetTree.decode(Data(json.utf8)),
           let png = WidgetImageExport.png(tree: tree, family: family, dark: call.arguments["dark"] as? Bool ?? false) {
            content.append(["type": "image", "mimeType": "image/png", "data": png.base64EncodedString()])
        }
        var text = console(script.path)
        if content.isEmpty { text = String(localized: "Kein Widget gesetzt – im Widget-Modus muss das Script Script.setWidget(…) aufrufen.") + "\n\n" + text }
        content.append(["type": "text", "text": text])
        call.finish(["content": content, "isError": content.count < 2])
    }

    /// Ergebnis und Konsole des letzten Laufs als Text.
    private func console(_ path: String) -> String {
        let model = AppModel.shared
        let all = model.logs[path] ?? []
        guard !all.isEmpty else { return String(localized: "Noch kein Lauf seit dem Start von ScriptX.") }
        var out: [String] = []
        if model.running.contains(path) {
            out.append(String(localized: "Das Script läuft noch (wartet vielleicht auf eine Eingabe)."))
        } else if let r = model.lastResult[path] {
            if r.ok {
                out.append(String(localized: "Fertig ohne Fehler."))
            } else {
                let line = r.errorLine.map { " (" + String(localized: "Zeile \($0)") + ")" } ?? ""
                out.append("\(r.errorName ?? "Error")\(line): \(r.errorMessage ?? "")")
            }
            if let o = r.shortcutOutput { out.append("Script.setShortcutOutput: " + o) }
        }
        out.append("")
        for e in DebugReport.lastRun(all) {
            let tag = switch e.level {
            case .log: ""
            case .warn: "[warn] "
            case .error: "[error] "
            case .network: "[net] "
            }
            out.append(tag + e.text + (e.line.map { " (" + String(localized: "Zeile \($0)") + ")" } ?? ""))
        }
        // Wie im Fehlerbericht: keine Benutzerordner und keine Abfrageteile von Adressen (oft mit Schlüsseln).
        return DebugReport.redact(String(out.joined(separator: "\n").prefix(60_000)))
    }

    // MARK: Schreiben

    private func propose(_ call: ToolCall) async throws {
        let model = AppModel.shared
        let name = try ScriptTemplate.cleanName(call.arguments["name"] as? String ?? "")
        let code = (call.arguments["code"] as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Problem(String(localized: "Der Quelltext ist leer.")) }
        guard code.utf8.count <= 2_000_000 else { throw Problem(String(localized: "Der Quelltext ist zu lang.")) }
        guard !model.folderMissing else { throw Problem(String(localized: "Der Scripts-Ordner fehlt.")) }
        // Groß- und Kleinschreibung unterscheidet das Dateisystem meist nicht: kein zweites Script daneben vorgaukeln.
        let names = model.roots.scriptNames()
        if !names.contains(name), let other = names.first(where: { $0.lowercased() == name.lowercased() }) {
            throw Problem(String(localized: "Es gibt schon ein Script „\(other)“."))
        }
        let path = model.roots.icloud + "/" + name + ".js"
        let dirty = String(localized: "„\(name)“ hat im Editor ungesicherte Änderungen. Der Nutzer muss sie erst sichern oder verwerfen.")
        guard !ScriptEditor.shared.isDirty(path) else { throw Problem(dirty) }
        let old = try await Self.read(path)
        guard old != code else { throw Problem(String(localized: "Der Vorschlag gleicht dem vorhandenen Script.")) }

        // Nach einer Weile bekommt die KI-App Bescheid; das Fenster bleibt offen, der Nutzer kann auch später übernehmen.
        let waiting = Task {
            try await Task.sleep(for: .seconds(Self.patience))
            call.finish(text: String(localized: "Der Vorschlag liegt dem Nutzer vor, er hat noch nicht entschieden. Später mit scriptx_read_script nachsehen, ob er übernommen wurde."))
        }
        defer { waiting.cancel() }
        let decision = await AIRequests.shared.askChange(script: name, old: old, new: code,
                                                         summary: call.arguments["summary"] as? String ?? "", call: call)
        switch decision {
        case .accepted(let mayRun, let comment):
            guard !ScriptEditor.shared.isDirty(path) else { throw Problem(dirty) }
            do {
                try Self.write(path, old: old, new: code)
            } catch {
                let reason = String(localized: "„\(name)“ ließ sich nicht sichern: \(error.localizedDescription)")
                AIRequests.showFailure(reason)
                throw Problem(reason)
            }
            // Ein neues Script erbt keine Freigaben eines früheren gleichen Namens.
            if old == nil { ScriptTrust.shared.forget(name) }
            if mayRun { ScriptTrust.shared.allowAIRun(name, fingerprint: Self.fingerprint(code)) }
            model.reload()
            ScriptEditor.shared.filesChanged()
            var answer = String(localized: "Übernommen und gesichert.")
            if mayRun { answer += " " + String(localized: "Diese Fassung darfst du ausführen.") }
            if !comment.isEmpty { answer += " " + String(localized: "Anmerkung: \(comment)") }
            call.finish(text: answer)
        case .rejected(let comment):
            call.finish(text: Self.rejection(String(localized: "Der Nutzer hat den Vorschlag abgelehnt; nichts wurde geändert."), comment))
        case .unanswered:
            throw Problem(String(localized: "Der Vorschlag wurde zurückgezogen; nichts wurde geändert."))
        }
    }

    /// Schreibt nur, wenn die Datei noch so aussieht wie beim Vorschlag. Alter und neuer Stand landen im Versionsverlauf.
    private static func write(_ path: String, old: String?, new: String) throws {
        let history = ScriptHistory.standard
        if let old {
            guard let data = try ScriptDocument.readIfExists(path) else { throw ScriptDocument.DocumentError.conflict }
            var document = try ScriptDocument(path: path, data: data)
            guard document.text == old else { throw ScriptDocument.DocumentError.conflict }
            try history.record(path: path, text: old, reason: .before)
            document.edit(new)
            try document.save()
        } else {
            guard try ScriptDocument.readIfExists(path) == nil else { throw ScriptDocument.DocumentError.conflict }
            try Data(new.utf8).write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
        }
        _ = try? history.record(path: path, text: new, reason: .ai)
    }
}

import AppKit
import ScriptXKit
import SwiftUI

/// Rückfragen zu Wünschen einer KI-App: Script ausführen oder Änderung übernehmen. Eigene Fenster statt Dialoge, damit
/// ScriptX (Widgets, Zeitpläne) weiterarbeitet, solange der Nutzer nicht antwortet. Schließen heißt ablehnen.
@MainActor
final class AIRequests: NSObject, NSWindowDelegate {
    static let shared = AIRequests()

    enum Decision {
        /// `remember`: diese Fassung darf die KI künftig ohne Rückfrage ausführen
        case accepted(remember: Bool, comment: String)
        case rejected(comment: String)
        /// Zeit abgelaufen, Aufruf abgebrochen oder durch einen neuen Vorschlag ersetzt
        case unanswered
    }

    private final class Request {
        let key: String
        let window: NSWindow
        let done: (Decision) -> Void
        init(key: String, window: NSWindow, done: @escaping (Decision) -> Void) {
            self.key = key
            self.window = window
            self.done = done
        }
    }

    private var requests: [Request] = []

    func askRun(script: String, source: String, call: ToolCall, timeout: TimeInterval) async -> Decision {
        await ask(key: "run:" + script, title: String(localized: "KI möchte „\(script)“ ausführen"), call: call, timeout: timeout) { decide in
            AIRequestView(kind: .run, script: script, summary: "", diff: LineDiff(from: "", to: source, context: 0), automatic: false, decide: decide)
        }
    }

    func askChange(script: String, old: String?, new: String, summary: String, call: ToolCall) async -> Decision {
        let model = AppModel.shared
        let automatic = old != nil && (model.menuBar.contains(script) || model.scheduler.schedule(for: script).isActive || model.toolScripts.contains(script))
        return await ask(key: "change:" + script, title: String(localized: "Vorschlag der KI für „\(script)“"), call: call, timeout: nil) { decide in
            AIRequestView(kind: old == nil ? .create : .change, script: script, summary: summary,
                          diff: LineDiff(from: old ?? "", to: new), automatic: automatic, decide: decide)
        }
    }

    static func showFailure(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }

    private func ask(key: String, title: String, call: ToolCall, timeout: TimeInterval?,
                     view: (@escaping (Decision) -> Void) -> AIRequestView) async -> Decision {
        if let old = requests.first(where: { $0.key == key }) { answer(old.window, .unanswered) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: view { [weak self, weak window] d in
            if let window { self?.answer(window, d) }
        })
        window.center()
        call.onCancel { [weak window] in
            Task { @MainActor in if let window { AIRequests.shared.answer(window, .unanswered) } }
        }
        if let timeout {
            Task { [weak window] in
                try? await Task.sleep(for: .seconds(timeout))
                if let window { self.answer(window, .unanswered) }
            }
        }
        return await withCheckedContinuation { continuation in
            requests.append(Request(key: key, window: window) { continuation.resume(returning: $0) })
            if call.isCancelled { answer(window, .unanswered); return }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    /// Genau eine Antwort je Fenster; danach schließt es.
    private func answer(_ window: NSWindow, _ decision: Decision) {
        guard let i = requests.firstIndex(where: { $0.window === window }) else { return }
        let request = requests.remove(at: i)
        window.close()
        request.done(decision)
    }

    func windowWillClose(_ notification: Notification) {
        if let w = notification.object as? NSWindow { answer(w, .rejected(comment: "")) }
    }
}

/// Inhalt einer Rückfrage: Begründung der KI, Änderungen Zeile für Zeile, Entscheidung.
private struct AIRequestView: View {
    enum Kind { case run, create, change }

    let kind: Kind
    let script: String
    let summary: String
    let diff: LineDiff
    /// Das Script läuft schon von selbst (Menüleiste, Zeitplan, Werkzeuge).
    let automatic: Bool
    let decide: (AIRequests.Decision) -> Void

    @State private var remember = false
    @State private var comment = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !summary.isEmpty {
                // Text der KI: nur als Text zeigen, nicht als Markdown.
                VStack(alignment: .leading, spacing: 2) {
                    Text("Die KI schreibt dazu:").font(.caption).foregroundStyle(.secondary)
                    ScrollView { Text(verbatim: summary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 60).fixedSize(horizontal: false, vertical: true)
                }
            }
            code
            TextField("Anmerkung an die KI (freiwillig)", text: $comment)
            Toggle(kind == .run ? "Diese Fassung künftig ohne Rückfrage ausführen lassen, auch mit anderen Parametern"
                                : "Die KI darf diese Fassung danach ausführen, auch mit anderen Parametern", isOn: $remember)
            HStack {
                Spacer()
                Button("Ablehnen", role: .cancel) { decide(.rejected(comment: note)) }.keyboardShortcut(.cancelAction)
                // Bewusst ohne Eingabetaste: Das Fenster kann mitten im Tippen aufgehen.
                Button(kind == .run ? "Ausführen" : "Übernehmen") { decide(.accepted(remember: remember, comment: note)) }
            }
        }
        .padding(20)
        .frame(minWidth: 560, minHeight: 420)
    }

    private var note: String { comment.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch kind {
            case .run:
                Text("Eine KI-App möchte „\(script)“ ausführen.").font(.headline)
                Text("Scripts können deine Dateien lesen und ändern, Daten ins Netz senden und den Schlüsselbund nutzen. Die KI-App bekommt Konsole und Ergebnis.")
                    .font(.callout).foregroundStyle(.secondary)
            case .create:
                Text("Eine KI-App möchte das Script „\(script)“ anlegen.").font(.headline)
            case .change:
                Text("Eine KI-App möchte „\(script)“ ändern: +\(diff.added) / −\(diff.removed) Zeilen").font(.headline)
                if automatic {
                    Label("Dieses Script läuft automatisch. Die neue Fassung läuft beim nächsten Mal ohne weitere Rückfrage.", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                }
            }
            if kind != .run, AppModel.shared.roots.isScriptableFolder {
                Text("Der Ordner liegt in iCloud Drive: Die Fassung kommt auch auf iPhone und iPad an.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var code: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(diff.lines) { line in
                    if line.kind == .skipped {
                        Text("… \(line.number ?? 0) Zeilen unverändert")
                            .font(.caption).foregroundStyle(.secondary).padding(.vertical, 4).padding(.leading, 52)
                    } else {
                        row(line)
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
    }

    /// Lange Zeilen brechen um, damit am rechten Rand nichts verborgen bleibt.
    private func row(_ line: LineDiff.Line) -> some View {
        let marked = kind == .change
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: line.number.map(String.init) ?? "").foregroundStyle(.tertiary).frame(width: 34, alignment: .trailing)
            Text(verbatim: !marked ? "" : line.kind == .added ? "+" : line.kind == .removed ? "−" : "").frame(width: 10)
            Text(verbatim: line.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(.callout, design: .monospaced))
        .padding(.horizontal, 6)
        .background(!marked ? .clear : line.kind == .added ? Color.green.opacity(0.15) : line.kind == .removed ? Color.red.opacity(0.15) : .clear)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(!marked ? Text(verbatim: line.text) : line.kind == .added ? Text("Neu: \(line.text)") : line.kind == .removed ? Text("Entfernt: \(line.text)") : Text(verbatim: line.text))
    }
}

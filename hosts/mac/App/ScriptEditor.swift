import AppKit
import ScriptXKit
import SwiftUI
import WebKit

/// Der eingebaute Editor: eine WebView (CodeMirror, editor/dist/editor.html) für alle Scripts, dazu die offenen Dokumente.
/// Gesichert wird mit ⌘S und vor dem Ausführen aus dem Fenster.
@MainActor
final class ScriptEditor: NSObject, ObservableObject {
    static let shared = ScriptEditor()

    @Published private(set) var documents: [String: ScriptDocument] = [:]
    @Published private(set) var errors: [String: String] = [:]
    private(set) var current: String?

    let webView: WKWebView
    private var ready = false
    private var marks: [String: (line: Int, message: String)] = [:]
    private var pendingText: [String: String] = [:]

    private override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.add(self, name: "scriptx")
        webView.navigationDelegate = self
        webView.underPageBackgroundColor = .textBackgroundColor
        loadPage()
    }

    private func loadPage() {
        ready = false
        guard let url = Bundle.main.url(forResource: "editor", withExtension: "html"),
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            NSLog("ScriptX: editor.html fehlt in der App – mit tools/build-mac.sh bauen")
            return
        }
        webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: Öffnen und Sichern

    func isDirty(_ path: String) -> Bool { documents[path]?.isDirty ?? false }
    var dirtyPaths: [String] { documents.values.filter(\.isDirty).map(\.path).sorted() }

    /// Zeigt ein Script im Editor.
    func show(_ path: String) {
        current = path
        if documents[path] != nil { push(); return }
        Task {
            let result = await Task.detached { Result { try ScriptDocument(path: path, data: ScriptDocument.read(path)) } }.value
            guard documents[path] == nil else { return }
            switch result {
            case .success(var d):
                if let text = pendingText.removeValue(forKey: path) { d.edit(text) }
                documents[path] = d
                errors[path] = nil
                if current == path { push() }
            case .failure(let e):
                errors[path] = e.localizedDescription
            }
        }
    }

    /// true, wenn danach nichts Ungesichertes mehr offen ist.
    @discardableResult
    func save(_ path: String) -> Bool {
        guard var d = documents[path], d.isDirty else { return true }
        defer { documents[path] = d }
        let before = d.text
        // Verlauf: erst der Stand, der gleich überschrieben wird, dann der neue (gleiche Fassungen legt er nicht doppelt ab).
        let history = ScriptHistory.standard
        if d.conflict == nil { try? history.record(path: path, text: d.savedText, reason: .before) }
        do {
            try d.save()
            errors[path] = nil
            try? history.record(path: path, text: d.text, reason: .saved)
            if d.text != before && current == path { push(d) }
            return true
        } catch ScriptDocument.DocumentError.conflict {
            return false // der Hinweisbalken zeigt den Konflikt
        } catch {
            errors[path] = String(localized: "Sichern fehlgeschlagen: \(error.localizedDescription)")
            return false
        }
    }

    func useDisk(_ path: String) {
        do { try documents[path]?.useDisk() } catch { errors[path] = error.localizedDescription }
        if current == path { push() }
    }

    func keepMine(_ path: String) { documents[path]?.keepMine() }

    /// Text im Editor (auch ungesichert); nil, wenn das Script nicht offen ist.
    func text(_ path: String) -> String? { documents[path]?.text }

    /// Übernimmt eine ältere Fassung in den Editor – ungesichert, erst ⌘S schreibt die Datei.
    func replaceText(_ path: String, with text: String) {
        guard documents[path] != nil else {
            pendingText[path] = text // noch nicht geladen: nach dem Laden übernehmen
            show(path)
            return
        }
        documents[path]?.edit(text)
        if current == path { push() }
    }

    /// Gelöschtes Script: ungesicherte Fassung verwerfen.
    func discard(_ path: String) {
        documents[path] = nil
        errors[path] = nil
        marks[path] = nil
        call("ScriptXEditor.close(path)", ["path": path])
    }

    /// Im Ordner hat sich etwas geändert: offene Dokumente mit den Dateien abgleichen.
    func filesChanged() {
        let paths = Array(documents.keys)
        Task {
            let found = await Task.detached { paths.map { p in (p, Result { try ScriptDocument.readIfExists(p) }) } }.value
            for (path, result) in found {
                guard var d = documents[path], case .success(let data) = result else { continue }
                let wasDirty = d.isDirty
                do {
                    switch try d.diskChanged(to: data) {
                    case .conflict(.deleted) where !wasDirty:
                        discard(path)
                        continue
                    case .reloaded:
                        documents[path] = d
                        mark(path, line: nil, message: nil)
                        if current == path { push() }
                    default:
                        documents[path] = d
                    }
                } catch {
                    errors[path] = error.localizedDescription
                }
            }
            // Gelöscht und gleich wieder da (manche Programme sichern so)
            if let current, documents[current] == nil, FileManager.default.fileExists(atPath: current) { show(current) }
        }
    }

    // MARK: Fehlerzeile

    func mark(_ path: String, line: Int?, message: String?) {
        marks[path] = line.map { ($0, message ?? "Fehler") }
        if current == path { pushMark() }
    }

    func goToLine(_ line: Int) { call("ScriptXEditor.goToLine(line)", ["line": line]) }

    // MARK: Seite

    private func push(_ document: ScriptDocument? = nil) {
        guard let path = current, let d = document ?? documents[path] else { return }
        call("ScriptXEditor.open(path, text)", ["path": path, "text": d.text])
        pushMark()
    }

    private func pushMark() {
        guard let path = current else { return }
        let m = marks[path]
        call("ScriptXEditor.showError(path, line, message)",
             ["path": path, "line": m.map { $0.line as Any } ?? NSNull(), "message": m?.message ?? ""])
    }

    private func call(_ js: String, _ arguments: [String: Any]) {
        guard ready else { return }
        webView.callAsyncJavaScript(js, arguments: arguments, in: nil, in: .page) { result in
            if case .failure(let e) = result { NSLog("ScriptX-Editor: %@", String(describing: e)) }
        }
    }
}

extension ScriptEditor: WKScriptMessageHandler, WKNavigationDelegate {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any] else { return }
        switch m["type"] as? String {
        case "ready":
            ready = true
            push()
        case "change":
            if let path = m["path"] as? String, let text = m["text"] as? String { documents[path]?.edit(text) }
        default: break
        }
    }

    /// Nur die eigene Seite – z. B. keine hineingezogenen Dateien oder Links.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadPage() }
}

/// Hängt die gemeinsame WebView in die Oberfläche.
private struct EditorWebView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let web = ScriptEditor.shared.webView
        guard web.superview !== view else { return }
        web.removeFromSuperview()
        web.frame = view.bounds
        web.autoresizingMask = [.width, .height]
        view.addSubview(web)
    }
}

/// Editor mit Hinweisbalken bei Konflikten und Fehlern.
struct EditorPane: View {
    @ObservedObject private var editor = ScriptEditor.shared
    let path: String

    var body: some View {
        VStack(spacing: 0) {
            if let conflict = editor.documents[path]?.conflict {
                banner(conflict == .changed ? String(localized: "Das Script wurde außerhalb geändert, hier gibt es ungesicherte Änderungen.")
                                            : String(localized: "Das Script wurde gelöscht, hier gibt es ungesicherte Änderungen.")) {
                    if conflict == .changed {
                        Button("Geänderte Datei laden") { editor.useDisk(path) }
                    } else {
                        Button("Verwerfen") { editor.discard(path) }
                    }
                    Button("Meine Fassung sichern") {
                        editor.keepMine(path)
                        editor.save(path)
                    }
                }
            } else if let error = editor.errors[path] {
                banner(error) {
                    if editor.documents[path] == nil { Button("Erneut versuchen") { editor.show(path) } }
                }
            }
            EditorWebView()
                .opacity(editor.documents[path] == nil ? 0 : 1) // sonst stünde dort noch das vorige Script
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear { editor.show(path) }
        .onChange(of: path) { _, p in editor.show(p) }
    }

    private func banner<B: View>(_ text: String, @ViewBuilder buttons: () -> B) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).lineLimit(2)
            Spacer()
            buttons().controlSize(.small)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.orange.opacity(0.15))
    }
}

/// Andere Editoren auf diesem Mac.
enum ExternalEditors {
    static let known = [("Visual Studio Code", "com.microsoft.VSCode"), ("VS Code Insiders", "com.microsoft.VSCodeInsiders"),
                        ("VSCodium", "com.vscodium"), ("Cursor", "com.todesktop.230313mzl4w4u92")]

    static var installed: [(name: String, app: URL)] {
        known.compactMap { name, id in NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { (name, $0) } }
    }

    static func open(_ path: String, with app: URL) {
        NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Menü-Einträge „In VS Code öffnen“ usw.
struct ExternalEditorButtons: View {
    let path: String

    var body: some View {
        let apps = ExternalEditors.installed
        ForEach(apps, id: \.app) { e in
            Button("In \(e.name) öffnen") { ExternalEditors.open(path, with: e.app) }
        }
        if apps.isEmpty { Button("In VS Code öffnen (nicht installiert)") {}.disabled(true) }
        Button("Im Standardprogramm öffnen") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
    }
}

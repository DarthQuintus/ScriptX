import AppKit
import ScriptXKit
import SwiftUI

/// Fehlerbericht zum Kopieren: ScriptX-Version, System, letzter Lauf und Konsole, auf Wunsch der Quelltext.
/// ScriptX sendet nichts – der Nutzer fügt den Text selbst ein, etwa in ein GitHub-Issue.
struct ReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: AppModel
    let script: ScriptInfo
    @State private var withSource = false
    @State private var copied = false

    private static let issues = URL(string: "https://github.com/DarthQuintus/ScriptX/issues/new")!

    private var report: String {
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        let source = withSource ? (ScriptEditor.shared.text(script.path)
            ?? (try? String(contentsOfFile: script.path, encoding: .utf8))) : nil
        return DebugReport(scriptName: script.name, appVersion: version, result: model.lastResult[script.path],
                           entries: DebugReport.lastRun(model.logs[script.path] ?? []), source: source).markdown
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fehlerbericht – \(script.name)").font(.headline)
            Text("Benutzerordner und Abfrageteile von Adressen (oft mit Schlüsseln) sind entfernt. Lies den Bericht trotzdem durch, bevor du ihn teilst. ScriptX schickt ihn nirgendwohin.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(report).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading).padding(10)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            Toggle("Quelltext anhängen (kann Schlüssel oder persönliche Daten enthalten)", isOn: $withSource)
            HStack {
                if copied { Label("Kopiert", systemImage: "checkmark").foregroundStyle(.green) }
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Kopieren und GitHub öffnen") {
                    copy()
                    NSWorkspace.shared.open(Self.issues)
                }
                Button("Kopieren") { copy() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640, height: 520)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        copied = true
    }
}

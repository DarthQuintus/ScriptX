import AppKit
import ScriptXKit
import SwiftUI

/// Versionsverlauf eines Scripts: ältere Fassungen ansehen, kopieren oder in den Editor übernehmen.
/// Übernehmen schreibt nichts – erst ⌘S sichert (und legt dabei den bisherigen Stand wieder im Verlauf ab).
struct HistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: AppModel
    @AppStorage(AppSettings.editorKey) private var showEditor = true
    let script: ScriptInfo

    @State private var versions: [ScriptHistory.Version] = []
    @State private var selected: ScriptHistory.Version?
    @State private var text = ""
    @State private var current = ""

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                List(versions, selection: $selected) { v in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.date.formatted(date: .abbreviated, time: .standard))
                        Text("\(v.reason.title) · \(ByteCountFormatter.string(fromByteCount: Int64(v.size), countStyle: .file))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(v)
                }
                .frame(minWidth: 200, idealWidth: 220, maxWidth: 300)
                .overlay {
                    if versions.isEmpty {
                        ContentUnavailableView("Noch keine Fassungen", systemImage: "clock.arrow.circlepath",
                                               description: Text("ScriptX legt eine Fassung ab, wenn du im Editor sicherst oder das Script löschst."))
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    if selected != nil {
                        Text(changes).font(.caption).foregroundStyle(.secondary).padding(8)
                        Divider()
                    }
                    ScrollView([.vertical, .horizontal]) {
                        Text(text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .topLeading).padding(10)
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                }
                .frame(minWidth: 360)
            }
            Divider()
            HStack {
                Text("Nur auf diesem Mac gespeichert, höchstens 100 Fassungen je Script.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Kopieren") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .disabled(selected == nil)
                Button("In den Editor übernehmen") { restore() }
                    .disabled(selected == nil || text == current)
                    .help("Ersetzt den Text im Editor – gesichert wird erst mit ⌘S")
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(minWidth: 720, minHeight: 440)
        .navigationTitle("Versionsverlauf – \(script.name)")
        .onAppear(perform: load)
        .onChange(of: selected) { _, v in text = (try? v?.text()) ?? "" }
    }

    /// „Gegenüber jetzt: +3 / −1 Zeilen“
    private var changes: String {
        let diff = text.components(separatedBy: "\n").difference(from: current.components(separatedBy: "\n"))
        if diff.isEmpty { return String(localized: "Gleich wie der aktuelle Stand") }
        return String(localized: "Gegenüber dem aktuellen Stand: +\(diff.insertions.count) / −\(diff.removals.count) Zeilen")
    }

    private func load() {
        versions = ScriptHistory.standard.versions(for: script.path)
        current = ScriptEditor.shared.text(script.path)
            ?? (try? ScriptDocument.readIfExists(script.path)).flatMap { $0.flatMap { String(data: $0, encoding: .utf8) } } ?? ""
        selected = versions.first
    }

    private func restore() {
        showEditor = true
        model.openInEditor(script)
        ScriptEditor.shared.replaceText(script.path, with: text)
        dismiss()
    }
}

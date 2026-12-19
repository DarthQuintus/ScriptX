import ScriptXKit
import SwiftUI

/// Fremde MCP-Server, die Scripts mit `MCPClient` nutzen (Einstellungen › KI). Nur der Nutzer trägt hier ein, nie ein Script.
struct MCPServersSection: View {
    @State private var servers = MCPServers.list
    @State private var editing: Draft?
    @State private var results: [String: CheckResult] = [:]
    @State private var removing: MCPServerConfig?
    @State private var error: String?

    struct Draft: Identifiable {
        let id = UUID()
        let old: MCPServerConfig?
    }

    private enum CheckResult: Equatable {
        case running, tools([String]), failed(String)
    }

    var body: some View {
        Section {
            ForEach(servers) { server in row(server) }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Button("Server hinzufügen …") { editing = Draft(old: nil) }
        } header: {
            Text("MCP-Server für Scripts")
        } footer: {
            Text("Scripts rufen mit new MCPClient(\"Name\") Werkzeuge dieser Server auf; ScriptX fragt je Script und Server einmal nach. Ein Server ist ein Programm mit deinen Rechten auf diesem Mac: Trage nur Server ein, denen du vertraust.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .sheet(item: $editing) { draft in
            MCPServerEditor(old: draft.old) { saved in
                // Die Freigaben galten für den alten Befehl.
                if let old = draft.old, old.command != saved.command { ScriptTrust.shared.forgetMCPServer(saved.name) }
                servers = MCPServers.list
                check(saved)
            }
        }
        .confirmationDialog("Server entfernen?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { server in
            Button("Entfernen", role: .destructive) { remove(server) }
        } message: { server in
            Text("„\(server.name)“ und seine Werte im Schlüsselbund werden gelöscht. Scripts können ihn dann nicht mehr nutzen.")
        }
    }

    private func row(_ server: MCPServerConfig) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(server.name)
                Spacer()
                Button("Prüfen") { check(server) }.disabled(results[server.name] == .running)
                Button("Bearbeiten …") { editing = Draft(old: server) }
                Button { removing = server } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain).help("Server entfernen").accessibilityLabel("Server entfernen")
            }
            Text(server.command).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
            switch results[server.name] {
            case .running:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Startet den Server – beim ersten Mal kann das dauern …").font(.caption).foregroundStyle(.secondary)
                }
            case .tools(let names):
                Label("Bereit, \(names.count) Werkzeuge", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                    .help(names.joined(separator: ", "))
            case .failed(let text):
                Text(text).font(.caption).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            case nil:
                EmptyView()
            }
        }
    }

    private func check(_ server: MCPServerConfig) {
        results[server.name] = .running
        Task {
            do {
                results[server.name] = .tools(try await MCPServers.test(server))
            } catch {
                results[server.name] = .failed(error.localizedDescription)
            }
        }
    }

    private func remove(_ server: MCPServerConfig) {
        do {
            try MCPServers.remove(server)
            ScriptTrust.shared.forgetMCPServer(server.name)
            results[server.name] = nil
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        servers = MCPServers.list
    }
}

/// Server eintragen oder ändern. Gespeicherte Werte zeigt das Fenster nicht an; ein leeres Feld lässt sie, wie sie sind.
private struct MCPServerEditor: View {
    private struct Variable: Identifiable {
        let id = UUID()
        var name = ""
        var value = ""
        var stored = false
    }

    let old: MCPServerConfig?
    let onSave: (MCPServerConfig) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var command: String
    @State private var variables: [Variable]
    @State private var error: String?

    init(old: MCPServerConfig?, onSave: @escaping (MCPServerConfig) -> Void) {
        self.old = old
        self.onSave = onSave
        _name = State(initialValue: old?.name ?? "")
        _command = State(initialValue: old?.command ?? "")
        _variables = State(initialValue: (old?.variables ?? []).map { Variable(name: $0, stored: true) })
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text(verbatim: "github")).disabled(old != nil)
                    TextField("Befehl", text: $command, prompt: Text(verbatim: "npx -y @modelcontextprotocol/server-github"), axis: .vertical)
                } footer: {
                    Text("Den Befehl nennt die Anleitung des Servers. ScriptX startet ihn ohne Shell; Variablen wie $HOME und Verkettungen gehen nicht.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    ForEach($variables) { $v in
                        HStack {
                            TextField("Variable", text: $v.name, prompt: Text(verbatim: "GITHUB_TOKEN")).labelsHidden().disabled(v.stored)
                            SecureField("Wert", text: $v.value, prompt: v.stored ? Text("unverändert") : Text("Wert")).labelsHidden()
                            Button { variables.removeAll { $0.id == v.id } } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.plain).help("Variable entfernen").accessibilityLabel("Variable entfernen")
                        }
                    }
                    Button("Variable hinzufügen") { variables.append(Variable()) }
                } header: {
                    Text("Umgebungsvariablen")
                } footer: {
                    Text("Für Schlüssel und Einstellungen des Servers. Die Werte liegen im Schlüsselbund; Scripts können sie nicht lesen.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            HStack {
                // Neben den Knöpfen statt im Formular: dort wäre die Meldung leicht außerhalb des sichtbaren Bereichs.
                if let error { Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sichern", action: save).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || command.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
        }
        .frame(width: 480, height: 400)
    }

    private func save() {
        let filled = variables.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty || !$0.value.isEmpty }
            .map { (name: $0.name.trimmingCharacters(in: .whitespaces), value: $0.value) }
        guard Set(filled.map(\.name)).count == filled.count else {
            error = String(localized: "Eine Variable kommt doppelt vor.")
            return
        }
        let config = MCPServerConfig(name: name.trimmingCharacters(in: .whitespaces), command: command.trimmingCharacters(in: .whitespacesAndNewlines),
                                     variables: filled.map(\.name))
        let values = Dictionary(uniqueKeysWithValues: filled.filter { !$0.value.isEmpty }.map { ($0.name, $0.value) })
        do {
            try MCPServers.save(config, values: values, replacing: old)
        } catch {
            self.error = error.localizedDescription
            return
        }
        onSave(config)
        dismiss()
    }
}

import AppKit
import ScriptXKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Allgemein", systemImage: "gearshape") }
            FolderSettings().tabItem { Label("Ordner", systemImage: "folder") }
            HotKeySettings().tabItem { Label("Tastenkürzel", systemImage: "keyboard") }
            KeychainSettings().tabItem { Label("Schlüsselbund", systemImage: "key") }
            AISettings().tabItem { Label("KI", systemImage: "sparkles") }
            SecuritySettings().tabItem { Label("Sicherheit", systemImage: "lock.shield") }
        }
        .frame(width: 520, height: 460)
    }
}

private struct GeneralSettings: View {
    @AppStorage(AppSettings.menuBarKey) private var showMenuBar = true
    @AppStorage(AppSettings.menuBarStyleKey) private var menuBarStyle = MenuBarStyle.list
    @State private var login = AppSettings.loginItem
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Bei der Anmeldung starten", isOn: Binding(get: { login == .enabled || login == .requiresApproval }, set: setLogin))
                if login == .requiresApproval {
                    HStack {
                        Text("macOS wartet noch auf deine Freigabe.").foregroundStyle(.orange)
                        Spacer()
                        Button("Anmeldeobjekte öffnen") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            } footer: {
                Text("ScriptX startet dann ohne Fenster und hält die Widgets auf dem Schreibtisch aktuell.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Symbol in der Menüleiste", isOn: $showMenuBar)
                Picker("Scripts darin zeigen als", selection: $menuBarStyle) {
                    Text("Symbol und Name").tag(MenuBarStyle.list)
                    Text("Nur Name").tag(MenuBarStyle.names)
                    Text("Kacheln").tag(MenuBarStyle.tiles)
                }
                .disabled(!showMenuBar)
            }
            UpdateSection()
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login = AppSettings.loginItem
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            try AppSettings.setLoginItem(on)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        login = AppSettings.loginItem
    }
}

private struct UpdateSection: View {
    @ObservedObject private var updates = Updates.shared

    var body: some View {
        Section {
            LabeledContent("Version") { Text(Updates.currentVersion).textSelection(.enabled) }
            HStack {
                status
                Spacer()
                Button("Nach Updates suchen") { Task { await updates.check() } }
                    .disabled(updates.state == .checking)
            }
        } header: {
            Text("Updates")
        } footer: {
            Text("Vergleicht die Version mit der neuesten auf GitHub. ScriptX sucht nie von selbst.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var status: some View {
        switch updates.state {
        case .idle:
            EmptyView()
        case .checking:
            ProgressView().controlSize(.small)
        case .upToDate:
            Label("ScriptX ist aktuell.", systemImage: "checkmark.circle").foregroundStyle(.green)
        case .available(let r):
            HStack {
                Label("Version \(r.version) ist verfügbar.", systemImage: "arrow.down.circle.fill").foregroundStyle(.blue)
                Button("Herunterladen") { NSWorkspace.shared.open(r.download) }
                Button("Was ist neu?") { NSWorkspace.shared.open(r.page) }.buttonStyle(.link)
            }
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(.orange).lineLimit(2)
        }
    }
}

private struct KeychainSettings: View {
    @EnvironmentObject var model: AppModel
    @State private var keys: [String] = []
    @State private var error: String?
    @State private var helperExists = false
    @State private var fileState = KeyTransfer.FileState.missing
    @State private var password = ""
    @State private var imported: [String]?
    @State private var confirmDelete: String?
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    private var folder: String { model.roots.icloud }

    var body: some View {
        Form {
            Section {
                if keys.isEmpty { Text("Noch keine Schlüssel.").foregroundStyle(.secondary) }
                ForEach(keys, id: \.self) { key in
                    HStack {
                        Text(key)
                        Spacer()
                        Button("Ändern …") { change(key) }
                        Button { confirmDelete = key } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).help("Löschen")
                    }
                }
                Button("Hinzufügen …", action: add)
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            } header: {
                Text("Schlüssel auf diesem Mac")
            } footer: {
                Text("Werte aus Keychain.set. Fehlt einem Script ein Schlüssel, fragt ScriptX danach.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                if !model.roots.isScriptableFolder {
                    Text("Das geht nur mit dem Scriptable-Ordner in iCloud Drive (Einstellungen › Ordner).").foregroundStyle(.orange)
                } else {
                    step(1, done: helperExists) {
                        if helperExists {
                            Text("Das Helfer-Script „\(KeyTransfer.helperName)“ liegt im Scriptable-Ordner.")
                        } else {
                            Button("Helfer-Script in den Scriptable-Ordner legen", action: installHelper)
                        }
                    }
                    step(2, done: fileState != .missing) {
                        Text("Starte es auf iPhone oder iPad in Scriptable und wähle ein Passwort. Es sucht die Schlüssel deiner Scripts und legt sie verschlüsselt in den Ordner.")
                    }
                    step(3, done: imported != nil) {
                        switch fileState {
                        case .missing:
                            Text("Noch keine Datei vom iPad.").foregroundStyle(.secondary)
                        case .downloading:
                            HStack { ProgressView().controlSize(.small); Text("Wird aus iCloud geladen …") }
                        case .ready:
                            HStack {
                                SecureField("Passwort", text: $password).onSubmit(importKeys)
                                Button("Einlesen", action: importKeys).disabled(password.isEmpty)
                            }
                        }
                    }
                    if let imported {
                        Text("Übernommen: \(imported.joined(separator: ", "))").foregroundStyle(.green)
                        if helperExists { Button("Helfer-Script wieder entfernen", action: removeHelper) }
                    }
                }
            } header: {
                Text("Vom iPad übertragen")
            } footer: {
                Text("Scriptable gleicht seinen Schlüsselbund nicht ab. So kommen alle Schlüssel auf einmal auf den Mac; die Datei wird nach dem Einlesen gelöscht.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onReceive(tick) { _ in refreshTransfer() }
        .confirmationDialog("Schlüssel löschen?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Löschen", role: .destructive) { if let k = confirmDelete { remove(k) } }
        } message: {
            Text("„\(confirmDelete ?? "")“ wird aus dem Schlüsselbund dieses Macs gelöscht. Scripts, die ihn brauchen, fragen dann wieder danach.")
        }
    }

    private func step(_ n: Int, done: Bool, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(n).circle").foregroundStyle(done ? .green : .secondary)
            VStack(alignment: .leading) { content() }
        }
    }

    private func refresh() {
        do { keys = try ScriptXKeychain.keys(); error = nil } catch { self.error = error.localizedDescription }
        refreshTransfer()
    }

    private func refreshTransfer() {
        helperExists = FileManager.default.fileExists(atPath: KeyTransfer.helperPath(in: folder))
        fileState = KeyTransfer.fileState(in: folder)
    }

    private func perform(_ action: () throws -> Void) {
        do { try action(); error = nil } catch { self.error = error.localizedDescription }
        refresh()
    }

    private func change(_ key: String) {
        guard let value = Secrets.enterValue(title: String(localized: "Neuer Wert für „\(key)“"), info: "") else { return }
        perform { try ScriptXKeychain.set(key, value) }
    }

    private func add() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Schlüssel hinzufügen")
        alert.informativeText = String(localized: "Name, wie ihn das Script bei Keychain.get verwendet.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Weiter"))
        alert.addButton(withTitle: String(localized: "Abbrechen"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let key = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return }
        change(key)
    }

    private func remove(_ key: String) { perform { try ScriptXKeychain.remove(key) } }

    private func installHelper() { perform { try KeyTransfer.installHelper(in: folder) } }

    private func removeHelper() { perform { try FileManager.default.removeItem(atPath: KeyTransfer.helperPath(in: folder)) } }

    private func importKeys() {
        guard !password.isEmpty else { return }
        perform {
            imported = try KeyTransfer.importFile(in: folder, password: password)
            password = ""
        }
    }
}

private struct SecuritySettings: View {
    @ObservedObject private var trust = ScriptTrust.shared
    @State private var confirmReset = false
    @State private var httpDomains = ScriptXSettings.httpExceptions
    @State private var newDomain = ""

    private func addDomain() {
        guard let domain = ScriptXSettings.httpDomain(from: newDomain) else { return }
        setDomains(httpDomains + [domain])
        newDomain = ""
    }

    private func setDomains(_ domains: [String]) {
        ScriptXSettings.httpExceptions = domains
        httpDomains = ScriptXSettings.httpExceptions
    }

    var body: some View {
        Form {
            Section {
                if trust.aiAllowed.isEmpty {
                    Text("Noch kein Script darf die KI nutzen.").foregroundStyle(.secondary)
                }
                ForEach(trust.aiAllowed.sorted(), id: \.self) { name in
                    HStack {
                        Text(name)
                        Spacer()
                        Button("Entziehen") { trust.setAI(false, for: name) }
                    }
                }
            } header: {
                Text("KI erlaubt für")
            } footer: {
                Text("Diese Scripts dürfen die KI über dein Abo fragen. Andere Scripts fragen vorher nach.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                if trust.mcpAllowed.isEmpty {
                    Text("Noch kein Script darf einen MCP-Server nutzen.").foregroundStyle(.secondary)
                }
                ForEach(trust.mcpAllowed.keys.sorted(), id: \.self) { name in
                    ForEach(trust.mcpAllowed[name] ?? [], id: \.self) { server in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(name)
                                Text(server).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Entziehen") { trust.setMCP(false, server: server, for: name) }
                        }
                    }
                }
            } header: {
                Text("MCP-Server erlaubt für")
            } footer: {
                Text("Diese Scripts dürfen alle Werkzeuge des genannten Servers aufrufen. Änderst du den Server, fragt ScriptX wieder nach.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                ForEach(httpDomains, id: \.self) { domain in
                    HStack {
                        Text(domain)
                        Spacer()
                        Button { setDomains(httpDomains.filter { $0 != domain }) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).help("Ausnahme entfernen").accessibilityLabel("Ausnahme entfernen")
                    }
                }
                HStack {
                    TextField("Domain", text: $newDomain, prompt: Text(verbatim: "example.com")).onSubmit(addDomain)
                    Button("Hinzufügen", action: addDomain).disabled(ScriptXSettings.httpDomain(from: newDomain) == nil)
                }
            } header: {
                Text("Ausnahmen für HTTP")
            } footer: {
                Text("Scripts laden sonst nur verschlüsselt (HTTPS). Für diese Domains, mit und ohne www., ist auch HTTP erlaubt. Andere im selben Netz können solche Abrufe mitlesen und verändern. Gilt für Request, nicht für WebView.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Bekannte Scripts") { Text("\(trust.trusted.count)") }
                Button("Rückfragen zurücksetzen …") { confirmReset = true }
            } header: {
                Text("Start von außen")
            } footer: {
                Text("Startet eine andere App, eine Webseite oder ein Kurzbefehl ein Script, das du in ScriptX noch nie ausgeführt hast, fragt ScriptX vorher nach. Ebenso beim ersten Start eines Scripts, das aus dem Internet geladen wurde.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Rückfragen zurücksetzen?", isPresented: $confirmReset) {
            Button("Zurücksetzen", role: .destructive) { trust.reset() }
        } message: {
            Text("ScriptX fragt dann bei jedem Script wieder nach, bevor es von außen startet, die KI oder einen MCP-Server nutzt.")
        }
    }
}

/// KI-Anbieter einrichten: oben die Wahl, darunter je Anbieter eine Zeile mit Zustand; Anleitung und Probeanfrage zum Aufklappen.
private struct AISettings: View {
    @State private var preferred = AIProviders.preferredID

    var body: some View {
        Form {
            Section {
                Picker("Scripts nutzen", selection: $preferred) {
                    ForEach(AIProviders.list) { Text($0.name).tag($0.id) }
                }
                .onChange(of: preferred) { _, id in AIProviders.preferredID = id }
            } footer: {
                Text("Gilt für new AI(); mit new AI(\"id\") wählt ein Script selbst. Ist der Anbieter nicht bereit, weicht ScriptX nicht auf einen anderen aus.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Anbieter") {
                ForEach(AIProviders.list) { AIProviderRow(provider: $0, isPreferred: $0.id == preferred) }
            }
            MCPSection()
            BuiltinToolsSection(tools: .shared)
            MCPServersSection()
        }
        .formStyle(.grouped)
    }
}

/// ScriptX als MCP-Server in KI-Apps eintragen: Werkzeuge laufender Scripts (AITools) für die Claude-App, Claude Code und Codex.
private struct MCPSection: View {
    @State private var entry = MCPSetup.claudeEntry()
    @State private var message: String?
    @State private var copied: String?
    @State private var showsOthers = false

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Claude-App")
                    Group {
                        if !MCPSetup.claudeAppFound() {
                            Text("Claude-App nicht gefunden")
                        } else if entry.current {
                            Label("Eingetragen", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else if entry.present {
                            Text("Eingetragen, aber mit einem anderen Programmpfad")
                        } else {
                            Text("Nicht eingetragen")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if entry.present {
                    Button("Entfernen") { change { try MCPSetup.removeFromClaude() } }
                }
                if !entry.current {
                    Button(entry.present ? "Aktualisieren" : "In Claude eintragen") { change { try MCPSetup.addToClaude() } }
                }
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            ExpandableRow(isExpanded: $showsOthers) {
                Text("Claude Code und Codex")
            } content: {
                VStack(alignment: .leading, spacing: 12) {
                    snippet(title: "Claude Code (Terminal)", text: MCPSetup.claudeCodeCommand, id: "claude")
                    snippet(title: "Codex (~/.codex/config.toml)", text: MCPSetup.codexSnippet, id: "codex")
                }
                .padding(.vertical, 6)
            }
        } header: {
            Text("Werkzeuge für KI-Apps (MCP)")
        } footer: {
            Text("Eingetragene KI-Apps können nur nutzen, was Scripts mit AITools anbieten (Werkzeuge, Ressourcen, Prompts), dazu die unten eingeschalteten Werkzeuge. Jeder Zugriff auf ein Script steht in dessen Konsole.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { entry = MCPSetup.claudeEntry() }
    }

    private func snippet(title: LocalizedStringKey, text: String, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Button(copied == id ? "Kopiert" : "Kopieren") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = id
                }
            }
            Text(text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .foregroundStyle(.secondary)
        }
    }

    private func change(_ action: () throws -> Void) {
        do {
            try action()
            message = String(localized: "Gespeichert. Die Claude-App übernimmt das nach einem Neustart.")
        } catch {
            message = String(localized: "Konnte die Einstellungen der Claude-App nicht ändern: \(error.localizedDescription)")
        }
        entry = MCPSetup.claudeEntry()
    }
}

/// Eingebaute Werkzeuge für KI-Apps; ohne Zutun des Nutzers alle aus.
private struct BuiltinToolsSection: View {
    @ObservedObject var tools: AppTools

    var body: some View {
        Section {
            toggle(.read, "Scripts lesen", "Liste, Quelltext und Nachschlagen in der Scriptable-API")
            toggle(.run, "Scripts ausführen", "Auch Widget-Vorschau und Konsole. ScriptX fragt beim ersten Mal und nach jeder Änderung des Scripts.")
            toggle(.write, "Änderungen vorschlagen", "ScriptX zeigt dir jede Änderung; gesichert wird erst, wenn du sie übernimmst.")
        } header: {
            Text("Scripts mit der KI schreiben (MCP)")
        } footer: {
            Text("Quelltexte, Konsole und Bilder gehen an die KI-App und damit an deren Hersteller – auch Schlüssel, die fest in einem Script stehen. Läuft ScriptX nicht, startet es beim Aufruf im Hintergrund.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func toggle(_ group: BuiltinTool.Group, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        Toggle(isOn: Binding(get: { tools.enabled.contains(group) }, set: { tools.set(group, enabled: $0) })) {
            Text(title)
            Text(detail)
        }
    }
}

/// Zeile zum Aufklappen. Bewusst ein Knopf statt DisclosureGroup: Den bedienen auch VoiceOver und andere Bedienhilfen
/// (das Dreieck einer DisclosureGroup im Formular reagiert dort nicht).
private struct ExpandableRow<Label: View, Content: View>: View {
    @Binding var isExpanded: Bool
    @ViewBuilder let label: Label
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 12)
                    label
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? Text("aufgeklappt") : Text("zugeklappt"))
            if isExpanded {
                content.padding(.leading, 20).padding(.top, 6)
            }
        }
    }
}

/// Ein Anbieter als Zeile: Name und Zustand auf einen Blick, Einzelheiten zum Aufklappen.
private struct AIProviderRow: View {
    let provider: AIProviders.Entry
    let isPreferred: Bool
    @State private var status: AIProviderStatus?
    @State private var checking = false
    @State private var expanded = false
    @State private var test: TestState = .idle
    @State private var testTask: Task<Void, Never>?
    @State private var chosenModel: String?

    private enum TestState: Equatable {
        case idle, running, answered(String), failed(String)
    }

    private var setup: AIProviderSetup { provider.setup }
    /// Schon einmal von selbst aufgeklappt (je Anbieter und Programmlauf).
    @MainActor private static var autoExpanded: Set<String> = []

    var body: some View {
        ExpandableRow(isExpanded: $expanded) {
            HStack(spacing: 8) {
                Text(provider.name)
                if isPreferred {
                    Text("verwendet").font(.caption).padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                }
                Spacer()
                summary
            }
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    stateLabel
                    Spacer()
                    Button("Erneut prüfen") { Task { await check() } }.disabled(checking)
                }
                if let status, status.state != .ready { steps(for: status.state) }
                if let status, status.state == .ready, !status.models.isEmpty { modelPicker(status.models) }
                if status?.state == .ready { testRow }
                about.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
        }
        .task {
            if status == nil {
                await check()
                // Der verwendete Anbieter ist nicht bereit: gleich zeigen, was fehlt – nur einmal, damit Zuklappen hält.
                if isPreferred, status?.state != .ready, Self.autoExpanded.insert(provider.id).inserted { expanded = true }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Zurück aus dem Terminal: gleich neu prüfen
            if status?.state != .ready { Task { await check() } }
        }
        .onDisappear { testTask?.cancel() }
    }

    /// Zustand in einem Wort, rechts in der Zeile.
    @ViewBuilder private var summary: some View {
        if checking || status == nil {
            ProgressView().controlSize(.small)
        } else if let status {
            let (text, color): (LocalizedStringKey, Color) = switch status.state {
            case .ready: ("Bereit", .green)
            case .notInstalled: ("Nicht installiert", .orange)
            case .notLoggedIn: ("Nicht angemeldet", .orange)
            case .wrongLogin: ("Ohne Abo angemeldet", .orange)
            case .broken: ("Startet nicht", .red)
            case .notRunning: ("Läuft nicht", .orange)
            case .noModel: ("Kein Modell", .orange)
            }
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(text).foregroundStyle(.secondary)
            }
            .font(.callout)
        }
    }

    @ViewBuilder private var about: some View {
        if setup.builtIn {
            Text("Teil von macOS: kein Konto, kein Abo, nichts verlässt den Rechner. Das Modell ist klein und taugt für kurze Aufgaben; als einziger Anbieter ruft es Werkzeuge des Scripts auf (ai.tools).")
        } else if setup.local {
            Text("Läuft auf deinem Mac: kein Konto, kein Abo, nichts verlässt den Rechner. Kleine Modelle sind schnell, aber deutlich schwächer als Claude oder ChatGPT.")
        } else {
            Text("ScriptX startet \(setup.program) mit deiner eigenen Anmeldung und nutzt nur dein Abo (\(setup.subscription)), nie API-Schlüssel. Was ein Script mitschickt, geht an \(setup.vendor).")
        }
    }

    @ViewBuilder private var stateLabel: some View {
        if checking || status == nil {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Prüfe \(setup.program) …").foregroundStyle(.secondary)
            }
        } else if let status {
            switch status.state {
            case .ready:
                VStack(alignment: .leading, spacing: 2) {
                    if let plan = status.plan {
                        Label("Bereit – Abo: \(plan.capitalized)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Label("Bereit", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    if let location = status.location {
                        Text(location).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            case .notInstalled:
                Label("\(setup.program) ist nicht installiert.", systemImage: "xmark.circle").foregroundStyle(.orange)
            case .notLoggedIn:
                Label("\(setup.program) ist nicht angemeldet.", systemImage: "person.crop.circle.badge.exclamationmark").foregroundStyle(.orange)
            case .wrongLogin:
                Label("\(setup.program) ist nicht mit einem Abo angemeldet.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            case .broken:
                Label("\(setup.program) lässt sich nicht starten.", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            case .notRunning:
                Label("\(setup.program) läuft nicht.", systemImage: "pause.circle").foregroundStyle(.orange)
            case .noModel:
                Label("\(setup.program) hat noch kein Modell.", systemImage: "shippingbox").foregroundStyle(.orange)
            }
        }
    }

    /// Anleitung: nur die Schritte, die noch fehlen.
    @ViewBuilder private func steps(for state: AIProviderState) -> some View {
        if setup.builtIn {
            builtInSteps(for: state)
        } else {
            installSteps(for: state)
        }
    }

    /// Teil des Systems (Apple Intelligence): nichts zu installieren, nur einschalten oder warten.
    @ViewBuilder private func builtInSteps(for state: AIProviderState) -> some View {
        if let reason = status?.reason {
            Text(reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if state == .notLoggedIn {
            VStack(alignment: .leading, spacing: 6) {
                Text(setup.loginTitle ?? "").fontWeight(.medium)
                Text(setup.loginHint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack {
            if state == .notLoggedIn || state == .noModel, let url = URL(string: setup.loginCommand) {
                Button("Systemeinstellungen öffnen") { NSWorkspace.shared.open(url) }
            }
            Button("Anleitung von \(setup.vendor)") { NSWorkspace.shared.open(setup.guide) }.buttonStyle(.link)
            Spacer()
        }
    }

    @ViewBuilder private func installSteps(for state: AIProviderState) -> some View {
        if state == .notInstalled || state == .broken {
            step(1, String(localized: "\(setup.program) installieren"),
                 String(localized: "Im Terminal ausführen. ScriptX sucht das Programm hier: \(setup.locations.joined(separator: ", "))"),
                 command: setup.installCommand)
        }
        let installing = state == .notInstalled || state == .broken
        if let start = setup.startCommand, installing || state == .notRunning {
            step(installing ? 2 : 1, String(localized: "\(setup.program) starten"),
                 String(localized: "Die App öffnen (oder im Terminal ausführen). Sie läuft dann in der Menüleiste."), command: start)
        }
        let before = (installing ? 1 : 0) + (setup.startCommand != nil && (installing || state == .notRunning) ? 1 : 0)
        step(before + 1, setup.loginTitle ?? String(localized: "Mit dem Abo anmelden"), setup.loginHint,
             command: setup.loginCommand)
        HStack {
            Button("Terminal öffnen") { openTerminal() }
            Button("Anleitung von \(setup.vendor)") { NSWorkspace.shared.open(setup.guide) }.buttonStyle(.link)
            Spacer()
        }
        Text("Danach hierher zurückkehren; ScriptX prüft dann von selbst neu.").font(.caption).foregroundStyle(.secondary)
    }

    private func step(_ number: Int, _ title: String, _ detail: String, command: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(number). \(title)").fontWeight(.medium)
            Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(command).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.12)))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                } label: {
                    Label("Kopieren", systemImage: "doc.on.doc")
                }
            }
        }
    }

    /// Modell für `new AI()` ohne `ai.model` (lokale Anbieter)
    private func modelPicker(_ models: [String]) -> some View {
        Picker("Modell", selection: Binding(
            get: { AIProviders.preferredModel(for: provider.id).flatMap { models.contains($0) ? $0 : nil } ?? models[0] },
            set: { AIProviders.setPreferredModel($0, for: provider.id); chosenModel = $0 })) {
            ForEach(models, id: \.self) { Text($0).tag($0) }
        }
        .id(chosenModel)
    }

    @ViewBuilder private var testRow: some View {
        HStack(alignment: .firstTextBaseline) {
            switch test {
            case .idle:
                Text("Eine kurze Frage schicken, um alles zu prüfen.").font(.caption).foregroundStyle(.secondary)
            case .running:
                ProgressView().controlSize(.small)
                Text("Warte auf die Antwort …").font(.caption).foregroundStyle(.secondary)
            case .answered(let text):
                Label("Antwort: \(text)", systemImage: "checkmark.bubble").foregroundStyle(.green).lineLimit(2)
            case .failed(let message):
                Text(message).font(.caption).foregroundStyle(.red).lineLimit(3)
            }
            Spacer()
            if test == .running {
                Button("Abbrechen") { testTask?.cancel() }
            } else {
                Button("Probeanfrage") { runTest() }
            }
        }
    }

    private func check() async {
        checking = true
        status = await AIProviders.status(of: provider.id)
        checking = false
    }

    private func runTest() {
        test = .running
        testTask = Task {
            do {
                let answer = try await AIProviders.test(provider.id)
                test = .answered(answer.isEmpty ? "–" : answer)
            } catch let error as AIProviderError where error.code == "cancelled" {
                test = .idle
            } catch {
                test = .failed(error.localizedDescription)
            }
        }
    }

    private func openTerminal() {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
            ?? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

private struct FolderSettings: View {
    @EnvironmentObject var model: AppModel
    @State private var bookmarks = ScriptXSettings.bookmarks
    @State private var newName = ""

    private var scriptableExists: Bool { FileManager.default.fileExists(atPath: ScriptXRoots.scriptableICloudFolder) }

    var body: some View {
        Form {
            Section("Scripts-Ordner") {
                LabeledContent(model.roots.isScriptableFolder ? "Scriptable (iCloud Drive)" : "Eigener Ordner") {
                    Text(model.roots.icloud).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
                HStack {
                    Button("Ändern …") {
                        if let path = FolderPicker.choose() {
                            // Wird der Scriptable-Ordner selbst gewählt, gilt die Voreinstellung.
                            model.setFolder(ScriptXRoots.clean(path) == ScriptXRoots.clean(ScriptXRoots.scriptableICloudFolder) ? nil : path)
                        }
                    }
                    if !model.roots.isScriptableFolder {
                        Button("Scriptable-Ordner verwenden (empfohlen)") { model.setFolder(nil) }.disabled(!scriptableExists)
                    }
                }
                if !model.roots.isScriptableFolder {
                    FolderHint()
                    if !scriptableExists {
                        Text("Der Scriptable-Ordner ist noch nicht da: Installiere Scriptable auf dem iPhone oder iPad und öffne es einmal.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            Section {
                ForEach(bookmarks.sorted { $0.key < $1.key }, id: \.key) { name, path in
                    HStack {
                        Text(name)
                        Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { set(name, nil) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).help("Lesezeichen entfernen")
                    }
                }
                HStack {
                    TextField("Name", text: $newName)
                    Button("Datei oder Ordner wählen …", action: add).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Lesezeichen")
            } footer: {
                Text("Für Scripts, die Dateien über FileManager.bookmarkedPath(\"Name\") öffnen.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("Typen für VS Code in den Scripts-Ordner legen …") { VSCodeTypes.offerInstall(into: model.roots.icloud) }
            } header: {
                Text("VS Code und andere Editoren")
            } footer: {
                Text("Legt scriptable.d.ts und jsconfig.json in den Scripts-Ordner. Dann kennt VS Code die Scriptable-Klassen und schlägt Methoden vor. Ist das der Scriptable-Ordner, liegen sie auch auf dem iPad – Scripts sind dort nur die .js-Dateien.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        guard p.runModal() == .OK, let path = p.url?.path else { return }
        set(newName.trimmingCharacters(in: .whitespaces), path)
        newName = ""
    }

    private func set(_ name: String, _ path: String?) {
        bookmarks[name] = path
        ScriptXSettings.bookmarks = bookmarks
    }
}

private struct HotKeySettings: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var hotKeys = HotKeyCenter.shared

    var body: some View {
        Form {
            Section {
                ForEach(model.scripts) { script in
                    HStack {
                        ScriptIcon(script: script, size: 20)
                        Text(script.name).lineLimit(1)
                        Spacer()
                        if hotKeys.failed.contains(script.name) {
                            Text("schon vergeben").font(.caption).foregroundStyle(.orange)
                        }
                        HotKeyRecorder(script: script.name)
                    }
                }
            } footer: {
                Text("Die Kürzel gelten überall, solange ScriptX läuft.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Knopf zum Aufnehmen: klicken, Tasten drücken. Esc bricht ab, ⌫ entfernt das Kürzel.
private struct HotKeyRecorder: View {
    let script: String
    @ObservedObject private var hotKeys = HotKeyCenter.shared
    @State private var monitor: Any?

    var body: some View {
        Button(monitor != nil ? String(localized: "Tasten drücken …") : hotKeys.keys[script]?.label ?? String(localized: "Aufnehmen")) {
            monitor == nil ? begin() : end()
        }
        .help("Klicken und Tasten drücken – Esc bricht ab, ⌫ entfernt das Kürzel")
        .onDisappear { if monitor != nil { end() } }
    }

    private func begin() {
        hotKeys.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 53: end() // Esc
            case 51 where event.modifierFlags.intersection([.command, .option, .control]).isEmpty: // ⌫
                end()
                hotKeys.set(nil, for: script)
            default:
                if let k = HotKey(event: event) {
                    end()
                    hotKeys.set(k, for: script)
                } else {
                    NSSound.beep()
                }
            }
            return nil
        }
    }

    private func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hotKeys.register()
    }
}

/// Wie das ScriptX-Symbol in der Menüleiste seine Scripts zeigt (Einstellungen › Allgemein).
enum MenuBarStyle: String, CaseIterable {
    /// Menü: Kachel-Symbol und Name
    case list
    /// Menü: nur der Name
    case names
    /// Fenster mit kleinen Kacheln wie in der Übersicht
    case tiles
}

/// Menü des Symbols in der Menüleiste.
struct MenuBarMenu: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var hotKeys = HotKeyCenter.shared
    @ObservedObject private var icons = IconStore.shared
    @AppStorage(AppSettings.menuBarStyleKey) private var style = MenuBarStyle.list
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // Anordnung wie in der Übersicht
        ForEach(model.arrangedGroups, id: \.group.id) { group, scripts in
            if let title = group.title {
                Section(title) { entries(scripts) }
            } else {
                entries(scripts)
            }
        }
        Divider()
        Button("Widgets aktualisieren") { model.widgets.refreshNow() }
        Button("ScriptX öffnen") { model.showMainWindow() }
        Button("Einstellungen …") {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        Divider()
        Button("ScriptX beenden") { NSApp.terminate(nil) }
    }

    private func entries(_ scripts: [ScriptInfo]) -> some View {
        ForEach(scripts) { script in
            if model.running.contains(script.path) {
                Button { model.stop(script) } label: {
                    Label("\(script.name) stoppen", systemImage: "stop.circle")
                }
                .labelStyle(.titleAndIcon)
            } else {
                let title = script.name + (hotKeys.keys[script.name].map { "   \($0.label)" } ?? "")
                if style == .names {
                    Button(title) { model.run(script) }
                } else {
                    Button { model.run(script) } label: {
                        Label { Text(title) } icon: { Image(nsImage: MenuIcon.image(for: script)) }
                    }
                    .labelStyle(.titleAndIcon) // sonst blendet das Menü das Bild aus
                }
            }
        }
    }
}

/// Kachel-Symbol eines Scripts als kleines Bild für Menüs (16 pt, wie die Symbole anderer Apps im Menü).
@MainActor
enum MenuIcon {
    static func image(for script: ScriptInfo, size: CGFloat = 16) -> NSImage {
        let renderer = ImageRenderer(content: ScriptIcon(script: script, size: size))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage(size: NSSize(width: size, height: size))
        image.size = NSSize(width: size, height: size)
        return image
    }
}

/// Fenster am Symbol in der Menüleiste: kleine Kacheln, ein Klick startet das Script (Stil `.tiles`).
struct MenuBarTiles: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openSettings) private var openSettings
    private static let columns = Array(repeating: GridItem(.fixed(92), spacing: 8), count: 3)

    var body: some View {
        VStack(spacing: 0) {
            if model.scripts.isEmpty {
                Text("Keine Scripts").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(24)
            } else {
                ScrollView {
                    LazyVGrid(columns: Self.columns, spacing: 8) {
                        // Anordnung wie in der Übersicht
                        ForEach(model.arrangedGroups, id: \.group.id) { group, scripts in
                            Section {
                                ForEach(scripts) { MiniTile(script: $0) }
                            } header: {
                                if let title = group.title {
                                    Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 4)
                                        .accessibilityAddTraits(.isHeader)
                                }
                            }
                        }
                    }
                    .padding(12)
                }
                .frame(maxHeight: 380)
                .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack(spacing: 14) {
                bar("Widgets aktualisieren", "arrow.clockwise") { model.widgets.refreshNow() }
                bar("ScriptX öffnen", "macwindow") { model.showMainWindow() }
                bar("Einstellungen …", "gearshape") {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                Spacer()
                bar("ScriptX beenden", "power") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .frame(width: 316)
    }

    private func bar(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
            .help(Text(title))
            .accessibilityLabel(Text(title))
    }
}

/// Kleine Kachel im Menüleisten-Fenster.
private struct MiniTile: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var icons = IconStore.shared
    @ObservedObject private var hotKeys = HotKeyCenter.shared
    let script: ScriptInfo

    private var isRunning: Bool { model.running.contains(script.path) }

    var body: some View {
        let color = icons.textColor(for: script)
        Button { isRunning ? model.stop(script) : model.run(script) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    if let image = icons.image(for: script.name) {
                        Image(nsImage: image).resizable().interpolation(.high).frame(width: 22, height: 22)
                    } else {
                        Image(systemName: Glyphs.filledSymbol(for: script.iconGlyph)).font(.system(size: 15, weight: .semibold))
                    }
                    Spacer(minLength: 0)
                    if isRunning {
                        Image(systemName: "stop.fill").font(.system(size: 10, weight: .bold))
                    }
                }
                Spacer(minLength: 0)
                Text(script.name).font(.system(size: 11, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }
            .foregroundStyle(color)
            .padding(8)
            .frame(width: 92, height: 68, alignment: .leading)
            .background {
                Color(hex: icons.tileColor(for: script))
                    .overlay(LinearGradient(colors: [.white.opacity(0.16), .clear, .black.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(isRunning ? 0.75 : 1)
        }
        .buttonStyle(.plain)
        .help(isRunning ? String(localized: "\(script.name) stoppen")
              : script.name + (hotKeys.keys[script.name].map { " (\($0.label))" } ?? ""))
        .accessibilityLabel(isRunning ? String(localized: "\(script.name) stoppen") : String(localized: "\(script.name) ausführen"))
    }
}

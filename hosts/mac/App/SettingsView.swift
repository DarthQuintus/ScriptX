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

    var body: some View {
        Form {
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
            Text("ScriptX fragt dann bei jedem Script wieder nach, bevor es von außen startet oder die KI nutzt.")
        }
    }
}

/// KI-Anbieter einrichten: Zustand, Anleitung je Anbieter, Probeanfrage, erlaubte Scripts.
private struct AISettings: View {
    @ObservedObject private var trust = ScriptTrust.shared
    @State private var preferred = AIProviders.preferredID

    var body: some View {
        Form {
            Section {
                Picker("Verwendeter Anbieter", selection: $preferred) {
                    ForEach(AIProviders.list) { Text($0.name).tag($0.id) }
                }
                .onChange(of: preferred) { _, id in AIProviders.preferredID = id }
            } header: {
                Text("Auswahl")
            } footer: {
                Text("Scripts mit new AI() nutzen diesen Anbieter; mit new AI(\"id\") wählt ein Script selbst. Ist der gewählte nicht bereit, weicht ScriptX nicht auf einen anderen aus – die Anfragen gingen sonst an einen anderen Hersteller.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(AIProviders.list) { AIProviderSection(provider: $0, isPreferred: $0.id == preferred) }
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
            MCPSection()
        }
        .formStyle(.grouped)
    }
}

/// ScriptX als MCP-Server in KI-Apps eintragen: Werkzeuge laufender Scripts (AITools) für die Claude-App, Claude Code und Codex.
private struct MCPSection: View {
    @State private var entry = MCPSetup.claudeEntry()
    @State private var message: String?
    @State private var copied: String?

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
            snippet(title: "Claude Code (Terminal)", text: MCPSetup.claudeCodeCommand, id: "claude")
            snippet(title: "Codex (~/.codex/config.toml)", text: MCPSetup.codexSnippet, id: "codex")
        } header: {
            Text("Werkzeuge für KI-Apps (MCP)")
        } footer: {
            Text("Scripts mit AITools bieten Werkzeuge an, solange sie laufen – etwa „Inhalt lesen“ oder „Änderung vorschlagen“. Eine KI-App, in der ScriptX eingetragen ist, kann sie dann aufrufen. Sie sieht nur, was ein Script ausdrücklich anbietet; jeder Aufruf steht in der Konsole (Netzanfragen einblenden).")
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

private struct AIProviderSection: View {
    let provider: AIProviders.Entry
    let isPreferred: Bool
    @State private var status: AIProviderStatus?
    @State private var checking = false
    @State private var test: TestState = .idle
    @State private var testTask: Task<Void, Never>?
    @State private var chosenModel: String?

    private enum TestState: Equatable {
        case idle, running, answered(String), failed(String)
    }

    private var setup: AIProviderSetup { provider.setup }

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                stateLabel
                Spacer()
                Button("Erneut prüfen") { Task { await check() } }.disabled(checking)
            }
            if let status, status.state != .ready { steps(for: status.state) }
            if let status, status.state == .ready, !status.models.isEmpty { modelPicker(status.models) }
            if status?.state == .ready { testRow }
        } header: {
            HStack {
                Text(provider.name)
                if isPreferred {
                    Text("verwendet").font(.caption).padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                }
            }
        } footer: {
            Group {
                if setup.builtIn {
                    Text("Teil von macOS: kein Konto, kein Abo, nichts verlässt den Rechner. Das Modell ist klein und taugt für kurze Aufgaben; als einziger Anbieter ruft es Werkzeuge des Scripts auf (ai.tools).")
                } else if setup.local {
                    Text("Läuft auf deinem Mac: kein Konto, kein Abo, nichts verlässt den Rechner. Kleine Modelle sind schnell, aber deutlich schwächer als Claude oder ChatGPT.")
                } else {
                    Text("ScriptX startet \(setup.program) mit deiner eigenen Anmeldung und nutzt nur dein Abo (\(setup.subscription)), nie API-Schlüssel. Was ein Script mitschickt, geht an \(setup.vendor).")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .task { if status == nil { await check() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Zurück aus dem Terminal: gleich neu prüfen
            if status?.state != .ready { Task { await check() } }
        }
        .onDisappear { testTask?.cancel() }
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

/// Menü des Symbols in der Menüleiste.
struct MenuBarMenu: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var hotKeys = HotKeyCenter.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ForEach(model.scripts) { script in
            if model.running.contains(script.path) {
                Button("\(script.name) stoppen") { model.stop(script) }
            } else {
                Button(script.name + (hotKeys.keys[script.name].map { "   \($0.label)" } ?? "")) { model.run(script) }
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
}

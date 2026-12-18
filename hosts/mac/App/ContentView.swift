import ScriptXKit
import ScriptXWidgetKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if model.folderMissing { WelcomeView() } else { scripts }
        }
        .sheet(isPresented: $model.showNewScript) { NewScriptSheet() }
        .alert(model.sectionPrompt?.section == nil ? String(localized: "Neuer Abschnitt") : String(localized: "Abschnitt umbenennen"),
               isPresented: Binding(get: { model.sectionPrompt != nil }, set: { if !$0 { model.sectionPrompt = nil } }),
               presenting: model.sectionPrompt) { p in
            TextField("Name", text: $model.sectionTitle)
            Button(p.section == nil ? String(localized: "Anlegen") : String(localized: "Umbenennen")) { model.finishSectionPrompt(p) }
                .keyboardShortcut(.defaultAction)
            Button("Abbrechen", role: .cancel) {}
        } message: { p in
            if let script = p.script { Text("„\(script)“ kommt in den neuen Abschnitt.") }
        }
    }

    private var scripts: some View {
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            if let script = model.selectedScript {
                ScriptDetail(script: script)
            } else if model.page == .gallery {
                GalleryView()
            } else if model.page == .deleted {
                DeletedScriptsView()
            } else {
                ScriptGrid()
            }
        }
        .sheet(item: $model.lookScript) { ScriptLookSheet(script: $0) }
        .sheet(item: $model.historyScript) { HistorySheet(script: $0) }
        .sheet(item: $model.reportScript) { ReportSheet(script: $0) }
        .sheet(item: $model.automationScript) { AutomationSheet(script: $0) }
        .confirmationDialog(model.scriptToDelete.map { Text("„\($0.name)“ in den Papierkorb legen?") } ?? Text(verbatim: ""),
                            isPresented: Binding(get: { model.scriptToDelete != nil }, set: { if !$0 { model.scriptToDelete = nil } }),
                            presenting: model.scriptToDelete) { script in
            Button("In den Papierkorb legen", role: .destructive) { model.deleteScript(script) }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            if model.roots.isScriptableFolder {
                Text("Der Scriptable-Ordner ist mit iPhone und iPad geteilt – dort verschwindet das Script ebenfalls. Eine Kopie bleibt im Versionsverlauf von ScriptX auf diesem Mac.")
            } else {
                Text("Eine Kopie bleibt im Versionsverlauf von ScriptX auf diesem Mac.")
            }
        }
    }
}

// MARK: - Seitenleiste

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let sections = model.layout.arranged(model.scripts.map(\.name)).sections
        // Beim Bearbeiten ist nichts ausgewählt: Ein Klick auf eine schon ausgewählte Zeile würde nicht gemeldet.
        List(selection: Binding(get: { model.page == .editor ? nil : model.page }, set: { if let p = $0 { model.page = p } })) {
            Section {
                Label("Alle Scripts", systemImage: "square.on.square").badge(model.scripts.count).tag(AppModel.Page.scripts)
                Label("Galerie", systemImage: "square.grid.2x2").tag(AppModel.Page.gallery)
                Label("Zuletzt gelöscht", systemImage: "trash").tag(AppModel.Page.deleted)
            } header: {
                Text(model.roots.isScriptableFolder ? "iCloud · Scriptable" : (model.roots.icloud as NSString).lastPathComponent)
            }
            // Eigene Abschnitte wie die Ordner in der Kurzbefehle-App
            if !sections.isEmpty {
                Section("Abschnitte") {
                    ForEach(sections) { section in
                        Label(section.title, systemImage: "folder").badge(section.scripts.count)
                            .tag(AppModel.Page.section(section.id))
                            .contextMenu { SectionMenuItems(section: section) }
                    }
                }
            }
        }
    }
}

struct ScriptIcon: View {
    let script: ScriptInfo
    let size: CGFloat
    @ObservedObject private var icons = IconStore.shared

    var body: some View {
        if let image = icons.image(for: script.name) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            scriptableIcon
        }
    }

    private var scriptableIcon: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(Color(hex: icons.tileColor(for: script)))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: Glyphs.symbol(for: script.iconGlyph))
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(icons.textColor(for: script))
            }
    }
}

// MARK: - Detail

struct ScriptDetail: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(AppSettings.editorKey) private var showEditor = true
    let script: ScriptInfo

    private var isRunning: Bool { model.running.contains(script.path) }
    private var entries: [LogEntry] { model.logs[script.path] ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            header
            DesktopWidgetsBar(script: script)
            Divider()
            if showEditor {
                VSplitView {
                    EditorPane(path: script.path)
                        .frame(maxWidth: .infinity, minHeight: 120, idealHeight: 400, maxHeight: .infinity)
                        .layoutPriority(1)
                    console
                        .frame(maxWidth: .infinity, minHeight: 70, idealHeight: 150, maxHeight: .infinity)
                }
            } else {
                console
            }
        }
        .navigationTitle(script.name)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { model.page = model.overviewPage } label: { Label("Zurück zur Übersicht", systemImage: "chevron.left") }
                    .help("Zurück zur Übersicht")
            }
        }
    }

    private var console: some View {
        ConsoleView(entries: entries, onLine: { line in
            showEditor = true
            // Der Editor erscheint erst mit dem nächsten Durchlauf.
            DispatchQueue.main.async { ScriptEditor.shared.goToLine(line) }
        }, onReport: { model.reportScript = script })
    }

    private var header: some View {
        HStack(spacing: 14) {
            ScriptIconButton(script: script)
            VStack(alignment: .leading, spacing: 3) {
                Text(script.name).font(.title2.weight(.semibold)).lineLimit(1)
                Text(script.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled)
                status
            }
            Spacer()
            Menu {
                ForEach([WidgetFamilyName.small, .medium, .large, .extraLarge], id: \.self) { f in
                    Button(f.title) { model.previewWidget(script, family: f) }
                }
            } label: {
                Label("Widget", systemImage: "square.text.square")
            }
            .fixedSize()
            .help("Script wie im Widget laufen lassen und das Widget anzeigen")
            .disabled(isRunning)
            Toggle(isOn: $showEditor) { Label("Editor", systemImage: "pencil") }
                .toggleStyle(.button)
                .help("Editor ein- und ausblenden (⌘E)")
            Menu {
                Button("Versionsverlauf …") { model.historyScript = script }
                Button("Fehlerbericht kopieren …") { model.reportScript = script }
                Divider()
                Button("Aussehen …") { model.lookScript = script }
                Button("Im Finder zeigen") { model.revealInFinder(script) }
                Divider()
                Button("In den Papierkorb legen …") { model.scriptToDelete = script }
            } label: {
                Label("Mehr", systemImage: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Verlauf, Fehlerbericht, Löschen")
            if isRunning {
                Button { model.stop(script) } label: {
                    Label("Stoppen", systemImage: "stop.fill").frame(minWidth: 90)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .keyboardShortcut(".", modifiers: .command)
            } else {
                Button { model.run(script) } label: {
                    Label("Ausführen", systemImage: "play.fill").frame(minWidth: 90)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("r", modifiers: .command)
            }
        }
        .padding(16)
    }

    @ViewBuilder private var status: some View {
        if isRunning {
            Text("läuft …").font(.caption).foregroundStyle(.secondary)
        } else if let r = model.lastResult[script.path] {
            if r.ok {
                Label("Fertig", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
            } else {
                Label("\(r.errorName ?? "Fehler")\(r.errorLine.map { " in Zeile \($0)" } ?? "")",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red).lineLimit(1)
                    .onTapGesture {
                        if showEditor, let line = r.errorLine { ScriptEditor.shared.goToLine(line) }
                    }
            }
        }
    }
}

/// Widgets dieses Scripts auf dem Schreibtisch: Größe, Parameter, Stand.
struct DesktopWidgetsBar: View {
    @EnvironmentObject var widgets: WidgetScheduler
    let script: ScriptInfo

    var body: some View {
        let list = widgets.widgets(for: script)
        if !list.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "menubar.dock.rectangle").foregroundStyle(.secondary)
                ForEach(list, id: \.self) { r in
                    status(r)
                }
                Spacer()
                Button("Jetzt aktualisieren") { widgets.refreshNow(script: script.name) }
                    .controlSize(.small)
            }
            .font(.caption)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    @ViewBuilder private func status(_ r: WidgetRequest) -> some View {
        let name = WidgetFamilyName(rawValue: r.family)?.title ?? r.family
        let label = name + (r.parameter.map { " „\($0)“" } ?? "")
        if widgets.running.contains(r) {
            Label(label + ": " + String(localized: "läuft …"), systemImage: "arrow.triangle.2.circlepath")
        } else if let s = widgets.snapshots[r] {
            if let e = s.error {
                Label(label + ": " + e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).lineLimit(1)
                    .help(e)
            } else {
                Label(label + ": " + s.updated.formatted(date: .omitted, time: .shortened), systemImage: "checkmark.circle")
                    .help("Nächster Lauf: \(s.nextUpdate.formatted(date: .omitted, time: .shortened))")
            }
        } else {
            Label(label, systemImage: "circle.dashed")
        }
    }
}

struct ConsoleView: View {
    let entries: [LogEntry]
    /// Klick auf „Zeile N“ eines Fehlers
    var onLine: ((Int) -> Void)?
    var onReport: (() -> Void)?
    @AppStorage("consoleShowsNetwork") private var showsNetwork = true
    @AppStorage("consoleShowsTime") private var showsTime = false
    @AppStorage("consoleOnlyProblems") private var onlyProblems = false

    private var shown: [LogEntry] {
        entries.filter { e in
            if e.level == .network { return showsNetwork && !onlyProblems }
            return !onlyProblems || e.level != .log
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider()
            list
        }
    }

    private var bar: some View {
        HStack(spacing: 12) {
            Text("Konsole").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if onlyProblems {
                Text("nur Warnungen und Fehler").font(.caption).foregroundStyle(.orange)
            }
            Spacer()
            Menu {
                Toggle("Nur Warnungen und Fehler", isOn: $onlyProblems)
                Toggle("Netzanfragen", isOn: $showsNetwork).disabled(onlyProblems)
                Toggle("Uhrzeit", isOn: $showsTime)
            } label: {
                Label("Anzeigen", systemImage: "line.3.horizontal.decrease.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Was die Konsole zeigt")
            if let onReport {
                Button("Bericht kopieren …", action: onReport)
                    .help("Fehlerbericht für ein GitHub-Issue zusammenstellen")
            }
        }
        .controlSize(.small)
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if entries.isEmpty {
                        Text("Konsole – Ausgaben von console.log erscheinen hier. ⌘R startet das Script.")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 4)
                    }
                    ForEach(shown) { entry in
                        row(entry).id(entry.id)
                    }
                }
                .font(.system(.body, design: .monospaced))
                .padding(12)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: entries.last?.id) { _, _ in
                if let last = shown.last?.id { withAnimation(.linear(duration: 0.1)) { proxy.scrollTo(last, anchor: .bottom) } }
            }
        }
    }

    private func row(_ entry: LogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if showsTime {
                Text(entry.date, format: Self.time).foregroundStyle(.tertiary)
            }
            if entry.level == .network {
                Image(systemName: "arrow.up.arrow.down").font(.caption).foregroundStyle(.secondary)
                    .accessibilityLabel("Netzanfrage")
            }
            Text(entry.text)
                .foregroundStyle(color(for: entry))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            if let line = entry.line, let onLine {
                Button("Zeile \(line)") { onLine(line) }
                    .buttonStyle(.link)
                    .font(.caption)
                    .help("Im Editor zu Zeile \(line) springen")
            }
        }
    }

    private static let time = Date.FormatStyle(date: .omitted, time: .standard).secondFraction(.fractional(3))

    private func color(for entry: LogEntry) -> Color {
        switch entry.level {
        case .error: return .red
        case .warn: return .orange
        case .network: return .secondary
        case .log: return entry.text.hasPrefix("▶︎") || entry.text.hasPrefix("■") ? .secondary : .primary
        }
    }
}

// MARK: - Helfer

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }

    /// „#RRGGBB“
    var hexString: String? {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        func part(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(c.redComponent), part(c.greenComponent), part(c.blueComponent))
    }
}

/// Scriptable nutzt Font-Awesome-Namen; hier die häufigsten als SF Symbols, sonst ein neutrales Symbol.
enum Glyphs {
    static let map: [String: String] = [
        "magic": "wand.and.stars", "cube": "cube", "search-dollar": "magnifyingglass.circle", "search": "magnifyingglass",
        "calendar": "calendar", "calendar-alt": "calendar", "clock": "clock", "hourglass": "hourglass", "stopwatch": "stopwatch",
        "heart": "heart", "star": "star", "sun": "sun.max", "moon": "moon", "cloud": "cloud", "cloud-sun": "cloud.sun",
        "bolt": "bolt", "fire": "flame", "leaf": "leaf", "music": "music.note", "book": "book", "book-open": "book",
        "code": "chevron.left.forwardslash.chevron.right", "terminal": "terminal", "globe": "globe", "home": "house",
        "chart-line": "chart.line.uptrend.xyaxis", "chart-bar": "chart.bar", "chart-pie": "chart.pie",
        "dollar-sign": "dollarsign", "euro-sign": "eurosign", "coins": "dollarsign.circle", "wallet": "wallet.pass",
        "utensils": "fork.knife", "apple-alt": "carrot", "carrot": "carrot", "file": "doc", "file-alt": "doc.text",
        "image": "photo", "camera": "camera", "bell": "bell", "car": "car", "bus": "bus", "train": "tram",
        "plane": "airplane", "bicycle": "bicycle", "user": "person", "users": "person.2", "envelope": "envelope",
        "phone": "phone", "map": "map", "map-marker-alt": "mappin", "list": "list.bullet", "tasks": "checklist",
        "check": "checkmark", "check-circle": "checkmark.circle", "cog": "gearshape", "cogs": "gearshape.2",
        "tools": "wrench.and.screwdriver", "wrench": "wrench", "battery-full": "battery.100", "wifi": "wifi",
        "thermometer-half": "thermometer.medium", "running": "figure.run", "walking": "figure.walk",
        "dumbbell": "dumbbell", "heartbeat": "heart.text.square", "gift": "gift", "birthday-cake": "birthday.cake",
        "tv": "tv", "film": "film", "gamepad": "gamecontroller", "shopping-cart": "cart", "newspaper": "newspaper",
        "graduation-cap": "graduationcap", "briefcase": "briefcase", "key": "key", "lock": "lock", "print": "printer",
        "rocket": "airplane.departure", "flask": "flask", "lightbulb": "lightbulb", "tint": "drop", "water": "water.waves",
        "paw": "pawprint", "tree": "tree", "mountain": "mountain.2", "umbrella": "umbrella", "snowflake": "snowflake",
    ]

    static func symbol(for glyph: String?) -> String {
        glyph.flatMap { map[$0] } ?? "doc.text"
    }

    /// Gefüllte Fassung für die Kacheln, wo es eine gibt.
    static func filledSymbol(for glyph: String?) -> String {
        let name = symbol(for: glyph)
        return NSImage(systemSymbolName: name + ".fill", accessibilityDescription: nil) == nil ? name : name + ".fill"
    }
}

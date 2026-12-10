import ScriptXKit
import ScriptXWidgetKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            ScriptList()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            if let script = model.selectedScript {
                ScriptDetail(script: script)
            } else if model.loadError == nil {
                ContentUnavailableView("Kein Script ausgewählt", systemImage: "curlybraces",
                                       description: Text("Wähle links ein Script aus."))
            } else {
                Color.clear
            }
        }
    }
}

// MARK: - Liste

struct ScriptList: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if let error = model.loadError {
                VStack(spacing: 12) {
                    Image(systemName: "icloud.slash").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Scripts-Ordner nicht lesbar").font(.headline)
                    Text(error).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Text(model.roots.icloud).font(.caption2.monospaced()).foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center).textSelection(.enabled)
                    Button("Erneut versuchen") { model.reload() }
                }
                .padding()
            } else {
                List(selection: $model.selection) {
                    Section {
                        ForEach(model.scripts) { script in
                            ScriptRow(script: script, running: model.running.contains(script.path))
                                .tag(script.id)
                                .contextMenu {
                                    Button("Ausführen") { model.run(script) }
                                    Button("Bearbeiten") { model.openInEditor(script) }
                                    ExternalEditorButtons(path: script.path)
                                    Button("Im Finder zeigen") { model.revealInFinder(script) }
                                }
                        }
                    } header: {
                        Text("iCloud · Scriptable")
                    }
                }
                .overlay {
                    if model.scripts.isEmpty && !model.isLoading {
                        ContentUnavailableView("Keine Scripts", systemImage: "doc.text",
                                               description: Text("Im Scripts-Ordner liegen keine .js-Dateien."))
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem {
                Button { model.reload() } label: { Label("Neu laden", systemImage: "arrow.clockwise") }
                    .help("Liste neu laden (⇧⌘L)")
            }
            ToolbarItem {
                Button { model.openScriptsFolder() } label: { Label("Ordner öffnen", systemImage: "folder") }
                    .help("Scripts-Ordner im Finder öffnen")
            }
        }
    }
}

struct ScriptRow: View {
    let script: ScriptInfo
    let running: Bool
    @ObservedObject private var editor = ScriptEditor.shared

    var body: some View {
        HStack(spacing: 10) {
            ScriptIcon(script: script, size: 26)
            Text(script.name).lineLimit(1)
            Spacer()
            if editor.isDirty(script.path) {
                Circle().fill(.secondary).frame(width: 7, height: 7).help("Ungesicherte Änderungen (⌘S)")
            }
            if running { ProgressView().controlSize(.small) }
        }
        .padding(.vertical, 2)
    }
}

struct ScriptIcon: View {
    let script: ScriptInfo
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(Color(hex: script.colorHex))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: Glyphs.symbol(for: script.iconGlyph))
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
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
                    ConsoleView(entries: entries)
                        .frame(maxWidth: .infinity, minHeight: 70, idealHeight: 150, maxHeight: .infinity)
                }
            } else {
                ConsoleView(entries: entries)
            }
        }
        .navigationTitle(script.name)
    }

    private var header: some View {
        HStack(spacing: 14) {
            ScriptIcon(script: script, size: 44)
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
            Button { model.clearLog(for: script) } label: { Label("Konsole leeren", systemImage: "trash").labelStyle(.iconOnly) }
                .help("Konsole leeren (⌘K)")
                .disabled(entries.isEmpty)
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
            Label(label + ": läuft …", systemImage: "arrow.triangle.2.circlepath")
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

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if entries.isEmpty {
                        Text("Konsole – Ausgaben von console.log erscheinen hier. ⌘R startet das Script.")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 4)
                    }
                    ForEach(entries) { entry in
                        Text(entry.text)
                            .foregroundStyle(color(for: entry))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .id(entry.id)
                    }
                }
                .font(.system(.body, design: .monospaced))
                .padding(12)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: entries.last?.id) { _, last in
                if let last { withAnimation(.linear(duration: 0.1)) { proxy.scrollTo(last, anchor: .bottom) } }
            }
        }
    }

    private func color(for entry: LogEntry) -> Color {
        switch entry.level {
        case .error: return .red
        case .warn: return .orange
        case .log: return entry.text.hasPrefix("▶︎") ? .secondary : .primary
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
}

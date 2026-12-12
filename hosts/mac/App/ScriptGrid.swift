import ScriptXKit
import SwiftUI

/// „Alle Scripts“: Kacheln wie in Scriptable. Ein Klick startet das Script, der Stift oben rechts öffnet es.
/// Reihenfolge und Abschnitte legt der Nutzer selbst fest: Kacheln ziehen wie auf dem Home-Bildschirm (`ScriptLayout`).
struct ScriptGrid: View {
    @EnvironmentObject var model: AppModel
    @State private var search = ""
    /// Script, dessen Kachel gerade gezogen wird.
    @State private var dragging: String?
    @State private var prompt: SectionPrompt?
    @State private var promptTitle = ""

    private var searching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    private var found: [ScriptInfo] {
        let s = search.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? model.scripts : model.scripts.filter { $0.name.localizedStandardContains(s) }
    }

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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                grid
            }
        }
        .navigationTitle("Alle Scripts")
        .modifier(HidesToolbarTitle())
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { AppSettings.openSettings() } label: { Label("Einstellungen", systemImage: "gearshape") }
                    .help("Einstellungen (⌘,)")
            }
            ToolbarItem {
                Button { model.reload() } label: { Label("Neu laden", systemImage: "arrow.clockwise") }
                    .help("Scripts neu laden (⇧⌘L)")
            }
            ToolbarItem {
                Button { model.openScriptsFolder() } label: { Label("Ordner öffnen", systemImage: "folder") }
                    .help("Scripts-Ordner im Finder öffnen")
            }
            ToolbarItem {
                Menu {
                    Button("Neuer Abschnitt …") { askForSection(SectionPrompt()) }
                    Button("Scripts ohne Abschnitt nach Name sortieren") { model.changeLayout { $0.sortByName(nil) } }
                } label: {
                    Label("Anordnen", systemImage: "square.grid.2x2")
                }
                .help("Abschnitte und Reihenfolge – Kacheln lassen sich auch ziehen")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { model.newScript() } label: { Label("Neues Script", systemImage: "plus") }
                    .help("Neues Script (⌘N)")
            }
        }
        .alert(prompt?.section == nil ? String(localized: "Neuer Abschnitt") : String(localized: "Abschnitt umbenennen"),
               isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } }), presenting: prompt) { p in
            TextField("Name", text: $promptTitle)
            Button(p.section == nil ? String(localized: "Anlegen") : String(localized: "Umbenennen")) { finish(p) }
                .keyboardShortcut(.defaultAction)
            Button("Abbrechen", role: .cancel) {}
        } message: { p in
            if let script = p.script { Text("„\(script)“ kommt in den neuen Abschnitt.") }
        }
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Alle Scripts").font(.largeTitle.bold())
                SearchField(text: $search, prompt: String(localized: "Scripts suchen"))
                if searching {
                    tiles(found.map(\.name), reorder: false)
                } else {
                    arrangedTiles
                }
            }
            .padding(24)
        }
        // Ein abgebrochenes Ziehen meldet SwiftUI nicht: Sobald die Maus wieder ohne Taste darüberfährt, ist es vorbei.
        .onContinuousHover { phase in
            if case .active = phase, dragging != nil, NSEvent.pressedMouseButtons == 0 { dragging = nil }
        }
        .overlay {
            if model.scripts.isEmpty && !model.isLoading {
                ContentUnavailableView {
                    Label("Keine Scripts", systemImage: "doc.text")
                } description: {
                    Text("Im Scripts-Ordner liegen noch keine Scripts.")
                } actions: {
                    Button("Neues Script …") { model.newScript() }
                }
            } else if found.isEmpty && !model.scripts.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
    }

    @ViewBuilder private var arrangedTiles: some View {
        let layout = model.layout.arranged(model.scripts.map(\.name))
        // Scripts ohne Abschnitt: oben, ohne Überschrift. Ist die Gruppe leer, zeigt sie sich nur beim Ziehen als Ablage.
        if !layout.loose.isEmpty {
            tiles(layout.loose, reorder: true)
                .onDrop(of: [.text], delegate: SectionDropDelegate(section: nil, dragging: $dragging, model: model))
        } else if dragging != nil && !layout.sections.isEmpty {
            DropPlaceholder(text: String(localized: "Hierher ziehen, um es aus dem Abschnitt zu nehmen"))
                .onDrop(of: [.text], delegate: SectionDropDelegate(section: nil, dragging: $dragging, model: model))
        }
        ForEach(layout.sections) { section in
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(section: section, isFirst: section.id == layout.sections.first?.id,
                              isLast: section.id == layout.sections.last?.id) {
                    promptTitle = section.title
                    prompt = SectionPrompt(section: section.id)
                }
                if !section.collapsed {
                    if section.scripts.isEmpty {
                        DropPlaceholder(text: String(localized: "Leer – Kacheln hierher ziehen oder über „Verschieben nach“ einordnen"))
                    } else {
                        tiles(section.scripts, reorder: true)
                    }
                }
            }
            .padding(.top, 8)
            .contentShape(Rectangle())
            .onDrop(of: [.text], delegate: SectionDropDelegate(section: section.id, dragging: $dragging, model: model))
        }
    }

    private func tiles(_ names: [String], reorder: Bool) -> some View {
        let byName = Dictionary(model.scripts.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 14)], spacing: 14) {
            ForEach(names, id: \.self) { name in
                if let script = byName[name] {
                    ScriptTile(script: script, arrangement: TileArrangement(
                        reorder: reorder, dragging: $dragging,
                        newSection: { askForSection(SectionPrompt(script: $0)) }))
                }
            }
        }
    }

    private func askForSection(_ p: SectionPrompt) {
        promptTitle = ""
        prompt = p
    }

    private func finish(_ p: SectionPrompt) {
        let title = promptTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = p.section {
            if !title.isEmpty { model.changeLayout { $0.rename(id, to: title) } }
        } else {
            let name = title.isEmpty ? String(localized: "Neuer Abschnitt") : title
            withAnimation { model.changeLayout { $0.addSection(title: name, with: p.script.map { [$0] } ?? []) } }
        }
        prompt = nil
    }
}

/// Abschnitt anlegen (ohne `section`), optional gleich mit einem Script, oder umbenennen.
private struct SectionPrompt: Identifiable {
    let id = UUID()
    var section: UUID?
    var script: String?
}

/// Überschrift eines Abschnitts mit Auf-/Zuklappen und Menü.
private struct SectionHeader: View {
    @EnvironmentObject var model: AppModel
    let section: ScriptLayout.Section
    let isFirst: Bool
    let isLast: Bool
    let rename: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.snappy) { model.changeLayout { $0.setCollapsed(section.id, !section.collapsed) } }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(section.collapsed ? 0 : 90))
                    Text(section.title).font(.title2.bold())
                    if section.collapsed {
                        Text("\(section.scripts.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(section.collapsed ? String(localized: "Aufklappen") : String(localized: "Zuklappen"))
            .accessibilityLabel(section.title)
            .accessibilityValue(section.collapsed ? String(localized: "zugeklappt") : String(localized: "aufgeklappt"))
            Spacer()
            Menu { items } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Abschnitt bearbeiten")
                .accessibilityLabel("Abschnitt „\(section.title)“ bearbeiten")
        }
        .contextMenu { items }
    }

    @ViewBuilder private var items: some View {
        Button("Umbenennen …", action: rename)
        Button("Nach oben") { withAnimation { model.changeLayout { $0.moveSection(section.id, by: -1) } } }.disabled(isFirst)
        Button("Nach unten") { withAnimation { model.changeLayout { $0.moveSection(section.id, by: 1) } } }.disabled(isLast)
        Button("Nach Name sortieren") { withAnimation { model.changeLayout { $0.sortByName(section.id) } } }
        Divider()
        Button("Abschnitt auflösen") { withAnimation { model.changeLayout { $0.removeSection(section.id) } } }
            .help("Die Scripts bleiben erhalten und stehen danach ohne Abschnitt oben.")
    }
}

/// Gestrichelte Ablage für einen leeren Abschnitt.
private struct DropPlaceholder: View {
    let text: String

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 70)
            .background(RoundedRectangle(cornerRadius: TileFace.radius, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])).foregroundStyle(.tertiary))
    }
}

/// Kachel über einen Abschnitt gezogen (Lücke, Überschrift, leere Ablage): ans Ende dieses Abschnitts.
private struct SectionDropDelegate: DropDelegate {
    let section: UUID?
    @Binding var dragging: String?
    let model: AppModel

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }

    func dropEntered(info: DropInfo) {
        guard let name = dragging, model.layout.section(of: name) != section else { return }
        withAnimation(.snappy) { model.changeLayout { $0.move(name, to: section) } }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

/// Was eine Kachel zum Anordnen braucht.
struct TileArrangement {
    /// Ziehen ordnet um (nicht während der Suche).
    var reorder: Bool
    @Binding var dragging: String?
    var newSection: (String) -> Void
}

/// Kachel gezogen: an die Stelle der Kachel darunter rücken. Bilddateien setzen wie bisher das Symbol.
private struct TileDropDelegate: DropDelegate {
    let name: String
    let arrangement: TileArrangement?
    @Binding var targeted: Bool
    let model: AppModel

    private var dragged: String? { arrangement?.reorder == true ? arrangement?.dragging : nil }

    func validateDrop(info: DropInfo) -> Bool {
        dragged != nil || (arrangement?.dragging == nil && info.hasItemsConforming(to: [.fileURL]))
    }

    func dropEntered(info: DropInfo) {
        if let d = dragged {
            if d != name { withAnimation(.snappy) { model.changeLayout { $0.move(d, onto: name) } } }
        } else if arrangement?.dragging == nil, info.hasItemsConforming(to: [.fileURL]) {
            targeted = true
        }
    }

    func dropExited(info: DropInfo) { targeted = false }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: dragged != nil ? .move : .copy) }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        if dragged != nil {
            arrangement?.dragging = nil
            return true
        }
        guard let provider = info.itemProviders(for: [.fileURL]).first else { return false }
        let script = name
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            DispatchQueue.main.async { _ = IconStore.shared.use(url, for: script) }
        }
        return true
    }
}

/// Die große Überschrift steht schon im Inhalt, wie in Scriptable – in der Titelleiste nicht noch einmal
/// (der Fenstertitel bleibt fürs Fenster-Menü). Erst ab macOS 15.
private struct HidesToolbarTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) { content.toolbar(removing: .title) } else { content }
    }
}

struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Suche leeren")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Capsule().fill(.quaternary.opacity(0.6)))
    }
}

// MARK: - Kachel

struct ScriptTile: View {
    @EnvironmentObject var model: AppModel
    let script: ScriptInfo
    var arrangement: TileArrangement?
    @ObservedObject private var editor = ScriptEditor.shared
    @ObservedObject private var icons = IconStore.shared
    @State private var hovering = false
    @State private var targeted = false
    /// „Fertig“ nur kurz nach dem Lauf zeigen; Fehler bleiben stehen.
    @State private var showsDone = false

    private var isRunning: Bool { model.running.contains(script.path) }

    var body: some View {
        Button { model.run(script) } label: {
            TileFace(script: script).overlay(alignment: .bottomTrailing) { badge.padding(12) }
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel("\(script.name) ausführen")
        .overlay(alignment: .topTrailing) { buttons.padding(10) }
        .overlay { if targeted { RoundedRectangle(cornerRadius: TileFace.radius, style: .continuous).stroke(Color.accentColor, lineWidth: 4) } }
        .shadow(color: .black.opacity(hovering ? 0.25 : 0), radius: 8, y: 3)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .opacity(arrangement?.dragging == script.name ? 0.35 : 1)
        .modifier(TileDrag(script: script, arrangement: arrangement))
        .onDrop(of: [.text, .fileURL], delegate: TileDropDelegate(name: script.name, arrangement: arrangement, targeted: $targeted, model: model))
        .contextMenu {
            Button("Ausführen") { model.run(script) }
            Button("Bearbeiten") { model.openInEditor(script) }
            Button("Aussehen …") { model.lookScript = script }
            Button("Automatisch ausführen …") { model.automationScript = script }
            if let arrangement { MoveToSectionMenu(script: script.name, newSection: arrangement.newSection) }
            Divider()
            ShareLink(item: SharedScript(script: script), preview: SharePreview(script.name)) { Text("Teilen") }
            Button("Exportieren …") { ScriptSharing.exportWithPanel(script) }
            Divider()
            ExternalEditorButtons(path: script.path)
            Button("Im Finder zeigen") { model.revealInFinder(script) }
            Button("Versionsverlauf …") { model.historyScript = script }
            Divider()
            Button("In den Papierkorb legen …") { model.scriptToDelete = script }
        }
        .help(help)
        .onChange(of: model.lastFinished[script.path]) { _, finished in
            guard let finished else { showsDone = false; return }
            showsDone = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                if model.lastFinished[script.path] == finished { withAnimation { showsDone = false } }
            }
        }
    }

    private var help: String {
        if let r = model.lastResult[script.path], !r.ok { return [r.errorName, r.errorMessage].compactMap { $0 }.joined(separator: ": ") }
        return script.name
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            if isRunning {
                RoundTileButton(symbol: "stop.fill", label: String(localized: "\(script.name) stoppen"), script: script) { model.stop(script) }
            }
            RoundTileButton(symbol: "pencil", label: String(localized: "\(script.name) bearbeiten"), script: script) { model.openInEditor(script) }
        }
    }

    /// Unten rechts: läuft, Fehler, fertig, ungesichert.
    @ViewBuilder private var badge: some View {
        let color = icons.textColor(for: script)
        HStack(spacing: 6) {
            if editor.isDirty(script.path) {
                Circle().fill(color).frame(width: 7, height: 7).help("Ungesicherte Änderungen (⌘S)")
            }
            if isRunning {
                ProgressView().controlSize(.small).tint(color).environment(\.colorScheme, color == .white ? .dark : .light)
            } else if let r = model.lastResult[script.path], !r.ok || showsDone {
                Image(systemName: r.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(color)
                    .accessibilityLabel(r.ok ? "Fertig" : "Fehler")
                    .transition(.opacity)
            }
        }
    }
}

/// Kachel ziehen, um sie umzuordnen (nicht während der Suche).
private struct TileDrag: ViewModifier {
    let script: ScriptInfo
    let arrangement: TileArrangement?

    func body(content: Content) -> some View {
        if let arrangement, arrangement.reorder {
            content.onDrag {
                arrangement.dragging = script.name
                return NSItemProvider(object: script.name as NSString)
            } preview: {
                TileFace(script: script).frame(width: 170)
            }
        } else {
            content
        }
    }
}

/// Kontextmenü „Verschieben nach“: Abschnitt wählen oder neu anlegen.
private struct MoveToSectionMenu: View {
    @EnvironmentObject var model: AppModel
    let script: String
    let newSection: (String) -> Void

    var body: some View {
        let current = model.layout.section(of: script)
        Menu("Verschieben nach") {
            Button("Ohne Abschnitt") { withAnimation { model.changeLayout { $0.move(script, to: nil) } } }
                .disabled(current == nil)
            if !model.layout.sections.isEmpty { Divider() }
            ForEach(model.layout.sections) { section in
                Button(section.title) { withAnimation { model.changeLayout { $0.move(script, to: section.id) } } }
                    .disabled(current == section.id)
            }
            Divider()
            Button("Neuer Abschnitt …") { newSection(script) }
        }
    }
}

/// Kleiner runder Knopf auf einer Kachel.
private struct RoundTileButton: View {
    let symbol: String
    let label: String
    let script: ScriptInfo
    let action: () -> Void
    @ObservedObject private var icons = IconStore.shared
    @State private var hovering = false

    var body: some View {
        let color = icons.textColor(for: script)
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(Circle().fill(color.opacity(hovering ? 0.45 : 0.25)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Aussehen einer Kachel: Farbverlauf, Symbol, Name.
struct TileFace: View {
    static let radius: CGFloat = 20
    let script: ScriptInfo
    @ObservedObject private var icons = IconStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            icon.frame(height: 40, alignment: .topLeading)
            Spacer(minLength: 0)
            Text(script.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(icons.textColor(for: script))
                .lineLimit(2).multilineTextAlignment(.leading)
                .padding(.trailing, 22) // dort steht, ob das Script läuft
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 118)
        .background {
            Color(hex: icons.tileColor(for: script))
                .overlay(LinearGradient(colors: [.white.opacity(0.16), .clear, .black.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
    }

    @ViewBuilder private var icon: some View {
        if let image = icons.image(for: script.name) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: 40, height: 40)
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        } else {
            Image(systemName: Glyphs.filledSymbol(for: script.iconGlyph)).font(.system(size: 25, weight: .semibold))
                .foregroundStyle(icons.textColor(for: script))
        }
    }
}

// MARK: - Aussehen

/// Farbe und Symbol einer Kachel wählen.
struct ScriptLookSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var icons = IconStore.shared
    let script: ScriptInfo

    static let palette: [(name: String, hex: String)] = [
        ("Rot", "#F03A3A"), ("Pink", "#F23058"), ("Orange", "#F5862A"), ("Gelb", "#EDB900"), ("Hellgrün", "#9CC435"),
        ("Grün", "#34B858"), ("Türkis", "#00B0B9"), ("Hellblau", "#00AEDB"), ("Blau", "#0A7EF0"), ("Indigo", "#5A50E0"),
        ("Violett", "#BB30D5"), ("Braun", "#A07855"), ("Grau", "#8E8E93"), ("Dunkelgrau", "#33363F"),
    ]

    var body: some View {
        let chosen = icons.chosenColor(for: script.name)
        VStack(alignment: .leading, spacing: 16) {
            TileFace(script: script).frame(width: 190).frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 10) {
                Text("Farbe").font(.headline)
                Toggle(isOn: Binding(get: { chosen == nil }, set: { icons.setColor($0 ? nil : icons.tileColor(for: script), for: script.name) })) {
                    Text("Automatisch")
                    Text(icons.image(for: script.name) != nil ? "Passend zum eigenen Symbol" : "Wie in Scriptable – mit eigenem Symbol passend dazu")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 10), count: 7), alignment: .leading, spacing: 10) {
                    ForEach(Self.palette, id: \.hex) { c in
                        Button { icons.setColor(c.hex, for: script.name) } label: {
                            Circle().fill(Color(hex: c.hex)).frame(width: 30, height: 30)
                                .overlay { if chosen == c.hex { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white) } }
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: String.LocalizationValue(c.name)))
                        .accessibilityLabel(String(localized: String.LocalizationValue(c.name)))
                        .accessibilityAddTraits(chosen == c.hex ? .isSelected : [])
                    }
                }
                ColorPicker("Eigene Farbe", selection: Binding(get: { Color(hex: icons.tileColor(for: script)) }, set: { color in
                    if let hex = color.hexString { icons.setColor(hex, for: script.name) }
                }), supportsOpacity: false)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Symbol").font(.headline)
                ScriptIconActions(script: script)
            }
            HStack {
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 320)
        .onDisappear { if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.close() } }
    }
}

/// „Zuletzt gelöscht“: Scripts, von denen der Versionsverlauf noch eine Fassung hat.
struct DeletedScriptsView: View {
    @EnvironmentObject var model: AppModel
    @State private var deleted: [(path: String, latest: ScriptHistory.Version)] = []

    var body: some View {
        Group {
            if deleted.isEmpty {
                ContentUnavailableView {
                    Label("Keine gelöschten Scripts", systemImage: "trash")
                } description: {
                    Text("Scripts, die du in ScriptX in den Papierkorb legst, lassen sich hier wiederherstellen.")
                }
            } else {
                List {
                    Section {
                        ForEach(deleted, id: \.path) { d in
                            HStack {
                                Image(systemName: "doc.text").foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Self.name(d.path))
                                    Text("Letzte Fassung vom \(d.latest.date.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Wiederherstellen") { model.restoreDeleted(path: d.path, version: d.latest); refresh() }
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        Text("Die letzte Fassung kommt aus dem Versionsverlauf von ScriptX auf diesem Mac.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Zuletzt gelöscht")
        .onAppear(perform: refresh)
        .onChange(of: model.scripts) { _, _ in refresh() }
    }

    private static func name(_ path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    private func refresh() { deleted = ScriptHistory.standard.deletedScripts(inFolder: model.roots.icloud) }
}

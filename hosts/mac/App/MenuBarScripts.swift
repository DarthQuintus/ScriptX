import AppKit
import ScriptXKit
import ScriptXWidgetKit

/// Scripts in der Menüleiste (Abrundung 8), ähnlich SwiftBar: je Script ein eigener Eintrag mit Text, Symbol und Menü.
/// Das Script läuft im Hintergrund mit config.runsInMenuBar und setzt ScriptX.setMenuBar(…) – oder ein Widget,
/// aus dessen Texten der Kern den Eintrag baut. Ein gewählter Menüeintrag mit `action` startet es erneut (args.menuBarAction).
@MainActor
final class MenuBarScripts: ObservableObject {
    static let key = "menuBarScripts"

    /// Scripts (Namen), die in der Menüleiste stehen – in der Reihenfolge des Einschaltens.
    @Published private(set) var names: [String]
    @Published private(set) var errors: [String: String] = [:]

    private var items: [String: NSStatusItem] = [:]
    private var content: [String: MenuBarContent] = [:]
    private var next: [String: Date] = [:]
    private var busy: Set<String> = []
    private var timer: Timer?
    private let defaults = UserDefaults.standard

    init() {
        names = defaults.stringArray(forKey: Self.key) ?? []
    }

    func contains(_ name: String) -> Bool { names.contains(name) }

    func set(_ name: String, enabled: Bool) {
        guard enabled != contains(name) else { return }
        if enabled {
            names.append(name)
            if timer != nil { add(name); refresh(name) }
        } else {
            names.removeAll { $0 == name }
            remove(item: name)
        }
        defaults.set(names, forKey: Self.key)
    }

    /// Script gelöscht: Eintrag entfernen.
    func forget(_ name: String) { set(name, enabled: false) }

    func start() {
        guard timer == nil else { return }
        for name in names { add(name); refresh(name) }
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        let now = Date()
        for name in names where !busy.contains(name) && (next[name] ?? .distantPast) <= now { refresh(name) }
    }

    /// Script jetzt laufen lassen; `action` = Kennung des gewählten Menüeintrags.
    func refresh(_ name: String, action: String? = nil) {
        guard !busy.contains(name) else { return }
        busy.insert(name)
        var options = RunOptions()
        options.menuBar = true
        options.menuBarAction = action
        Task {
            let result = await AppModel.shared.runAutomatically(named: name, options: options)
            self.finish(name, result)
        }
    }

    private func finish(_ name: String, _ result: RunResult) {
        busy.remove(name)
        guard contains(name) else { return }
        let now = Date()
        if let menu = result.menuBar {
            content[name] = menu
            errors[name] = nil
        } else if result.ok {
            errors[name] = String(localized: "Das Script hat nichts für die Menüleiste gesetzt – ScriptX.setMenuBar(…) oder Script.setWidget(…) aufrufen.")
        } else if !result.wasCancelled {
            errors[name] = [result.errorName, result.errorMessage].compactMap { $0 }.joined(separator: ": ")
        }
        next[name] = content[name]?.nextRefresh(after: now) ?? now.addingTimeInterval(MenuBarContent.defaultInterval)
        render(name)
    }

    // MARK: Anzeige

    private func add(_ name: String) {
        guard items[name] == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "ScriptX.menuBar." + name
        items[name] = item
        render(name)
    }

    private func remove(item name: String) {
        if let item = items.removeValue(forKey: name) { NSStatusBar.system.removeStatusItem(item) }
        content[name] = nil
        errors[name] = nil
        next[name] = nil
    }

    private func render(_ name: String) {
        guard let item = items[name], let button = item.button else { return }
        let menu = content[name]
        var title = menu?.displayTitle() ?? ""
        if title.count > 60 { title = String(title.prefix(59)) + "…" }
        var symbol = menu?.symbol
        if errors[name] != nil && menu == nil { symbol = "exclamationmark.triangle" }
        if title.isEmpty && symbol == nil { title = name }
        button.title = title
        button.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: name) }
        button.image?.isTemplate = true
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.toolTip = errors[name] ?? name
        item.menu = buildMenu(name, menu)
    }

    private func buildMenu(_ name: String, _ menu: MenuBarContent?) -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        if let error = errors[name] {
            let e = NSMenuItem(title: error, action: nil, keyEquivalent: "")
            e.isEnabled = false
            e.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            m.addItem(e)
            m.addItem(.separator())
        }
        for i in menu?.items ?? [] { m.addItem(menuItem(i, script: name)) }
        if !(menu?.items.isEmpty ?? true) { m.addItem(.separator()) }
        m.addItem(ClosureMenuItem(title: String(localized: "Aktualisieren")) { [weak self] in self?.refresh(name) })
        m.addItem(ClosureMenuItem(title: String(localized: "„\(name)“ bearbeiten")) {
            let model = AppModel.shared
            if let path = model.roots.scriptPath(named: name) { model.openInEditor(path: path) }
        })
        m.addItem(ClosureMenuItem(title: String(localized: "Aus der Menüleiste entfernen")) { [weak self] in self?.set(name, enabled: false) })
        return m
    }

    private func menuItem(_ i: MenuBarItem, script: String) -> NSMenuItem {
        if i.separator { return .separator() }
        let title = i.date.map { MenuBarContent.format(date: $0, style: i.style) } ?? i.title
        let item: NSMenuItem
        if let action = i.action {
            item = ClosureMenuItem(title: title) { [weak self] in self?.refresh(script, action: action) }
        } else if let url = i.url {
            item = ClosureMenuItem(title: title) { Self.open(url) }
        } else {
            item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        }
        if let s = i.symbol { item.image = NSImage(systemSymbolName: s, accessibilityDescription: nil) }
        item.state = i.checked ? .on : .off
        item.isEnabled = !i.disabled
        if let sub = i.items {
            let submenu = NSMenu()
            submenu.autoenablesItems = false
            for s in sub { submenu.addItem(menuItem(s, script: script)) }
            item.submenu = submenu
            item.isEnabled = !i.disabled
        }
        return item
    }

    private static func open(_ string: String) {
        guard let url = ScriptXLink.url(for: string) else { return }
        if ScriptXLink(url) != nil { AppModel.shared.handle(url) } else { NSWorkspace.shared.open(url) }
    }
}

/// Menüeintrag mit Rückruf statt Ziel/Selektor.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("nicht benutzt") }

    @objc private func fire() { handler() }
}

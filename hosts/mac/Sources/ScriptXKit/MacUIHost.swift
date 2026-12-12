#if canImport(AppKit)
import AppKit
import Quartz
import ScriptXWidgetKit
import SwiftUI
import UniformTypeIdentifiers

/// Fenster und Dialoge eines Laufs mit AppKit. Alles Sichtbare läuft auf dem Haupt-Thread;
/// die App und die CLI (`scriptx run`) halten dafür die Haupt-Runloop am Laufen.
public final class MacUIHost: UIHost, @unchecked Sendable {
    public static let factory: UIHostFactory = { emit in MacUIHost(emit: emit) }

    let emit: HostEventSink
    /// Nur auf dem Haupt-Thread benutzen.
    private var web: WebViewHost?
    private var tables: [String: TableWindow] = [:]
    private var windows: [NSWindow] = []
    private var helpers: [AnyObject] = []

    public init(emit: @escaping HostEventSink) {
        self.emit = emit
    }

    // MARK: UIHost

    public func call(_ name: String, _ params: [String: Any], done: @escaping @Sendable (Result<Any?, Error>) -> Void) {
        let p = UncheckedBox(value: params)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                do {
                    try self.callOnMain(name, p.value) { done($0) }
                } catch {
                    done(.failure(error))
                }
            }
        }
    }

    public func callSync(_ name: String, _ params: [String: Any]) throws -> Any? {
        let p = UncheckedBox(value: params)
        switch name {
        case "ui.tableUpdate":
            guard let id = p.value["id"] as? String else { throw WireError("invalid_params", "Parameter fehlt: id") }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.tables[id]?.update(p.value) } }
            return nil
        case "web.allowRequest":
            DispatchQueue.main.async { MainActor.assumeIsolated { self.webHost().decide(p.value) } }
            return nil
        default:
            throw WireError("unsupported", "\(name) nicht unterstützt", feature: name, platform: HostDispatcher.platform)
        }
    }

    public func closeAll() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.web?.closeAll()
                for t in self.tables.values { t.close() }
                for w in self.windows { w.close() }
                self.windows.removeAll()
            }
        }
    }

    // MARK: Aufrufe (Haupt-Thread)

    @MainActor
    private func webHost() -> WebViewHost {
        if let web { return web }
        let w = WebViewHost(emit: emit)
        web = w
        return w
    }

    @MainActor
    private func callOnMain(_ name: String, _ p: [String: Any], _ done: @escaping (Result<Any?, Error>) -> Void) throws {
        switch name {
        case "ui.alert": done(.success(alert(p)))
        case "ui.pickFile": done(.success(pickFile(p)))
        case "ui.exportFile": done(.success(try exportFile(p)))
        case "ui.datePicker": done(.success(datePicker(p)))
        case "ui.quicklook": try quickLook(p, done)
        case "ui.share": share(p, done)
        case "ui.compose": compose(p, done)
        case "ui.table": table(p, done)
        case "web.load", "web.evaluate", "web.present": webHost().call(name, p, done)
        case "widget.present": try widgetPreview(p, done)
        default: throw WireError("unsupported", "\(name) nicht unterstützt", feature: name, platform: HostDispatcher.platform)
        }
    }

    @MainActor
    static func bringToFront() {
        if NSApp.activationPolicy() == .prohibited { NSApp.setActivationPolicy(.accessory) }
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Alert

    @MainActor
    private func alert(_ p: [String: Any]) -> [String: Any] {
        Self.bringToFront()
        let a = NSAlert()
        a.messageText = (p["title"] as? String) ?? ""
        a.informativeText = (p["message"] as? String) ?? ""
        let actions = (p["actions"] as? [[String: Any]]) ?? []
        for action in actions {
            let b = a.addButton(withTitle: (action["title"] as? String) ?? "")
            switch action["style"] as? String {
            case "cancel": b.keyEquivalent = "\u{1b}"
            case "destructive": b.hasDestructiveAction = true
            default: break
            }
        }
        if actions.isEmpty { a.addButton(withTitle: "OK") }
        let specs = (p["textFields"] as? [[String: Any]]) ?? []
        var fields: [NSTextField] = []
        if !specs.isEmpty {
            let stack = NSStackView()
            stack.orientation = .vertical
            stack.spacing = 8
            for spec in specs {
                let f: NSTextField = (spec["secure"] as? Bool) == true ? NSSecureTextField() : NSTextField()
                f.placeholderString = spec["placeholder"] as? String
                f.stringValue = (spec["text"] as? String) ?? ""
                f.translatesAutoresizingMaskIntoConstraints = false
                f.widthAnchor.constraint(equalToConstant: 260).isActive = true
                stack.addArrangedSubview(f)
                fields.append(f)
            }
            stack.frame = NSRect(x: 0, y: 0, width: 260, height: CGFloat(specs.count) * 30)
            a.accessoryView = stack
            a.window.initialFirstResponder = fields.first
        }
        let response = a.runModal()
        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return ["index": (0..<max(actions.count, 1)).contains(index) ? index : -1, "texts": fields.map(\.stringValue)]
    }

    // MARK: Dateien

    @MainActor
    private func pickFile(_ p: [String: Any]) -> [String: Any] {
        Self.bringToFront()
        let panel = NSOpenPanel()
        let directory = (p["directory"] as? Bool) == true
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        panel.allowsMultipleSelection = (p["multiple"] as? Bool) == true
        let types = ((p["types"] as? [String]) ?? []).compactMap { UTType($0) }
        if !types.isEmpty && !directory { panel.allowedContentTypes = types }
        guard panel.runModal() == .OK else { return ["paths": [String]()] }
        return ["paths": panel.urls.map(\.path)]
    }

    @MainActor
    private func exportFile(_ p: [String: Any]) throws -> [String: Any] {
        Self.bringToFront()
        let source = p["path"] as? String
        let panel = NSSavePanel()
        panel.nameFieldStringValue = source.map { ($0 as NSString).lastPathComponent } ?? (p["name"] as? String) ?? String(localized: "Datei", bundle: .module)
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return ["paths": [String]()] }
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        if let source {
            try fm.copyItem(at: URL(fileURLWithPath: source), to: url)
        } else {
            guard let data = Data(base64Encoded: (p["data"] as? String) ?? "") else { throw WireError("invalid_params", "Daten fehlen") }
            try data.write(to: url)
        }
        return ["paths": [url.path]]
    }

    /// Daten aus dem Kern als Datei im temporären Ordner ablegen (für Vorschau und Teilen).
    static func tempFile(name: String, base64: String) throws -> URL {
        guard let data = Data(base64Encoded: base64) else { throw WireError("invalid_params", "Daten sind kein Base64") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("scriptx-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_"))
        try data.write(to: url)
        return url
    }

    // MARK: Datum

    @MainActor
    private func datePicker(_ p: [String: Any]) -> [String: Any] {
        Self.bringToFront()
        let mode = (p["mode"] as? String) ?? "date"
        let a = NSAlert()
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: String(localized: "Abbrechen", bundle: .module)).keyEquivalent = "\u{1b}"
        if mode == "countdown" {
            a.messageText = String(localized: "Dauer (Minuten)", bundle: .module)
            let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
            f.stringValue = String(Int(((p["countdown"] as? NSNumber)?.doubleValue ?? 0) / 60))
            a.accessoryView = f
            a.window.initialFirstResponder = f
            guard a.runModal() == .alertFirstButtonReturn else { return ["value": NSNull()] }
            return ["value": max(0, (Double(f.stringValue.replacingOccurrences(of: ",", with: ".")) ?? 0) * 60)]
        }
        a.messageText = mode == "time" ? String(localized: "Uhrzeit wählen", bundle: .module) : String(localized: "Datum wählen", bundle: .module)
        let picker = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 260, height: mode == "time" ? 28 : 160))
        picker.datePickerStyle = mode == "time" ? .textFieldAndStepper : .clockAndCalendar
        picker.datePickerElements = mode == "date" ? [.yearMonthDay] : mode == "time" ? [.hourMinute] : [.yearMonthDay, .hourMinute]
        let date = { (key: String) -> Date? in (p[key] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }
        picker.dateValue = date("initial") ?? Date()
        picker.minDate = date("min")
        picker.maxDate = date("max")
        if mode == "dateAndTime" {
            let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 260, height: 196))
            stack.orientation = .vertical
            let time = NSDatePicker()
            time.datePickerStyle = .textFieldAndStepper
            time.datePickerElements = [.hourMinute]
            time.dateValue = picker.dateValue
            picker.datePickerElements = [.yearMonthDay]
            stack.addArrangedSubview(picker)
            stack.addArrangedSubview(time)
            a.accessoryView = stack
            guard a.runModal() == .alertFirstButtonReturn else { return ["value": NSNull()] }
            let cal = Calendar.current
            let d = cal.dateComponents([.year, .month, .day], from: picker.dateValue)
            let t = cal.dateComponents([.hour, .minute], from: time.dateValue)
            let combined = cal.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: t.hour, minute: t.minute)) ?? picker.dateValue
            return ["value": combined.timeIntervalSince1970 * 1000]
        }
        a.accessoryView = picker
        guard a.runModal() == .alertFirstButtonReturn else { return ["value": NSNull()] }
        return ["value": picker.dateValue.timeIntervalSince1970 * 1000]
    }

    // MARK: Vorschau

    @MainActor
    private func quickLook(_ p: [String: Any], _ done: @escaping (Result<Any?, Error>) -> Void) throws {
        let url: URL
        if let path = p["path"] as? String {
            url = URL(fileURLWithPath: path)
        } else {
            url = try Self.tempFile(name: (p["name"] as? String) ?? "Vorschau", base64: (p["data"] as? String) ?? "")
        }
        guard let view = QLPreviewView(frame: NSRect(x: 0, y: 0, width: 720, height: 560), style: .normal) else {
            throw WireError("host_error", "Vorschau nicht verfügbar")
        }
        // Sonst schließt sich die Ansicht mit dem Fenster selbst, und unser close() danach bringt QuickLook zum Absturz.
        view.shouldCloseWithWindow = false
        view.previewItem = url as NSURL
        let window = makeWindow(title: url.lastPathComponent, content: view, fullscreen: (p["fullscreen"] as? Bool) == true) {
            view.close()
            done(.success(nil))
        }
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Teilen und Verfassen

    @MainActor
    private func share(_ p: [String: Any], _ done: @escaping (Result<Any?, Error>) -> Void) {
        var items: [Any] = []
        for item in (p["items"] as? [[String: Any]]) ?? [] {
            let value = (item["value"] as? String) ?? ""
            switch item["type"] as? String {
            case "file": items.append(URL(fileURLWithPath: value))
            case "url": if let u = URL(string: value) { items.append(u) }
            case "image": if let d = Data(base64Encoded: value), let img = NSImage(data: d) { items.append(img) }
            default: items.append(value)
            }
        }
        // Der Auswahl-Dialog braucht ein Fenster als Anker.
        let label = NSTextField(labelWithString: String(localized: "Teilen …", bundle: .module))
        label.alignment = .center
        let window = makeWindow(title: "Teilen", content: label, size: NSSize(width: 280, height: 60), fullscreen: false) { [weak self] in
            // Fenster von Hand geschlossen: Manche Dienste melden sich dann nie mehr, das Script würde ewig warten.
            for case let h as ShareHelper in self?.helpers ?? [] { h.cancel() }
        }
        window.makeKeyAndOrderFront(nil)
        let helper = ShareHelper { [weak self, weak window] result in
            done(.success(result))
            window?.close()
            self?.helpers.removeAll { $0 is ShareHelper }
        }
        helpers.append(helper)
        let picker = NSSharingServicePicker(items: items)
        picker.delegate = helper
        picker.show(relativeTo: label.bounds, of: label, preferredEdge: .minY)
    }

    @MainActor
    private func compose(_ p: [String: Any], _ done: @escaping (Result<Any?, Error>) -> Void) {
        let mail = (p["kind"] as? String) == "mail"
        guard let service = NSSharingService(named: mail ? .composeEmail : .composeMessage) else {
            done(.failure(WireError("unsupported", "Verfassen nicht verfügbar", feature: "ui.compose", platform: HostDispatcher.platform)))
            return
        }
        service.recipients = (p["to"] as? [String]) ?? []
        if mail { service.subject = (p["subject"] as? String) ?? "" }
        var items: [Any] = []
        let body = (p["body"] as? String) ?? ""
        if !body.isEmpty {
            if mail, (p["isHTML"] as? Bool) == true, let data = body.data(using: .utf8),
               let html = NSAttributedString(html: data, documentAttributes: nil) {
                items.append(html)
            } else {
                items.append(body)
            }
        }
        items += ((p["attachments"] as? [String]) ?? []).map { URL(fileURLWithPath: $0) }
        guard service.canPerform(withItems: items) else {
            done(.failure(mail
                ? WireError("unsupported", "Keine Mail-App eingerichtet", feature: "ui.compose", platform: HostDispatcher.platform)
                : WireError("unsupported", "Keine Nachrichten-App eingerichtet", feature: "ui.compose", platform: HostDispatcher.platform)))
            return
        }
        Self.bringToFront()
        // Mail/Nachrichten melden das Senden nicht zuverlässig zurück – geöffnet ist „unknown“.
        service.perform(withItems: items)
        done(.success(["result": "unknown"]))
    }

    // MARK: Tabelle

    @MainActor
    private func table(_ p: [String: Any], _ done: @escaping (Result<Any?, Error>) -> Void) {
        guard let id = p["id"] as? String else { done(.failure(WireError("invalid_params", "Parameter fehlt: id"))); return }
        let t = TableWindow(id: id, model: p, emit: emit) { [weak self] in
            self?.tables[id] = nil
            done(.success(nil))
        }
        tables[id] = t
        t.show(fullscreen: (p["fullscreen"] as? Bool) == true)
    }

    // MARK: Widget-Vorschau

    @MainActor
    private func widgetPreview(_ p: [String: Any], _ done: @escaping (Result<Any?, Error>) -> Void) throws {
        let familyName = (p["family"] as? String) ?? "medium"
        guard let family = WidgetFamilyName(rawValue: familyName) else {
            throw WireError("invalid_params", "Unbekannte Widget-Familie: \(familyName)")
        }
        guard let treeObj = p["tree"], let data = try? JSONSerialization.data(withJSONObject: treeObj),
              let tree = try? WidgetTree.decode(data)
        else { throw WireError("invalid_params", "Widget-Baum nicht lesbar") }
        let host = NSHostingView(rootView: WidgetPreviewWindowContent(tree: tree, family: family))
        let size = NSSize(width: family.size.width + 80, height: family.size.height + 80)
        let window = makeWindow(title: String(localized: "Widget-Vorschau – \(family.title)", bundle: .module), content: host, size: size, fullscreen: false) {
            done(.success(nil))
        }
        window.styleMask.remove(.resizable)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Fenster

    /// Fenster, das beim Schließen `onClose` aufruft und mit dem Lauf aufgeräumt wird.
    @MainActor
    func makeWindow(title: String, content: NSView, size: NSSize = NSSize(width: 820, height: 640), fullscreen: Bool,
                    onClose: @escaping () -> Void) -> NSWindow {
        let window = Self.window(title: title, content: content, size: size, fullscreen: fullscreen)
        let delegate = WindowCloseDelegate { [weak self, weak window] in
            onClose()
            if let window { self?.windows.removeAll { $0 === window } }
        }
        window.delegate = delegate
        objc_setAssociatedObject(window, &WindowCloseDelegate.key, delegate, .OBJC_ASSOCIATION_RETAIN)
        windows.append(window)
        Self.bringToFront()
        return window
    }

    @MainActor
    static func window(title: String, content: NSView, size: NSSize, fullscreen: Bool) -> NSWindow {
        var frame = NSRect(origin: .zero, size: size)
        if fullscreen, let screen = NSScreen.main?.visibleFrame {
            frame = NSRect(x: 0, y: 0, width: screen.width * 0.9, height: screen.height * 0.9)
        }
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = title
        window.contentView = content
        window.center()
        return window
    }
}

/// Inhalt des Vorschaufensters: Widget mittig auf neutralem Grund.
struct WidgetPreviewWindowContent: View {
    let tree: WidgetTree
    let family: WidgetFamilyName

    var body: some View {
        WidgetPreviewView(tree: tree, family: family)
            .padding(40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))
    }
}

/// Ruft beim Schließen eines Fensters genau einmal zurück.
final class WindowCloseDelegate: NSObject, NSWindowDelegate {
    nonisolated(unsafe) static var key: UInt8 = 0
    private var onClose: (() -> Void)?

    init(_ onClose: @escaping () -> Void) {
        self.onClose = onClose
    }

    func windowWillClose(_ notification: Notification) {
        let f = onClose
        onClose = nil
        f?()
    }
}

/// Ergebnis des Teilen-Dialogs.
final class ShareHelper: NSObject, NSSharingServicePickerDelegate, NSSharingServiceDelegate {
    private var finish: (([String: Any]) -> Void)?

    init(_ finish: @escaping ([String: Any]) -> Void) {
        self.finish = finish
    }

    func cancel() { end(["completed": false, "activityType": NSNull()]) }

    private func end(_ result: [String: Any]) {
        let f = finish
        finish = nil
        f?(result)
    }

    func sharingServicePicker(_ picker: NSSharingServicePicker, delegateFor sharingService: NSSharingService) -> NSSharingServiceDelegate? {
        self
    }

    func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        if service == nil { end(["completed": false, "activityType": NSNull()]) }
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        end(["completed": true, "activityType": sharingService.title])
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        end(["completed": false, "activityType": sharingService.title])
    }
}
#endif

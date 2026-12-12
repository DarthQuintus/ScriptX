// scriptx – Scripts ohne Fenster starten (Tests, Terminal, später Ersatz für Kurzbefehle unter Linux).
//
//   scriptx list                      Scripts im Scripts-Ordner anzeigen
//   scriptx run <Name|Pfad> [Optionen]
//   scriptx widget <Name|Pfad> [Optionen]  als Widget laufen lassen und den Stand für die
//                                     Widget-Erweiterung ablegen (wie ScriptX.app es regelmäßig tut)
//   scriptx info                      Host-Informationen
//   scriptx mcp                       MCP-Server (stdio) für KI-Apps: Werkzeuge laufender Scripts (AITools)
//
// Optionen:
//   --root <Ordner>         anderer Scripts-Ordner (Standard: Scriptable in iCloud Drive)
//   --widget <Familie>      als Widget laufen lassen (small, medium, large, …)
//   --param <Text>          args.widgetParameter
//   --shortcut <Text>       args.shortcutParameter („-“ = von der Standardeingabe)
//   --json                  --shortcut als JSON lesen
//   --background            wie ein Kurzbefehl im Hintergrund (config.runsInApp = false)
//   --query <k=v>           args.queryParameters (mehrfach möglich)
//   --no-ui                 ohne Fenster und Dialoge (Alert, WebView … melden dann UnsupportedError)
//   --preview               gesetztes Widget (Script.setWidget) danach in einem Fenster zeigen
//   --png <Datei>           gesetztes Widget als PNG speichern (mit --dark im Dunkelmodus)
import AppKit
import Foundation
import ScriptXKit
import ScriptXWidgetKit
import SwiftUI

func usage() -> Never {
    FileHandle.standardError.write(Data("""
    Aufruf:
      scriptx list   [--root <Ordner>]
      scriptx run <Name|Pfad> [--root <Ordner>] [--widget <Familie>] [--param <Text>] [--shortcut <Text>] [--query k=v]… [--no-ui]
                              [--json] [--background]
                              [--preview] [--png <Datei> [--dark]]
      scriptx widget <Name> [--root <Ordner>] [--widget <Familie>] [--param <Text>]
      scriptx info   [--root <Ordner>]
      scriptx mcp

    """.utf8))
    exit(2)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("scriptx: \(message)\n".utf8))
    exit(1)
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else { usage() }
arguments.removeFirst()
if command == "mcp" { MCPServer.runStdio() }

var root: String?
var target: String?
var withUI = true
var preview = false
var pngPath: String?
var dark = false
var options = RunOptions()
while !arguments.isEmpty {
    let a = arguments.removeFirst()
    func value() -> String {
        guard !arguments.isEmpty else { fail("\(a) braucht einen Wert") }
        return arguments.removeFirst()
    }
    switch a {
    case "--root": root = value()
    case "--widget": options.widgetFamily = value()
    case "--param": options.widgetParameter = value()
    case "--shortcut":
        let v = value()
        options.shortcutParameter = v == "-" ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : v
    case "--json": options.shortcutParameterIsJSON = true
    case "--background": options.inBackground = true
    case "--query":
        let kv = value().split(separator: "=", maxSplits: 1).map(String.init)
        options.queryParameters[kv[0]] = kv.count > 1 ? kv[1] : ""
    case "--no-ui": withUI = false
    case "--preview": preview = true
    case "--png": pngPath = value()
    case "--dark": dark = true
    case "-h", "--help": usage()
    default:
        if a.hasPrefix("--") || target != nil { fail("Unbekannte Option: \(a)") }
        target = a
    }
}

let roots = ScriptXRoots.standard(icloudOverride: root)
let isTTY = isatty(STDOUT_FILENO) != 0

@Sendable func printLog(_ entry: LogEntry) {
    switch entry.level {
    case .log: print(entry.text)
    case .warn: FileHandle.standardError.write(Data(((isTTY ? "\u{1B}[33m" : "") + entry.text + (isTTY ? "\u{1B}[0m" : "") + "\n").utf8))
    case .error: FileHandle.standardError.write(Data(((isTTY ? "\u{1B}[31m" : "") + entry.text + (isTTY ? "\u{1B}[0m" : "") + "\n").utf8))
    case .network: break // Ausgabe der CLI bleibt die des Scripts
    }
    fflush(stdout)
}

func scriptPath(_ target: String) -> String {
    if target.hasPrefix("/") || target.hasPrefix(".") || target.hasPrefix("~") { return ScriptXRoots.clean(target) }
    return roots.icloud + "/" + (target.hasSuffix(".js") ? target : target + ".js")
}

/// Vorschaufenster für ein gesetztes Widget; `onClose` beim Schließen.
@MainActor
func showPreview(_ tree: WidgetTree, _ family: WidgetFamilyName, onClose: @escaping () -> Void) {
    let view = NSHostingView(rootView: WidgetPreviewView(tree: tree, family: family).padding(40))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: family.size.width + 80, height: family.size.height + 80),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = "Widget – \(family.title)"
    window.contentView = view
    window.isReleasedWhenClosed = false
    window.center()
    NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in onClose() }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
}

do {
    let engine = try ScriptEngine(roots: roots, ui: withUI && command == "run" ? MacUIHost.factory : nil, onLog: printLog)
    switch command {
    case "list":
        for s in try engine.listScripts() {
            print("\(s.name)\t\(s.iconColor)\t\(s.iconGlyph ?? "-")")
        }
    case "info":
        let info = try engine.hostInfo()
        let data = try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
        print("Scripts-Ordner: \(roots.icloud)")
    case "widget":
        guard let target else { usage() }
        let family = options.widgetFamily ?? "medium"
        guard WidgetFamilyName(rawValue: family) != nil else { fail("Unbekannte Widget-Familie: \(family)") }
        let updater = WidgetUpdater(roots: roots) { _, entry in printLog(entry) }
        let name = ((target as NSString).lastPathComponent as NSString).deletingPathExtension
        let snap = updater.update(WidgetRequest(script: name, parameter: options.widgetParameter, family: family))
        WidgetUpdater.reloadWidgets()
        if let error = snap.error { fail(error) }
        print("Widget-Stand gespeichert (\(family)), nächster Lauf: \(snap.nextUpdate.formatted(date: .omitted, time: .shortened))")
    case "run":
        guard let target else { usage() }
        let path = scriptPath(target)
        let family = WidgetFamilyName(rawValue: options.widgetFamily ?? "medium") ?? .medium
        // Ctrl-C bricht das Script ab (Timer, offene Anfragen); ein zweites Ctrl-C beendet sofort.
        signal(SIGINT, SIG_IGN)
        let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        var interrupted = false
        sigint.setEventHandler {
            if interrupted { exit(130) }
            interrupted = true
            engine.stop()
        }
        sigint.resume()
        // Fenster und Dialoge brauchen die Haupt-Runloop: Die CLI läuft als App ohne Dock-Symbol,
        // bis das Script fertig ist.
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        engine.run(path: path, options: options) { result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let out = result.shortcutOutput { print(out) }
                    fflush(stdout)
                    let code: Int32 = result.ok ? 0 : (result.wasCancelled ? 130 : 1)
                    let tree = result.widgetJSON.flatMap { try? WidgetTree.decode(Data($0.utf8)) }
                    if (preview || pngPath != nil) && tree == nil {
                        FileHandle.standardError.write(Data("scriptx: Das Script hat kein Widget gesetzt (Script.setWidget).\n".utf8))
                    }
                    if let tree, let pngPath {
                        guard let png = WidgetImageExport.png(tree: tree, family: family, dark: dark) else { fail("PNG konnte nicht erzeugt werden") }
                        do { try png.write(to: URL(fileURLWithPath: ScriptXRoots.clean(pngPath))) } catch { fail(error.localizedDescription) }
                    }
                    if let tree, preview, withUI {
                        showPreview(tree, family) { exit(code) }
                        return
                    }
                    exit(code)
                }
            }
        }
        app.run()
    default:
        usage()
    }
} catch {
    fail(error.localizedDescription)
}

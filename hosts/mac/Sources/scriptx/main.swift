// scriptx – Scripts ohne Fenster starten (Tests, Terminal, später Ersatz für Kurzbefehle unter Linux).
//
//   scriptx list                      Scripts im Scripts-Ordner anzeigen
//   scriptx run <Name|Pfad> [Optionen]
//   scriptx info                      Host-Informationen
//
// Optionen:
//   --root <Ordner>         anderer Scripts-Ordner (Standard: Scriptable in iCloud Drive)
//   --widget <Familie>      als Widget laufen lassen (small, medium, large, …)
//   --param <Text>          args.widgetParameter
//   --shortcut <Text>       args.shortcutParameter
//   --query <k=v>           args.queryParameters (mehrfach möglich)
//   --no-ui                 ohne Fenster und Dialoge (Alert, WebView … melden dann UnsupportedError)
import AppKit
import Foundation
import ScriptXKit

func usage() -> Never {
    FileHandle.standardError.write(Data("""
    Aufruf:
      scriptx list   [--root <Ordner>]
      scriptx run <Name|Pfad> [--root <Ordner>] [--widget <Familie>] [--param <Text>] [--shortcut <Text>] [--query k=v]… [--no-ui]
      scriptx info   [--root <Ordner>]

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

var root: String?
var target: String?
var withUI = true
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
    case "--shortcut": options.shortcutParameter = value()
    case "--query":
        let kv = value().split(separator: "=", maxSplits: 1).map(String.init)
        options.queryParameters[kv[0]] = kv.count > 1 ? kv[1] : ""
    case "--no-ui": withUI = false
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
    }
    fflush(stdout)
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
    case "run":
        guard let target else { usage() }
        let path: String
        if target.hasPrefix("/") || target.hasPrefix(".") || target.hasPrefix("~") {
            path = ScriptXRoots.clean(target)
        } else {
            path = roots.icloud + "/" + (target.hasSuffix(".js") ? target : target + ".js")
        }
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
                if let out = result.shortcutOutput { print(out) }
                fflush(stdout)
                exit(result.ok ? 0 : (result.wasCancelled ? 130 : 1))
            }
        }
        app.run()
    default:
        usage()
    }
} catch {
    fail(error.localizedDescription)
}

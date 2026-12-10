# ScriptX – Hinweise für Claude

ScriptX ist ein **eigenständiges Projekt** (nicht ScriptSCAD): eine Scriptable-kompatible Laufzeit,
damit eigene Scriptable-Scripts auch auf dem Mac (später Linux) laufen – ohne App Store, ohne Claude.
Auf iPad/iPhone laufen dieselben Scripts weiter in Scriptable; gemeinsame Quelle ist der
Scriptable-Ordner in iCloud Drive.

- Plan und Stand der Phasen: [PLAN.md](PLAN.md) – „Phase N“ meint immer diese Tabelle.
- Host-Schnittstelle (Kern ↔ System): [docs/host-api.md](docs/host-api.md), maschinenlesbar in `core/src/host-api.js`.
- Widget-Baum (Kern → Renderer): [docs/widget-tree.md](docs/widget-tree.md).
- Stand: Phase 0–7 fertig. Phase 8 (Linux-Hülle) ist zurückgestellt: noch kein Linux-Rechner vorhanden.

## Aufbau (Bauweise B)

- `core/src/` – plattformneutraler JS-Kern (ES-Module). Möglichst viel der Scriptable-API gehört hierher.
  `api.js` stellt die Scriptable-Klassen je Lauf zusammen; `run.js` steuert Lauf-Ende, `Script.complete()` und Abbrechen.
  Host-gestützte Klassen bekommen `run.bridge` (zählt offene Aufrufe, sperrt nach dem Abbrechen).
- Fenster/Dialoge im Mac-Host: `UIHost`-Protokoll (`MacUIHost` mit AppKit, in Tests `FakeUIHost`), je Engine eine Instanz;
  alles Sichtbare auf dem Haupt-Thread. Die CLI hält dafür eine `NSApplication`-Runloop am Laufen (`--no-ui` ohne Fenster).
- `hosts/mac/` – Swift-Paket: `ScriptXKit` (JSContext + Host-Aufrufe), `ScriptXWidgetKit` (Widget-Baum, SwiftUI-Renderer,
  Ablage; ohne JSC, auch in der Erweiterung), `scriptx` (CLI). App und WidgetKit-Erweiterung baut `hosts/mac/ScriptX.xcodeproj`
  (Ordner `App/` und `Widget/` werden synchronisiert – neue Dateien dort brauchen keinen Projekt-Eintrag).
- Widgets: Die Erweiterung (Sandbox) führt keine Scripts aus. Sie meldet platzierte Widgets (Script, Parameter, Größe) in
  `~/Library/Application Support/ScriptX/Widgets/requests/`; `WidgetScheduler` (App) liest sie, `WidgetUpdater` lässt die Scripts
  laufen und legt den Baum dort ab. `ScriptWidgetIntent` nur in der Erweiterung und ohne `AppEntity` (Script als Text mit
  Auswahlliste) – Entity-Kennungen löst macOS bei ad hoc signierten Apps nicht auf, das Widget bekäme kein Script.
- Anbindung: `ScriptXLink` (ScriptXWidgetKit) liest `scriptx://`/`scriptable://`-Adressen, `NotificationService` und
  `CallbackCenter` (ScriptXKit) bedienen `sys.notify…`/`sys.callbackURL`; `AppDelegate` nimmt Adressen und Mitteilungen entgegen.
  Von außen gestartete Scripts (Adresse, Kurzbefehl, Tastenkürzel) laufen über `AppModel.shared.runScript(named:)`.
  Das Hauptfenster ist ein eigenes `NSWindow` (`MainWindow`), damit ScriptX auch ohne Fenster starten kann.
- KI (Plan: [docs/ki-plan.md](docs/ki-plan.md)): `core/src/ai.js` (`AI`, `ScriptX`) → `ai.*` → `AIHost`/`ClaudeCodeProvider` (startet `claude -p`).
  Nur Abo-Modelle: nie API-Schlüssel nutzen oder weiterreichen, der KI keine Werkzeuge geben. Tests mit nachgebautem `claude` (`AITests`), keine echten Anfragen.
- `editor/` – Editor-Seite (CodeMirror): `src/editor.js`, `src/complete.js` (Vervollständigung, reines JS), `src/scriptable-api.js` (API-Liste).
  Nach Änderungen `tools/build-editor.sh` (braucht Deno); das Ergebnis `editor/dist/editor.html` liegt im Git, `build-mac.sh` kopiert es nach
  `hosts/mac/App/editor.html` (nicht im Git). In der App: `ScriptEditor` (WebView, offene Dokumente), in ScriptXKit `ScriptDocument`
  (Konflikte: nie ungefragt überschreiben) und `FolderWatcher`.
- `hosts/test/mock-host.js` – Mock-Host für die Kern-Tests.
- `tools/bundle.py` bündelt den Kern zu `build/core.bundle.js` und `hosts/mac/Sources/ScriptXKit/CoreBundle.generated.swift` (erzeugt, nicht von Hand ändern, nicht im Git).

## Befehle

```sh
tools/test.sh        # Kern-Tests (jsc), Bündel-Test, Swift-Tests
tools/build-editor.sh # editor/dist/editor.html (nur nach Änderungen in editor/)
tools/build-mac.sh   # /Applications/ScriptX.app (xcodebuild, mit Widget-Erweiterung) und build/scriptx (SwiftPM)
tools/build-mac.sh --release # build/ScriptX-<Version>.zip, notarisiert (Developer ID); SCRIPTX_SIGN=- zum Probieren ohne
build/scriptx run "Hallo ScriptX" --root examples
build/scriptx run Kcal-Widget --widget medium --no-ui --png /tmp/w.png   # Widget prüfen ohne Fenster
```

Node/Bun sind nicht installiert; Kern-Tests laufen mit dem macOS-eigenen `jsc`
(`/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc`).

## Regeln

- Neue Scriptable-Klasse: im Kern umsetzen, Platzhalter-Eintrag in `core/src/stubs.js` entfernen bzw. über
  `globals` ersetzen, Tests gegen den Mock-Host schreiben. Braucht sie das System, zuerst Aufruf in
  `docs/host-api.md` + `core/src/host-api.js` + Mock-Host, dann in `HostDispatcher.swift`; Fähigkeit in
  `capabilities` aufnehmen. `spec.test.js` prüft, dass Doku, Spezifikation und Mock übereinstimmen.
- Neue oder geänderte Methode einer Scriptable-Klasse auch in `editor/src/scriptable-api.js` eintragen (ein Test vergleicht sie mit dem Kern), dann `tools/build-editor.sh`.
- Signatur: Xcode baut immer ad hoc, `build-mac.sh` signiert danach mit `codesign` (Zertifikat aus dem Schlüsselbund, sonst ad hoc).
  Keine Berechtigungen verwenden, die ein Bereitstellungsprofil brauchen (App Groups, iCloud, Push): Profile des persönlichen Teams laufen nach 7 Tagen ab.
- Synchron bleibt, was in Scriptable synchron ist (z. B. `fm.readString`, `Keychain.get`).
- Kein `TextEncoder`/`atob`/`console`/`setTimeout` im Kern voraussetzen – JSContext hat das nicht.
- Der Bündler kennt nur einzeilige `import { … } from './x.js'` und `export function|class|const|let`.
  Alle Namen auf oberster Ebene (auch nicht exportierte Helfer) müssen über alle Kern-Dateien eindeutig sein.
- Der iCloud-Ordner (`~/Library/Mobile Documents/iCloud~dk~simonbs~Scriptable/Documents`) ist mit dem iPad
  geteilt: dort nichts anlegen oder ändern, ohne zu fragen. Zum Ausprobieren `examples/` mit `--root` nutzen.
- **Strikt getrennt von ScriptSCAD:** Dessen Dateien von hier aus nicht ändern und hier nicht verplanen. ScriptSCAD ist für ScriptX nur ein
  Abnahme-Script wie die anderen; der Kern bekommt keine Sonderfälle dafür.
- Abnahme-Scripts: Countdown.js, Kcal-Widget.js, InsiderApp.js (+ Module), ScriptSCAD Studio/Slicer.js.
  ScriptSCAD schreibt beim Start `ScriptSCAD/log.txt` – zum Ausprobieren den Ordner in den Scratchpad kopieren und `--root` nutzen.
- App probelaufen lassen, ohne echte Widgets und Einstellungen anzufassen: `open -n --env SCRIPTX_ICLOUD=<Ordner>
  --env SCRIPTX_WIDGETS=<Ordner> --env CFFIXED_USER_HOME=<Ordner> /Applications/ScriptX.app` (ohne `SCRIPTX_WIDGETS` überschreibt der
  Testlauf die Stände der Widgets auf dem Schreibtisch).
- Sprache für Doku, Kommentare und Meldungen: Deutsch.

# ScriptX – Hinweise für Claude

ScriptX ist ein **eigenständiges Projekt** (nicht ScriptSCAD): eine Scriptable-kompatible Laufzeit,
damit eigene Scriptable-Scripts auch auf dem Mac (später Linux) laufen – ohne App Store, ohne Claude.
Auf iPad/iPhone laufen dieselben Scripts weiter in Scriptable; gemeinsame Quelle ist der
Scriptable-Ordner in iCloud Drive.

- Plan und Stand der Phasen: [PLAN.md](PLAN.md) – „Phase N“ meint immer diese Tabelle.
- Host-Schnittstelle (Kern ↔ System): [docs/host-api.md](docs/host-api.md), maschinenlesbar in `core/src/host-api.js`.
- Stand: Phase 0–3 fertig. Nächstes: **Phase 4 – Widgets** (ListWidget, WidgetStack, DrawContext …, SwiftUI-Renderer,
  WidgetKit-Extension).

## Aufbau (Bauweise B)

- `core/src/` – plattformneutraler JS-Kern (ES-Module). Möglichst viel der Scriptable-API gehört hierher.
  `api.js` stellt die Scriptable-Klassen je Lauf zusammen; `run.js` steuert Lauf-Ende, `Script.complete()` und Abbrechen.
  Host-gestützte Klassen bekommen `run.bridge` (zählt offene Aufrufe, sperrt nach dem Abbrechen).
- Fenster/Dialoge im Mac-Host: `UIHost`-Protokoll (`MacUIHost` mit AppKit, in Tests `FakeUIHost`), je Engine eine Instanz;
  alles Sichtbare auf dem Haupt-Thread. Die CLI hält dafür eine `NSApplication`-Runloop am Laufen (`--no-ui` ohne Fenster).
- `hosts/mac/` – Swift-Paket: `ScriptXKit` (JSContext + Host-Aufrufe), `ScriptXApp` (SwiftUI), `scriptx` (CLI).
- `hosts/test/mock-host.js` – Mock-Host für die Kern-Tests.
- `tools/bundle.py` bündelt den Kern zu `build/core.bundle.js` und `hosts/mac/Sources/ScriptXKit/CoreBundle.generated.swift` (erzeugt, nicht von Hand ändern, nicht im Git).

## Befehle

```sh
tools/test.sh        # Kern-Tests (jsc), Bündel-Test, Swift-Tests
tools/build-mac.sh   # build/ScriptX.app und build/scriptx
build/scriptx run "Hallo ScriptX" --root examples
```

Node/Bun sind nicht installiert; Kern-Tests laufen mit dem macOS-eigenen `jsc`
(`/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc`).

## Regeln

- Neue Scriptable-Klasse: im Kern umsetzen, Platzhalter-Eintrag in `core/src/stubs.js` entfernen bzw. über
  `globals` ersetzen, Tests gegen den Mock-Host schreiben. Braucht sie das System, zuerst Aufruf in
  `docs/host-api.md` + `core/src/host-api.js` + Mock-Host, dann in `HostDispatcher.swift`; Fähigkeit in
  `capabilities` aufnehmen. `spec.test.js` prüft, dass Doku, Spezifikation und Mock übereinstimmen.
- Synchron bleibt, was in Scriptable synchron ist (z. B. `fm.readString`, `Keychain.get`).
- Kein `TextEncoder`/`atob`/`console`/`setTimeout` im Kern voraussetzen – JSContext hat das nicht.
- Der Bündler kennt nur einzeilige `import { … } from './x.js'` und `export function|class|const|let`.
  Alle Namen auf oberster Ebene (auch nicht exportierte Helfer) müssen über alle Kern-Dateien eindeutig sein.
- Der iCloud-Ordner (`~/Library/Mobile Documents/iCloud~dk~simonbs~Scriptable/Documents`) ist mit dem iPad
  geteilt: dort nichts anlegen oder ändern, ohne zu fragen. Zum Ausprobieren `examples/` mit `--root` nutzen.
- Abnahme-Scripts: Countdown.js, Kcal-Widget.js, InsiderApp.js (+ Module), ScriptSCAD Studio/Slicer.js.
  ScriptSCAD schreibt beim Start `ScriptSCAD/log.txt` – zum Ausprobieren den Ordner in den Scratchpad kopieren und `--root` nutzen.
- Sprache für Doku, Kommentare und Meldungen: Deutsch.

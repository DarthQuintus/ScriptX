# ScriptX – Hinweise für Claude

ScriptX ist ein **eigenständiges Projekt** (nicht ScriptSCAD): eine Scriptable-kompatible Laufzeit,
damit eigene Scriptable-Scripts auch auf dem Mac (später Linux) laufen – ohne App Store, ohne Claude.
Auf iPad/iPhone laufen dieselben Scripts weiter in Scriptable; gemeinsame Quelle ist der
Scriptable-Ordner in iCloud Drive.

- Plan und Stand der Phasen: [PLAN.md](PLAN.md) – „Phase N“ meint immer diese Tabelle.
- Host-Schnittstelle (Kern ↔ System): [docs/host-api.md](docs/host-api.md), maschinenlesbar in `core/src/host-api.js`.
- Widget-Baum (Kern → Renderer): [docs/widget-tree.md](docs/widget-tree.md).
- Stand: Phase 0–7 und 9 fertig. Phase 8 (Linux-Hülle) ist zurückgestellt: noch kein Linux-Rechner vorhanden.
- Abrundung für breite Nutzung (Lizenz, Englisch, Sicherheit, Updates, Hilfe, Schlüsselbund …): [docs/abrundung.md](docs/abrundung.md) –
  „Abschnitt N“ meint diese Tabelle; Abschnitte 1–9 und 2b fertig (offen nur „später“: Homebrew-Cask, Barrierefreiheit).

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
- Kalender, Kontakte, Standort, Sprache, Fotos: `SystemServices` (`MacSystemServices`, in Tests ein Fake – nie echte Daten anfassen). Fähigkeiten nur melden,
  wenn die Begründung in der Info.plist steht, sonst beendet macOS den Prozess. Nichts beim Anlegen der Engine öffnen (schon `CNContactStore()` verbindet).
- Scripts-Ordner: `ScriptXSettings.scriptsFolder` (sonst Scriptable-Ordner), Wechsel über `AppModel.setFolder`; fehlt er, zeigt die App `WelcomeView`.
- Übersicht: `AppModel.page` (Kacheln `ScriptGrid`, `GalleryView`, Editor `ScriptDetail`); `.section(id)` = Kacheln eines Abschnitts (Seitenleiste); `selectedScript` gibt es nur im Editor. Kachelfarbe in `IconStore`:
  gewählt (UserDefaults `tileColors`) → aus dem eigenen Symbol (`TileColor`) → aus dem Scriptable-Kopf.
  Eigene Anordnung (Abschnitte, Reihenfolge, Kacheln ziehen): `ScriptLayout` (ScriptXKit, nur Namen, je Ordner in UserDefaults `scriptLayouts`)
  über `AppModel.changeLayout`; das Menüleisten-Symbol zeigt dieselbe Anordnung (`AppModel.arrangedGroups`); Scriptable kennt das nicht. `Gallery`/`GallerySource` (ScriptXKit) lesen
  awesome-scriptable (README) und scriptables.de (HTML, alle Seiten); geladen wird erst beim Öffnen der Galerie, höchstens einmal am Tag.
- Schutz vor fremden Scripts: `ScriptTrust` (App) fragt vor dem Start von außen (`runScript(named:origin:)`, Vorgabe `.external`) und bei
  aus dem Internet geladenen Dateien (`com.apple.quarantine`); KI-Rückfrage über `AIPermission.ask` (ScriptXKit, in der CLI nil = ohne Rückfrage).
- HTTP: macOS sperrt es für die App (App Transport Security, bleibt zu). Ausnahmen trägt nur der Nutzer ein (`ScriptXSettings.httpExceptions`,
  Einstellungen › Sicherheit); `NetworkHost` schickt genau diese Domains über `PlainHTTP` (`/usr/bin/curl`). Gilt nicht für WebView und Bilder in Tabellen.
- Schlüsselbund: fehlt ein Schlüssel bei `Keychain.get`, fragt die App über `SecretPrompt.ask` (`Secrets`, App). Übertragung vom iPad:
  `KeyTransfer.js` (Ressource in ScriptXKit, läuft in Scriptable, eigene SHA-256/PBKDF2) ↔ `KeyTransfer.swift`; `KeychainTransferTests` prüft beide Seiten.
- Fehlersuche: Konsole (`ConsoleView`) zeigt Netzanfragen (`LogLevel.network`, nur vom Host) und Fehlerzeilen (`LogEntry.line` aus `log.write`).
  Versionsverlauf `ScriptHistory` (ScriptXKit, nur lokal; Editor sichert vorher/nachher, Löschen legt eine Fassung ab), Fehlerbericht `DebugReport`.
  Löschen: `AppModel.deleteScript` (Papierkorb, Rückfrage in `ContentView`), Wiederherstellen `restoreDeleted`.
- Updates: nur auf Wunsch (`Updates`, App-Menü und Einstellungen) über `UpdateChecker` (ScriptXKit, GitHub `releases/latest`, nimmt das erste `.zip`).
- Automatisch ausführen (Fenster `AutomationSheet`): Menüleiste `MenuBarScripts` (je Script ein `NSStatusItem`, UserDefaults `menuBarScripts`;
  Kern `core/src/menubar.js`, `ScriptX.setMenuBar`, sonst aus dem Widget) und Zeitpläne `ScriptScheduler` (UserDefaults `scriptSchedules`, `ScriptSchedule` in ScriptXKit).
  Beides läuft über `AppModel.runAutomatically` – nur vertraute Scripts, nie eine Rückfrage aus dem Zeitgeber.
- Teilen/Import: `ScriptPackage` (ScriptXKit, Zeile `// scriptx-share: {…}` für Kachelfarbe und Symbol) ↔ `ScriptSharing` (App).
  TypeScript-Typen: `editor/src/dts.js` → `types/` (`tools/build-types.sh`, Test prüft Aktualität), `build-mac.sh` kopiert sie als `App/scriptable.dts`.
- Nach einem Update beendet `StaleWidgetExtension` (ScriptXKit, beim Start aus `WidgetScheduler`) die noch laufende alte Widget-Erweiterung;
  macOS lehnt deren Anzeigen sonst ab und alle Widgets bleiben leer. Erkannt an der Signatur (Programm auf der Platte passt nicht mehr zum laufenden).
- Widget-Aktionen: `ScriptActionIntent` (Erweiterung) → `WidgetStore.postAction` → `WidgetScheduler.handleActions` (App) → `args.widgetAction`.
- KI (Plan: [docs/ki-plan.md](docs/ki-plan.md)): `core/src/ai.js` (`AI`, `ScriptX`) → `ai.*` → `AIHost` → `ClaudeCodeProvider` (startet `claude -p`)
  bzw. `CodexProvider` (`codex exec --json`, Anbieter `chatgpt`); Prozess und Abbruch gemeinsam in `AIProcessTask` (`AIProcess.swift`).
  `OllamaProvider` (lokal, HTTP an `127.0.0.1:11434`, Verlauf im Speicher; Modellwahl `AIProviders.preferredModel`, `setup.local`).
  `AppleIntelligenceProvider` (FoundationModels, ab macOS 26, `setup.builtIn`) ruft als einziger Werkzeuge des Scripts auf (`ai.tools` →
  Ereignis `ai.tool` → `ai.toolResult`, `supportsTools`).
  Anbieter offen gehalten: `AIProviders.all` (ScriptXKit) listet sie, jeder bringt `status()` (`AIProviderState`) und eine Anleitung
  (`AIProviderSetup`) mit; Einstellungen › KI (`AISettings`) zeigt Zustand, fehlende Schritte und eine Probeanfrage (`AIProviders.test`).
  `new AI()` ohne Angabe nutzt den gewählten Anbieter (`AIProviders.preferredID`, UserDefaults `aiProvider`); kein stilles Ausweichen.
  MCP (K4): `core/src/aitools.js` (`AITools`, Host-Gruppe `tools.*`) → `AIToolsHost` → `ToolRegistry` (je Prozess ein Unix-Socket
  `~/Library/Application Support/ScriptX/MCP/<pid>.sock`, `LocalSocket`, umlenkbar mit `SCRIPTX_MCP_DIR`) ← `MCPServer` (stdio, `scriptx mcp`
  bzw. `ScriptX mcp` über `AppEntry`); Eintrag in KI-Apps `MCPSetup` (Einstellungen › KI › `MCPSection`). Tests `AIToolsTests` nur mit eigenem Socket-Ordner.
  Ressourcen und Prompts (`addResource`/`addPrompt`) gehen denselben Weg, `ToolOffer` bündelt die drei Listen; Adressen `script://<Script>/<Name>` vergibt `MCPServer`.
  Eingebaute Werkzeuge (`BuiltinTool`: lesen/ausführen/vorschlagen, je Gruppe ein Schalter, anfangs aus) und Scripts auf Abruf stehen in `ToolCatalog`
  (`MCP/catalog.json`, nur zur Anzeige); ausgeführt werden sie in der App (`AppTools`, `ToolScripts`), die der MCP-Server bei Bedarf startet (`--for-tools`).
  Start durch die KI nur für freigegebene Fassungen (`ScriptTrust.mayAIRun`, Hash des Quelltexts), Schreiben nur nach Zustimmung (`AIRequests`, `LineDiff`).
  MCP-Client: `core/src/mcpclient.js` (`MCPClient`, Host-Gruppe `mcp.*`) → `MCPClientHost` (je Lauf und Server ein Unterprozess, `MCPConnection`) ←
  `MCPServers` (Liste in UserDefaults `mcpServers`, Werte der Variablen im Schlüsselbund-Dienst „ScriptX MCP“, für Scripts nicht lesbar). Eintragen nur der Nutzer
  (`MCPServersSection`), Freigabe je Script und Server (`MCPPermission`, `ScriptTrust.mcpAllowed`). Tests `MCPClientTests` mit nachgebautem Server.
  Nur Abo-Modelle oder lokale KI: nie API-Schlüssel nutzen oder weiterreichen, der KI (`AI`) keine Werkzeuge des Systems geben
  (nur die, die das Script selbst in `ai.tools` mitgibt, und nur an Anbieter mit `supportsTools`). Tests mit nachgebautem `claude`/`codex`/Ollama-Dienst bzw. Anbieter (`AITests`, `CodexTests`, `OllamaTests`, `AppleAITests`), keine echten Anfragen.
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
tools/build-types.sh  # types/scriptable.d.ts (nach Änderungen an editor/src/scriptable-api.js)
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
- Neue oder geänderte Methode einer Scriptable-Klasse auch in `editor/src/scriptable-api.js` eintragen (ein Test vergleicht sie mit dem Kern), dann `tools/build-editor.sh` und `tools/build-types.sh`.
- Lizenz Apache-2.0 (`LICENSE`, `NOTICE`). Neue oder aktualisierte Editor-Pakete in `THIRD-PARTY-NOTICES.md` eintragen (`tools/check-notices.py` prüft das);
  was die App selbst übers Netz lädt, in `docs/privacy.md` und `docs/datenschutz.md` nachtragen. Über-Fenster: `hosts/mac/App/Credits.html`.
- Signatur: Xcode baut immer ad hoc, `build-mac.sh` signiert danach mit `codesign` (Zertifikat aus dem Schlüsselbund, sonst ad hoc).
  Dateinamen in der App (auch `examples/`) nur ASCII: Das Archivprogramm kodiert Umlaute um, die Signatur wird ungültig („ScriptX ist beschädigt“).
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
  Testlauf die Stände der Widgets auf dem Schreibtisch). **Achtung:** Die Einstellungen (UserDefaults, z. B. `trustedScripts`,
  `seenMacDifferences`) trennt das nicht – macOS schreibt trotz `CFFIXED_USER_HOME` in die echten. Einzelne Werte für den Lauf mit
  `--args -<Schlüssel> <Wert>` vorgeben; was der Testlauf trotzdem schreibt, danach mit `defaults delete local.scriptx.mac <Schlüssel>` entfernen.
  Läuft schon ein ScriptX, landen `open scriptx://…`-Aufrufe dort: nicht für Tests nutzen.
- Sprache für interne Doku, Kommentare und Meldungen: Deutsch. Nutzer-Doku auf GitHub zuerst Englisch (`README.md`, `docs/scripting.md`, `docs/privacy.md`,
  `docs/development.md`) mit deutscher Fassung daneben (`README.de.md`, `docs/scripting.de.md`, `docs/datenschutz.md`, `docs/entwicklung.md`) – beide pflegen.
  Neue Script-Extras (nur ScriptX) in `docs/scripting*.md` und `HelpWindow` erklären. Die Oberfläche gibt es auf Deutsch (Ausgangssprache) und Englisch:
  String Catalogs `Localizable.xcstrings` in `App/`, `Widget/`, `Sources/ScriptXKit/`, `Sources/ScriptXWidgetKit/` (+ `App/InfoPlist.xcstrings`, `App/AppShortcuts.xcstrings`).
  Sichtbare Texte, die kein SwiftUI-Literal sind, mit `String(localized:)` schreiben (im Paket mit `bundle: .module`) und die englische Fassung eintragen.
  Fehlermeldungen für Script-Autoren: im Kern `msg('deutscher Text {0}', x)` + englische Fassung in `MESSAGES_EN` (`core/src/messages.js`);
  in Swift `WireError(code, "Text-Literal \(x)")` (landet im Catalog von ScriptXKit), fertige Texte mit `WireError(code, raw: …)`. Nie Meldungstexte auswerten.

# Plan: ScriptX für breite Nutzung abrunden

Stand: 2026-12-12 · Abschnitte 1–9 und 2b fertig; offen nur noch „später“ (Homebrew-Cask, Barrierefreiheit, Menüleisten-Kacheln nach der Anordnung). Jeder Abschnitt endet mit Tests, Bau und Rückmeldung an den Nutzer.

## Entscheidungen des Nutzers

- **Lizenz:** Apache-2.0.
- **Veröffentlichung (2026-12-13):** ohne Developer ID – `SCRIPTX_SIGN=- tools/build-mac.sh --release`, nicht notarisiert.
- **Sprache (2026-12-13):** GitHub standardmäßig Englisch (`README.md`, `docs/scripting.md`, `privacy.md`, `development.md`), deutsche Fassungen
  daneben (`README.de.md`, `*.de.md`, `datenschutz.md`, `entwicklung.md`). Andere Systemsprachen bekommen die App und Fehlermeldungen auf Englisch.
  Interne Pläne und Code-Kommentare bleiben deutsch.
- **Updates:** nur von Hand („Nach Updates suchen“ in den Einstellungen und im App-Menü), Abgleich mit GitHub Releases, Link zur neuesten ZIP. Kein Sparkle.
- **Später:** Homebrew-Cask, Barrierefreiheit (VoiceOver, Tastatur, Dynamic Type); Menüleisten-Ansicht „Kacheln“ folgt der Anordnung der App (Abschnitte, Reihenfolge).
- **Schlüsselbund:** nachfragen, wenn ein Schlüssel fehlt, **und** einmalige verschlüsselte Übertragung vom iPad.
- **KI:** Jeder Nutzer braucht sein eigenes, angemeldetes Claude Code; ScriptX gibt nie Zugangsdaten weiter. Vor der ersten KI-Nutzung je Script fragt ScriptX nach.
  Offen (Nutzer prüft selbst): Erlauben Anthropics Bedingungen diese Einbindung, wenn andere ScriptX nutzen? (auch in [ki-plan.md](ki-plan.md))

## Abschnitte

| # | Inhalt | Stand |
|---|---|---|
| 1 ✅ | Lizenz und Rechtliches: `LICENSE` (Apache-2.0), `NOTICE`, `THIRD-PARTY-NOTICES.md` (17 Editor-Pakete, MIT; `tools/check-notices.py` in `tools/test.sh`), [datenschutz.md](datenschutz.md), Über-Fenster (`App/Credits.html`, `NSHumanReadableCopyright`), README-Abschnitt | fertig |
| 2 ✅ | Sprachen: Oberfläche Deutsch (Ausgangssprache) + Englisch, String Catalogs (siehe unten) | fertig, mit 2b |
| 3 ✅ | Sicherheit: `ScriptTrust` (App) – Rückfrage bei Start von außen (`runScript(named:origin:)`, Vorgabe `.external`) und bei aus dem Internet geladenen Dateien (`com.apple.quarantine`); KI-Rückfrage über `AIPermission.ask`; Einstellungen › Sicherheit | fertig, Dialoge vom Nutzer noch nicht bestätigt |
| 4 ✅ | Updates: `UpdateChecker` (ScriptXKit), `Updates` (App), Einstellungen › Allgemein und App-Menü | fertig; liefert 404 („noch keine Version“), solange das Repository privat ist |
| 5 ✅ | Hilfe: `HelpWindow` „Was ist auf dem Mac anders?“, einmal beim ersten Start (`seenMacDifferences`), Menü Hilfe | fertig, auf dem Bildschirm geprüft |
| 6 ✅ | Schlüsselbund: `SecretPrompt.ask` → `Secrets` (App) fragt bei fehlendem Schlüssel; Einstellungen › Schlüsselbund (Liste, ändern, löschen, hinzufügen); Übertragung vom iPad mit `KeyTransfer.js` (Helfer für Scriptable) ↔ `KeyTransfer.swift` | fertig; Helfer noch nicht auf einem echten iPad ausprobiert |
| 7 ✅ | Fehlersuche: Konsole mit Filterleiste (nur Warnungen/Fehler, Netzanfragen, Uhrzeit), Laufzeit je Lauf („■ Fertig nach …“), Netzanfragen (`LogLevel.network`, `HostDispatcher.describeRequest`), Fehlerzeile als Link (`log.write` mit `line`, `LogEntry.line`); Versionsverlauf `ScriptHistory` (ScriptXKit, `~/Library/Application Support/ScriptX/Versions`, 100 je Script) – `HistorySheet`; Fehlerbericht `DebugReport` (entschärft Benutzerordner und Abfrageteile) – `ReportSheet`; dazu **Scripts löschen** (Papierkorb, vorher Fassung im Verlauf, `ScriptTrust.forget`) und gelöschte aus dem Verlauf wiederherstellen | fertig, auf dem Bildschirm geprüft (Menü „Gelöschte Scripts“ nur im Test) |
| 8 ✅ | Mac-Mehrwert: **Menüleiste** (`ScriptX.setMenuBar`, sonst aus dem Widget; `core/src/menubar.js`, `MenuBarContent`, App `MenuBarScripts`), **Zeitpläne und Auslöser** (alle n Minuten, täglich mit Wochentagen, Start von ScriptX, Aufwachen; `ScriptSchedule`, App `ScriptScheduler`; `config.runsOnSchedule`, `args.trigger`) – beides im Fenster „Automatisch ausführen …“ (`AutomationSheet`); **TypeScript-Typen** aus der API-Liste (`editor/src/dts.js` → `types/scriptable.d.ts` + `jsconfig.json`, `tools/build-types.sh`; Einstellungen › Ordner legt sie in den Scripts-Ordner); **Teilen/Import** (`ScriptPackage`: die .js-Datei mit Zeile `// scriptx-share: {…}` für Kachelfarbe und eigenes Symbol, Import auch von `.scriptable`-JSON; App `ScriptSharing`: Teilen-Menü, Exportieren, Ablage › Script importieren, Dateien aufs Dock-Symbol) | fertig, Tests grün; auf dem Bildschirm noch nicht geprüft |
| 2b ✅ | Fehlermeldungen für Script-Autoren übersetzt: Kern über `msg()` (`core/src/messages.js`, Sprache aus `host.info().languages`, `messages.test.js` prüft Vollständigkeit), `WireError` nimmt `String.LocalizationValue` (String Catalog von ScriptXKit; fertige Texte mit `raw:`). Abbrechen erkennt der Host am Feld `cancelled`, nicht mehr am Text. `tools/test.sh` schlägt fehl, wenn Englisch fehlt | fertig |
| 9 ✅ | Übersicht anordnen: Kacheln ziehen wie auf dem Home-Bildschirm, eigene benannte Abschnitte (anlegen, umbenennen, auf-/zuklappen, verschieben, sortieren, auflösen), Kontextmenü „Verschieben nach“, Werkzeugleiste „Anordnen“. `ScriptLayout` (ScriptXKit, nur Namen, je Ordner in UserDefaults `scriptLayouts`), `AppModel.changeLayout`, `ScriptGrid` | fertig, vom Nutzer bestätigt (2026-12-12) |
| – | Homebrew-Cask, Barrierefreiheit | später (Nutzerwunsch) |
| – | Menüleiste im Stil „Kacheln“ (`MenuBarTiles` in `SettingsView.swift`) zeigt die Scripts in der Anordnung der App: Reihenfolge und Abschnitte aus `AppModel.layout` | später (Nutzerwunsch 2026-12-12) |

## Übersetzungen (Abschnitt 2)

- Catalogs: `Localizable.xcstrings` in `hosts/mac/App`, `Widget`, `Sources/ScriptXKit`, `Sources/ScriptXWidgetKit`; dazu `App/InfoPlist.xcstrings`
  (Freigabe-Texte) und `App/AppShortcuts.xcstrings`. Paket: `defaultLocalization: "de"`, im Code `String(localized: "…", bundle: .module)`.
- SwiftUI-Literale werden automatisch erfasst; alles andere (NSAlert, Fenstertitel, Strings in Variablen) mit `String(localized:)`.
  Dynamische Schlüssel (Galerie-Kategorien, Farbnamen) über `String.LocalizationValue(variable)` und von Hand im Catalog (`"extractionState": "manual"`).
- Werkzeug: `tools/l10n.py sync | missing | add <json>` (Ablauf im Kopf der Datei). Danach `tools/build-mac.sh`.
- Geprüft: Mit `-AppleLanguages "(en)"` ist alles englisch, mit `(de, en)` alles deutsch (auch Paket-Texte mit nur `en.lproj`).

## Wichtige Erkenntnisse

- **Testläufe der App schreiben in die echten Einstellungen.** `CFFIXED_USER_HOME` trennt UserDefaults nicht. Werte für einen Lauf mit
  `--args -<Schlüssel> <Wert>` vorgeben (Argument-Domäne, wird nicht gespeichert); was trotzdem geschrieben wird, danach mit
  `defaults delete local.scriptx.mac <Schlüssel>` entfernen bzw. vorher lesen und zurückschreiben. Details in CLAUDE.md.
- **Läuft schon ein ScriptX des Nutzers**, landen `open scriptx://…` dort, und `app_menu` kann das falsche Fenster treffen. Vorher
  `pgrep -fl "ScriptX.app/Contents/MacOS/ScriptX"` prüfen; die eigene Testinstanz über die neue PID erkennen und nur sie beenden.
  Fenster einer PID auflisten: CGWindowList (kleines Swift-Script), da `app_list_windows` nicht nach Instanz trennt.
- macOS hängt neue Fenster sonst als Tab an das Hauptfenster: eigene Fenster mit `tabbingMode = .disallowed`.
- Scriptable kann seinen Schlüsselbund nicht auflisten: Das Helfer-Script sucht Namen in den Scripts (`Keychain.get/contains/set("…")`),
  weitere gibt der Nutzer von Hand an. PBKDF2 mit 20 000 Runden braucht ohne JIT ca. 1,2 s (M1); iPad vermutlich wenige Sekunden.
- **Zeilen von `console.log` gibt es nicht:** JSC nennt für mit `new Function`/`AsyncFunction` übersetzten Code keinen Ort im Stack
  (auch nicht mit `//# sourceURL`), nur `e.line` des obersten Frames. Darum nur Fehlerzeilen. Ginge nur, wenn der Host das Script
  per `evaluateScript(_:withSourceURL:)` übersetzt – dann müsste `scriptLineOf` umgebaut werden.
- Verlauf: Beim Sichern legt der Editor erst den alten Stand der Datei ab (`.before`), dann den neuen (`.saved`); gleiche Fassungen
  nicht doppelt. Änderungen vom iPad landen so spätestens dann im Verlauf, wenn ScriptX sie überschreiben würde.
- `scriptx://`-Starts von Widgets laufen über `runScript(named:)` mit Herkunft `.external`; beim ersten Start einer Version gelten
  alle vorhandenen Scripts als bekannt (`trustSeeded`), außer aus dem Internet geladenen.

## Noch vom Nutzer auszuprobieren

- Abschnitt 8: `Menueleiste.js` (in `examples/`, sonst über Ablage › „Script importieren …“) über Rechtsklick › „Automatisch ausführen …“ in die Menüleiste;
  Zeitplan mit „Nächster Lauf“; Typen in VS Code (Einstellungen › Ordner); Teilen-Menü und Export, die Datei auf dem iPad in Scriptable öffnen.
- 2b: App mit `-AppleLanguages "(en)"` starten – Fehlermeldungen im Script englisch.
- Abschnitt 7: Menü „Gelöschte Scripts“ (Werkzeugleiste in „Alle Scripts“) → Wiederherstellen.
- Rückfragen aus Abschnitt 3 (geladenes Script anklicken, `KI-Test` starten) und Abschnitt 6 (fehlender Schlüssel, Übertragung vom iPad).
- Update-Prüfung, sobald das Repository öffentlich ist und ein Release eine `ScriptX-<Version>.zip` als Anhang hat.

## Fortschritt (für eine neue Sitzung)

**Stand 2026-12-12, nachmittags.** 2b und Abschnitt 8 sind fertig, getestet (133 Kern-Tests, 96 Swift-Tests, 1 übersprungen) und installiert
(`/Applications/ScriptX.app`, `build/scriptx`, signiert mit „Apple Development“). Auf dem Bildschirm hat sie noch niemand geprüft.

### Wo was liegt (2b)

- Kern: `core/src/messages.js` – `msg('deutscher Text {0}', x)`, englische Fassungen in `MESSAGES_EN` (Schlüssel = deutscher Text).
  `runScript` setzt die Sprache aus `host.info().languages` (`setMessageLanguage`). Neue Kern-Datei mit `msg()` → in `FILES` von
  `core/tests/messages.test.js` eintragen, sonst prüft der Test sie nicht.
- Swift: `WireError(code, "Literal \(x)")` nimmt `String.LocalizationValue` (Catalog `Sources/ScriptXKit/Localizable.xcstrings`);
  fertige Texte (`localizedDescription`, Text von außen) mit `WireError(code, raw: …)`. Danach `tools/l10n.py sync`, `missing`, `add`.
- `RunResult.wasCancelled` kommt aus dem Feld `cancelled` des Lauf-Ergebnisses (`core/src/index.js`), nicht mehr aus dem Meldungstext.
- Noch nur deutsch: Meldungen, die keine Fehler für Script-Autoren sind, z. B. Konsolenzeilen von `WidgetUpdater` („Widget gesetzt, Lauf endete
  aber mit Fehler …“) und `feature`/`platform` in `UnsupportedError` („mac (Kommandozeile)“).

### Wo was liegt (8)

| Teil | Kern / ScriptXKit | App | Tests |
|---|---|---|---|
| Menüleiste | `core/src/menubar.js` (`normalizeMenuBar`, `menuBarFromWidget`), `ScriptX.setMenuBar` in `ai.js`; `MenuBarContent`/`MenuBarItem` in `Automation.swift`; `RunOptions.menuBar`, `.menuBarAction`; `RunResult.menuBar` | `MenuBarScripts` (je Script ein `NSStatusItem`, UserDefaults `menuBarScripts`, Zeitgeber 10 s), `ClosureMenuItem` | `core/tests/menubar.test.js`, `AutomationTests` |
| Zeitpläne | `ScriptSchedule` (`nextRun`), `ScheduleTrigger`, `RunOptions.trigger` | `ScriptScheduler` (UserDefaults `scriptSchedules`, Zeitgeber 15 s, `didWakeNotification` + 10 s) | `AutomationTests` |
| Fenster | – | `AutomationSheet` (Script-Menü und Kachel-Kontextmenü), `AppModel.automationScript`, `AppModel.runAutomatically` | – |
| Typen | `editor/src/dts.js` → `types/scriptable.d.ts`, `types/jsconfig.json` (`tools/build-types.sh`, `tools/gen-types.mjs`) | `VSCodeTypes` (Einstellungen › Ordner); `build-mac.sh` kopiert als `App/scriptable.dts` und `App/scriptx-jsconfig.json` (nicht im Git) | `editor/tests/complete.test.js` (Datei aktuell?) |
| Teilen/Import | `ScriptPackage` (`export`, `read`, `freeName`) | `ScriptSharing` (`ShareLink` mit `SharedScript`, Exportieren, Ablage › „Script importieren …“ ⇧⌘I, Dateien aufs Dock-Symbol über `AppDelegate`), `IconStore.pngData`/`setPNG`; `CFBundleDocumentTypes` für JavaScript (Rang „Alternate“) | `ScriptPackageTests` |

Beispiel: `examples/Menueleiste.js` (Zähler mit Aktionen; ohne Menüleiste als Widget). Formate: `docs/host-api.md` › „Menüleiste und Zeitpläne“.

### Entscheidungen und Grenzen

- `runAutomatically` startet nur vertraute Scripts und fragt nie aus dem Zeitgeber; vertraut wird beim Sichern in `AutomationSheet`
  (`ScriptTrust.mayRun(origin: .user)`, fragt bei Dateien aus dem Internet). Läufe erscheinen wie andere in der Konsole des Scripts (▶︎/■-Zeilen).
- Läuft das Script gerade (von Hand), überspringen Menüleiste und Zeitplan den Lauf; die Menüleiste versucht es beim nächsten fälligen Termin.
- Zeitpläne laufen nur, solange ScriptX läuft; verpasste Abstände werden einmal nachgeholt, verpasste tägliche Läufe nicht.
- Ein `.scriptable`-Exportformat von Scriptable ließ sich nicht belegen: geteilt wird die `.js`-Datei; JSON mit `name`/`script`/`icon` wird beim Import nur angenommen.
- Import kopiert das Quarantäne-Merkmal mit; nie über ein vorhandenes Script (sonst „Name 2“).
- `types/scriptable.d.ts` ist nicht mit `tsc` geprüft (kein Node/TypeScript installiert); Parameter sind optional und meist `any`.
- Das Fenster zeigt „Nächster Lauf“ erst beim erneuten Öffnen aktuell (`scheduler` ist ein verschachteltes `ObservableObject`).
- Bekannte Warnungen beim Bau (alt, nicht aus 2b/8): `AppModel.swift:320/323`, `ClaudeCodeProvider.swift:193`, `NetworkHost.swift:16`,
  `ScriptEditor.swift:74/78`, `SettingsView.swift:112`.

### Git

Alles ist committet und auf GitHub (privat). Committen und pushen nur auf Wunsch. `tools/build-mac.sh` beendet ein laufendes ScriptX ohne Nachfrage – vorher fragen.

Danach offen: Rückmeldung des Nutzers zu „Noch vom Nutzer auszuprobieren“, dann „später“ (Homebrew-Cask, Barrierefreiheit) oder KI weiter (docs/ki-plan.md, K3).

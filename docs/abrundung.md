# Plan: ScriptX für breite Nutzung abrunden

Stand: 2026-12-12 · Abschnitte 1–7 fertig, **als Nächstes Abschnitt 8**. Jeder Abschnitt endet mit Tests, Bau und Rückmeldung an den Nutzer.

## Entscheidungen des Nutzers

- **Lizenz:** Apache-2.0.
- **Updates:** nur von Hand („Nach Updates suchen“ in den Einstellungen und im App-Menü), Abgleich mit GitHub Releases, Link zur neuesten ZIP. Kein Sparkle.
- **Später:** Homebrew-Cask, Barrierefreiheit (VoiceOver, Tastatur, Dynamic Type).
- **Schlüsselbund:** nachfragen, wenn ein Schlüssel fehlt, **und** einmalige verschlüsselte Übertragung vom iPad.
- **KI:** Jeder Nutzer braucht sein eigenes, angemeldetes Claude Code; ScriptX gibt nie Zugangsdaten weiter. Vor der ersten KI-Nutzung je Script fragt ScriptX nach.
  Offen (Nutzer prüft selbst): Erlauben Anthropics Bedingungen diese Einbindung, wenn andere ScriptX nutzen? (auch in [ki-plan.md](ki-plan.md))

## Abschnitte

| # | Inhalt | Stand |
|---|---|---|
| 1 ✅ | Lizenz und Rechtliches: `LICENSE` (Apache-2.0), `NOTICE`, `THIRD-PARTY-NOTICES.md` (17 Editor-Pakete, MIT; `tools/check-notices.py` in `tools/test.sh`), [datenschutz.md](datenschutz.md), Über-Fenster (`App/Credits.html`, `NSHumanReadableCopyright`), README-Abschnitt | fertig |
| 2 ✅ | Sprachen: Oberfläche Deutsch (Ausgangssprache) + Englisch, String Catalogs (siehe unten) | fertig; **offen 2b:** Fehlermeldungen für Script-Autoren (JS-Kern, `WireError` in ScriptXKit, ca. 500 Stellen) sind nur deutsch |
| 3 ✅ | Sicherheit: `ScriptTrust` (App) – Rückfrage bei Start von außen (`runScript(named:origin:)`, Vorgabe `.external`) und bei aus dem Internet geladenen Dateien (`com.apple.quarantine`); KI-Rückfrage über `AIPermission.ask`; Einstellungen › Sicherheit | fertig, Dialoge vom Nutzer noch nicht bestätigt |
| 4 ✅ | Updates: `UpdateChecker` (ScriptXKit), `Updates` (App), Einstellungen › Allgemein und App-Menü | fertig; liefert 404 („noch keine Version“), solange das Repository privat ist |
| 5 ✅ | Hilfe: `HelpWindow` „Was ist auf dem Mac anders?“, einmal beim ersten Start (`seenMacDifferences`), Menü Hilfe | fertig, auf dem Bildschirm geprüft |
| 6 ✅ | Schlüsselbund: `SecretPrompt.ask` → `Secrets` (App) fragt bei fehlendem Schlüssel; Einstellungen › Schlüsselbund (Liste, ändern, löschen, hinzufügen); Übertragung vom iPad mit `KeyTransfer.js` (Helfer für Scriptable) ↔ `KeyTransfer.swift` | fertig; Helfer noch nicht auf einem echten iPad ausprobiert |
| 7 ✅ | Fehlersuche: Konsole mit Filterleiste (nur Warnungen/Fehler, Netzanfragen, Uhrzeit), Laufzeit je Lauf („■ Fertig nach …“), Netzanfragen (`LogLevel.network`, `HostDispatcher.describeRequest`), Fehlerzeile als Link (`log.write` mit `line`, `LogEntry.line`); Versionsverlauf `ScriptHistory` (ScriptXKit, `~/Library/Application Support/ScriptX/Versions`, 100 je Script) – `HistorySheet`; Fehlerbericht `DebugReport` (entschärft Benutzerordner und Abfrageteile) – `ReportSheet`; dazu **Scripts löschen** (Papierkorb, vorher Fassung im Verlauf, `ScriptTrust.forget`) und gelöschte aus dem Verlauf wiederherstellen | fertig, auf dem Bildschirm geprüft (Menü „Gelöschte Scripts“ nur im Test) |
| 8 | Mac-Mehrwert: Scripts in der Menüleiste (Text/Menü wie SwiftBar), Zeitpläne und Auslöser ohne Widget, TypeScript-Typen (`scriptable.d.ts`) für VS Code, Script teilen/importieren (mit Symbol und Farbe) | als Nächstes |
| 2b | Fehlermeldungen übersetzen (siehe Abschnitt 2) | offen, nach 7 oder 8 |
| – | Homebrew-Cask, Barrierefreiheit | später (Nutzerwunsch) |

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

- Abschnitt 7: Menü „Gelöschte Scripts“ (Werkzeugleiste in „Alle Scripts“) → Wiederherstellen.
- Rückfragen aus Abschnitt 3 (geladenes Script anklicken, `KI-Test` starten) und Abschnitt 6 (fehlender Schlüssel, Übertragung vom iPad).
- Update-Prüfung, sobald das Repository öffentlich ist und ein Release eine `ScriptX-<Version>.zip` als Anhang hat.
- README behauptet „nicht bei Apple beglaubigt“, `build-mac.sh --release` notarisiert aber – je nach tatsächlichem Release anpassen.

## Git

Abschnitte 1–6 sind committet (e34120a), Abschnitt 7 noch nicht. Committen und pushen nur auf Wunsch.

# ScriptX bauen und entwickeln

[English](development.md) · **Deutsch** · Zurück zur [README](../README.de.md)

- Scripts mit den ScriptX-Extras schreiben: [scripting.de.md](scripting.de.md)

- Plan: [PLAN.md](../PLAN.md)
- Host-Schnittstelle: [host-api.md](host-api.md), Widget-Baum: [widget-tree.md](widget-tree.md), KI: [ki-plan.md](ki-plan.md)

## Bauen

```sh
tools/build-mac.sh
```

Ergebnis: `/Applications/ScriptX.app` (Mac-App mit Widget-Erweiterung) und `build/scriptx` (Kommandozeile).
Braucht Xcode (für App und Widget-Erweiterung, `hosts/mac/ScriptX.xcodeproj`) und `python3`.

### Signierung

Ohne Zertifikat wird ad hoc signiert. Das läuft, aber macOS hält ScriptX nach jedem Bauen für ein neues Programm und fragt
z. B. erneut nach dem Schlüsselbund. Mit einem kostenlosen Zertifikat bleibt die Identität gleich – einmalig einrichten:

1. Xcode › Einstellungen › Accounts (bzw. „Apple Accounts“): mit der Apple-ID anmelden.
2. Das „Personal Team“ wählen › „Manage Certificates …“ › **+** › „Apple Development“.
3. `tools/build-mac.sh` – es findet das Zertifikat von selbst. Fragt macOS nach dem Schlüsselbund für `codesign`: „Immer erlauben“.

Beim nächsten Lesen eines Schlüsselbund-Eintrags fragt macOS je Eintrag noch einmal für ScriptX und für `scriptx`: „Immer erlauben“.
Meldet das Build-Script ein ungültiges Zertifikat, fehlt meist Apples Zwischenzertifikat „Worldwide Developer Relations G3“:
<https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer> laden und in den Anmelde-Schlüsselbund importieren.
Das Zertifikat gilt ein Jahr, danach Schritt 2 wiederholen. `SCRIPTX_SIGN` wählt ein bestimmtes Zertifikat (`-` = ad hoc).

### Veröffentlichen

ScriptX wird **ohne** Developer ID veröffentlicht:

```sh
SCRIPTX_SIGN=- tools/build-mac.sh --release
```

Das erzeugt `build/ScriptX-<Version>.zip` (Apple-Chips und Intel), ad hoc signiert und nicht notarisiert. Wer sie lädt, gibt ScriptX einmal in
den Systemeinstellungen frei (siehe [README](../README.de.md#installieren)). Die ZIP-Datei an ein GitHub-Release hängen; „Nach Updates suchen …“
nimmt die erste `.zip` des neuesten Releases. Nicht das Zertifikat „Apple Development“ zum Weitergeben nehmen: Darin steht der eigene Name.

Mit dem kostenpflichtigen Entwicklerprogramm notarisiert `tools/build-mac.sh --release` (ohne `SCRIPTX_SIGN=-`) stattdessen; das braucht ein
Zertifikat „Developer ID Application“ und einmalig `xcrun notarytool store-credentials scriptx`.

## Kommandozeile

```sh
build/scriptx list                                   # Scripts im iCloud-Ordner von Scriptable
build/scriptx run Countdown                          # Script nach Name starten
build/scriptx run "Hallo ScriptX" --root examples --query name=Anna
build/scriptx run Countdown --widget small --param "2026-12-24;Weihnachten"
build/scriptx run Grundbefehle --root examples        # Phase-2-Beispiel (Timer, Dateien, Datum …)
build/scriptx run KI-Test --root examples             # KI über das Claude-Abo (braucht angemeldetes Claude Code)
build/scriptx run Widget-Beispiel --root examples --widget medium --preview   # Widget im Fenster
build/scriptx run Kcal-Widget --widget large --no-ui --png /tmp/kcal.png      # Widget als Bild
build/scriptx widget Countdown --widget small --param "24.12.;Weihnachten"    # Stand für den Schreibtisch ablegen
build/scriptx mcp                                    # MCP-Server (stdio) für KI-Apps
```

Ctrl-C bricht ein laufendes Script ab (Timer und offene Anfragen), ein zweites Ctrl-C beendet sofort.
`Script.setShortcutOutput(…)` landet auf der Standardausgabe; `--shortcut -` liest die Eingabe von der Standardeingabe,
`--json` als JSON, `--background` startet wie ein Kurzbefehl im Hintergrund. In der App stoppt ⌘. ein laufendes Script.

Der Mac-Schlüsselbund (`Keychain`) ist nicht mit dem des iPads abgeglichen: API-Schlüssel einmal pro Gerät
eingeben. Einträge liegen als „Generisches Passwort“ mit Dienst „ScriptX“ im Anmelde-Schlüsselbund.

Ein anderer Scripts-Ordner lässt sich mit `--root`, der Umgebungsvariable `SCRIPTX_ICLOUD` oder
in der App unter Einstellungen › Ordner einstellen (gilt dann auch für `scriptx` im Terminal).

## Widgets auf dem Schreibtisch

1. `tools/build-mac.sh`, dann `/Applications/ScriptX.app` starten (meldet die Widget-Erweiterung bei macOS an).
2. Rechtsklick auf den Schreibtisch › „Widgets bearbeiten …“ › „ScriptX“ › Größe wählen und ablegen.
3. Widget bearbeiten (Rechtsklick › „Widget bearbeiten“): Script und optional Parameter (`args.widgetParameter`) wählen.

Die Erweiterung führt selbst keine Scripts aus; sie meldet nur, welche Widgets mit welchem Script platziert sind.
ScriptX lässt die Scripts der platzierten Widgets laufen
(`config.runsInWidget`, `config.widgetFamily`), sobald sie fällig sind (`refreshAfterDate`, sonst alle 15 Minuten,
frühestens nach 5 Minuten), und legt das Ergebnis in `~/Library/Application Support/ScriptX/Widgets/` ab.
Dafür muss ScriptX laufen; ohne laufende App bleibt der letzte Stand stehen. Darum am besten in den Einstellungen
„Bei der Anmeldung starten“ einschalten.
In der App zeigt Script › Widget-Vorschau das Widget eines Scripts in jeder Größe, und „Jetzt aktualisieren“
erneuert die Widgets auf dem Schreibtisch.

## Editor

Die Übersicht „Alle Scripts“ (⌘1) zeigt Kacheln: Klick startet, der Stift öffnet den Editor. Kacheln lassen sich ziehen und in Abschnitte
ordnen (Rechtsklick › „Verschieben nach“, Werkzeugleiste „Anordnen“); die Anordnung liegt je Ordner in den Einstellungen (`ScriptLayout`).
Die Abschnitte stehen auch in der Seitenleiste; ein Klick zeigt nur deren Scripts. Die Suche sitzt in der Werkzeugleiste.
⌘2 öffnet die Galerie, ⌘3 „Zuletzt gelöscht“.

Im Editor blendet ⌘E die Code-Ansicht ein und aus. Er schlägt Scriptable-Befehle vor (beim Tippen, sonst ⌥Esc), sucht mit ⌘F und markiert nach einem
Fehler die Zeile. ⌘S sichert; ⌘R sichert und startet, ⌘. stoppt. Ein Punkt auf der Kachel zeigt ungesicherte Änderungen.
Script › Versionsverlauf (⇧⌘Y) zeigt frühere Fassungen, „Fehlerbericht kopieren …“ stellt Angaben für eine Fehlermeldung zusammen.
Ändert sich ein Script außerhalb (iPad, anderer Editor), lädt ScriptX es neu; gibt es hier ungesicherte Änderungen, fragt es nach,
welche Fassung gilt. Im Menü „Script“ lässt sich das Script in VS Code (falls installiert) oder im Standardprogramm öffnen.

## Anbindung an macOS

- **Kurzbefehle**: Aktion „Script ausführen“ (App ScriptX). „Eingabe“ landet in `args.shortcutParameter` (auf Wunsch als JSON
  gelesen), „Dateien“ in `args.fileURLs`; das Ergebnis ist `Script.setShortcutOutput(…)`. Ohne „In der App ausführen“ ist
  `config.runsInApp` wie in Scriptable `false`.
- **Adressen**: `scriptx:///run/<Name>?a=b` startet ein Script (`args.queryParameters`), `scriptx:///open/<Name>` zeigt es.
- **Menüleiste**: Scripts starten und stoppen (als Liste oder Kacheln). ScriptX läuft ohne Fenster weiter; ⌘0 bzw. „ScriptX öffnen“ holt es zurück.
- **Automatisch ausführen** (Rechtsklick auf eine Kachel): ein Script als eigenes Menüleisten-Symbol (`ScriptX.setMenuBar`, sonst aus dem Widget)
  oder nach Zeitplan (`config.runsOnSchedule`, `args.trigger`). Läuft nur, solange ScriptX läuft, und nur für vertraute Scripts.
- **Teilen/Import**: Rechtsklick › Teilen bzw. Exportieren, Ablage › „Script importieren …“ (⇧⌘I) oder Datei aufs Dock-Symbol ziehen.
- **Einstellungen** (⌘,): Start bei Anmeldung (ohne Fenster), Menüleisten-Symbol, systemweite Tastenkürzel je Script.
- **Mitteilungen**: macOS fragt beim ersten Mal um Erlaubnis. Antippen öffnet `openURL`, sonst startet das Script.

## KI

Scripts fragen eine KI über `new AI()` (nur in ScriptX; in Scriptable prüfen mit `typeof ScriptX`). Anbieter: Claude Code (Claude-Abo), Codex
(ChatGPT-Konto), Ollama (lokal) und Apple Intelligence (ab macOS 26, auch mit Werkzeugen des Scripts). Keine API-Schlüssel.
Einstellungen › KI zeigt Zustand, fehlende Schritte und eine Probeanfrage. `scriptx mcp` ist ein MCP-Server, über den KI-Apps (z. B. die
Claude-App) Werkzeuge, Ressourcen und Prompts von Scripts (`AITools`) und eingebaute Werkzeuge der App (`BuiltinTool`, anfangs aus) nutzen; Einstellungen › KI trägt ihn ein. Umgekehrt nutzen Scripts mit `MCPClient` fremde MCP-Server (`MCPClientHost`), die der Nutzer dort einträgt. Wie Scripts das nutzen: [scripting.de.md](scripting.de.md), Entwurf: [ki-plan.md](ki-plan.md).

## Tests

```sh
tools/test.sh
```

Kern-Tests laufen mit dem in macOS eingebauten `jsc` (JavaScriptCore), sonst mit `bun`; danach der
Bündel-Test und die Swift-Tests (`SCRIPTX_SKIP_SWIFT=1` überspringt sie).

## Aufbau

| Ordner | Inhalt |
|---|---|
| `core/src` | plattformneutraler JS-Kern (ES-Module) |
| `core/tests` | Kern-Tests gegen den Mock-Host |
| `hosts/test` | Mock-Host |
| `hosts/mac` | Swift-Paket: `ScriptXKit` (JSContext + Host), `ScriptXWidgetKit` (Widget-Baum, SwiftUI-Renderer, Ablage), `scriptx` (CLI) |
| `hosts/mac/ScriptX.xcodeproj` | App (`App/`) und Widget-Erweiterung (`Widget/`), Info.plist/Berechtigungen in `Support/` |
| `editor` | Editor-Seite (CodeMirror 6, MIT), gebündelt mit `tools/build-editor.sh` (Deno) |
| `tools` | `bundle.py` (Kern → eine Datei), `build-mac.sh`, `test.sh` |
| `examples` | Beispiel-Scripts |

# Plan: Scriptable-kompatible Laufzeit für Mac (später Linux)

Arbeitstitel: **ScriptX** · Ort: `~/Projekte/ScriptX` · Stand: 2026-12-12 (Phasen; Abrundung siehe [docs/abrundung.md](docs/abrundung.md)) · Bauweise **B** (gemeinsamer JS-Kern + dünne Hüllen je System)

## Ziel

Eigene Scripts („Apps“) laufen unverändert auf allen Geräten – ohne App Store und ohne Claude:

| Gerät | Laufzeit |
|---|---|
| iPad / iPhone | Scriptable (wie bisher) |
| Mac | ScriptX – eigene App, lokal mit Xcode gebaut |
| Linux (später) | ScriptX – Linux-Hülle über demselben Kern |

Gemeinsame Quelle ist der Scriptable-iCloud-Ordner
`~/Library/Mobile Documents/iCloud~dk~simonbs~Scriptable/Documents`.
Abnahmetests sind die echten Scripts darin: `Countdown.js`, `Kcal-Widget.js`, `InsiderApp.js` (+ Module),
`ScriptSCAD Studio.js`, `ScriptSCAD Slicer.js`.

## Grundsätze

1. **Engine überall JavaScriptCore** (wie Scriptable): Mac über JavaScriptCore.framework, Linux über libjavascriptcoregtk, Tests über das in macOS eingebaute `jsc` (optional Bun, z. B. für Linux-CI).
2. **So viel wie möglich in reinem JS** (`core/`), so wenig wie nötig nativ (`hosts/*`).
3. **Kern ↔ Host nur über eine versionierte JSON-Schnittstelle** mit synchronen *und* asynchronen Aufrufen. Synchron ist nötig, weil Scriptable-Befehle wie `fm.readString`, `Keychain.get` und `importModule` synchron sind. Keine direkte Bindung des Kerns an Swift-Klassen (`JSExport`).
4. **Keine Apple-Annahmen im Kern**: Pfade, Schlüsselbund, Widgets und Kurzbefehle sind Host-Fähigkeiten.
5. **Unterstützt der Host einen Befehl nicht, kommt überall derselbe Fehler**: `UnsupportedError("Location", platform)`. Abstürze oder stille Fehlschläge darf es nicht geben.

## Architektur

```
┌──────────────── Script des Nutzers (unverändert) ────────────────┐
│  Scriptable-API: Alert, UITable, ListWidget, FileManager, …      │
├──────────────── core/  (reines JS, plattformneutral) ────────────┤
│  runtime: Script-Wrapper (async, top-level await), importModule, │
│           module.exports, args, config, console                  │
│  api:     Color, Font, Size/Point/Rect, Data, DateFormatter,     │
│           Request, FileManager, Keychain, Timer, Device, …       │
│  models:  Alert-/UITable-/WebView-Modelle → an Host senden       │
│  widget:  ListWidget/WidgetStack/DrawContext → JSON-Baum         │
│  render-html: JSON-Baum → HTML (Vorschau + Linux)                │
├──────────────── host-Schnittstelle v1 (JSON, async) ─────────────┤
├─ hosts/mac (Swift)  ─┬─ hosts/linux (später) ─┬─ hosts/test (Bun) ┤
│ SwiftUI, WKWebView,  │ Tauri o. GTK+WebKit,   │ Mock, für CI       │
│ WidgetKit, App       │ libsecret, libnotify,  │                    │
│ Intents, Keychain    │ CLI statt Kurzbefehle  │                    │
└──────────────────────┴────────────────────────┴────────────────────┘
```

## Host-Schnittstelle v1 (Entwurf)

Maßgeblich ist [docs/host-api.md](docs/host-api.md); die maschinenlesbare Fassung steht in `core/src/host-api.js`, und ein Test prüft, dass beide übereinstimmen.

Aufrufe aus dem Kern: `host.callSync(name, params)` (Dateien, Schlüsselbund, Zwischenablage, Widgets) oder `await host.call(name, params)` (Netz, Dialoge, WebView, Mitteilungen) → JSON-Ergebnis oder Fehler `{code, message}`.
Ereignisse vom Host an den Kern: `host.on(event, fn)` (z. B. `web.request` für `shouldAllowRequest`, `ui.tableSelect`).

| Gruppe | Aufrufe |
|---|---|
| meta | `host.info` → `{platform, version, capabilities[], locale, darkMode}` |
| fs | `fs.read`, `fs.write`, `fs.list`, `fs.stat`, `fs.mkdir`, `fs.remove`, `fs.move`, `fs.roots` → `{icloud, local, cache, temp}` |
| net | `net.request` (Methode, Header, Body base64, Timeout) → `{status, headers, body}` |
| ui | `ui.alert`, `ui.table` + `ui.tableUpdate`, `ui.quicklook`, `ui.pickFile`, `ui.exportFile`, `ui.share`, `ui.datePicker`, `ui.compose` |
| web | `web.load`, `web.evaluate`, `web.present`, `web.allowRequest` + Ereignis `web.request` |
| img | `img.info`, `img.encode`, `img.draw` (DrawContext), `img.symbol` (SF Symbols); `Image` selbst lebt im Kern |
| secret | `secret.get`, `secret.set`, `secret.remove`, `secret.contains` |
| sys | `sys.clipboardRead/Write`, `sys.openURL`, `sys.callbackURL`, `sys.notify`, `sys.notifications`, `sys.notifyRemove`, `sys.photoSave` |
| widget | `widget.present` (Vorschau); den Baum für den Schreibtisch liefert das Lauf-Ergebnis (`Script.setWidget`) |

Binärdaten werden als Base64 übertragen. Ab 1 MB übergibt der Host stattdessen ein Datei-Handle. ScriptSCAD lädt WASM-Dateien, die so groß sind.

## Ordnerstruktur

```
ScriptX/
  core/            reines JS (ES-Module, gebündelt zu core.js)
  core/tests/      Kompatibilitätstests (jsc oder Bun, gegen hosts/test)
  tools/test.sh    startet alle Tests
  hosts/test/      Mock-Host
  hosts/mac/       Xcode-Projekt (App, Widget-Extension, App Intents)
  hosts/linux/     später
  cli/             scriptx run|list|new  (Mac zuerst)
  editor/          CodeMirror-Editor (Web, von allen Hosts genutzt)
  docs/host-api.md Spezifikation der Host-Schnittstelle
```

Herkunft: Das Verhalten der Befehle wurde anfangs aus ScriptSCAD übernommen. Seitdem gibt es keine Abhängigkeit mehr.

## Phasen

| # | Inhalt | Meilenstein |
|---|---|---|
| 0 ✅ | `docs/host-api.md` v1, Ordnerstruktur, Testlauf mit `jsc`, Mock-Host, Bridge, Script-Wrapper, `console` | Tests laufen grün auf dem Mock-Host |
| 1 ✅ | Kern-Runtime (Wrapper, `importModule`, `args`, `config`, `console`, Platzhalter für fehlende APIs) + Mac-Hülle (SwiftPM: App, CLI `scriptx`, Tests): Script-Liste aus iCloud mit Icon/Farbe aus dem Script-Kopf, Starten, Konsole | `examples/Hallo ScriptX.js` läuft vollständig; die echten Scripts starten und melden die erste fehlende API mit Phase |
| 2 ✅ | Grundbefehle: `FileManager`, `Data`, `Request`, `Keychain`, `Device`, `Timer`, `Script`, `DateFormatter`, `RelativeDateTimeFormatter`, `Color`, `Font`, `Point`/`Size`/`Rect`, `UUID`, `URLScheme`, `XMLParser`; Lauf-Ende wie Scriptable (wartet auf offene Aufrufe/Timer), `Script.complete()`, Abbrechen (App: Stoppen/⌘., CLI: Ctrl-C) | `InsiderApp` läuft im täglichen Modus bis zur Mitteilung durch (Netz, Rechnen, Speichern); App-Modus braucht `Alert`/`WebView` (Phase 3), Mitteilung Phase 5 |
| 3 ✅ | Fenster und Dialoge: `Alert`, `UITable`, `WebView` (inkl. `shouldAllowRequest`, `completion`), `QuickLook`, `DocumentPicker`, `ShareSheet`, `Pasteboard`, `Safari`, `Photos`, `DatePicker`, `Mail`, `Message`, `Image` (+ `Data.fromPNG/JPEG`, `FileManager.readImage/writeImage`, `Request.loadImage`); CLI zeigt Fenster ebenfalls (`--no-ui` schaltet ab) | ScriptSCAD Studio und Slicer laufen unverändert (OpenSCAD bzw. CuraEngine geladen, Oberfläche aktiv); Bild-Uploads im Studio brauchen noch `DrawContext` (Phase 4) |
| 4 ✅ | Widgets: `ListWidget`, `WidgetStack`, `WidgetText`/`Date`/`Image`/`Spacer`, `LinearGradient`, `DrawContext`, `Path`, `SFSymbol`; JSON-Baum ([docs/widget-tree.md](docs/widget-tree.md)), HTML-Renderer (Vorschau/Linux), SwiftUI-Renderer (Vorschaufenster, `--png`, Erweiterung), WidgetKit-Erweiterung mit Script-Auswahl (App Intent) im Xcode-Projekt `hosts/mac/ScriptX.xcodeproj`; ScriptX lässt die Scripts platzierter Widgets regelmäßig laufen | `Countdown.js` und `Kcal-Widget` rendern in allen Größen wie in Scriptable; auf dem Schreibtisch über „Widgets bearbeiten“ › ScriptX |
| 5 ✅ | Anbindung: Kurzbefehl-Aktion „Script ausführen“ (App Intent mit Ein- und Ausgabe, Dateien), URL-Schema `scriptx:///run/<Name>?…` und `scriptx:///open/<Name>` (`scriptable://` wird umgelenkt), `Notification`, `CallbackURL`, Menüleiste, systemweite Tastenkürzel, Start bei Anmeldung; `Location` → `UnsupportedError`; CLI: `--background`, `--json`, `--shortcut -` | Widgets und Links starten Scripts; `CallbackURL` spricht mit der Kurzbefehle-App. Noch von Hand zu prüfen: die Aktion in der Kurzbefehle-App, Mitteilungen und Start bei Anmeldung |
| 6 ✅ | Editor: CodeMirror 6 in einer WebView (`editor/`, gebündelt mit `tools/build-editor.sh`), Autovervollständigung der Scriptable-API mit einfacher Typerkennung, Fehlerzeile markiert, Sichern mit ⌘S und vor dem Ausführen, „In VS Code öffnen“ (auch VSCodium, Cursor), Neuladen bei Dateiänderung (FSEvents) mit Schutz vor Überschreiben | Scripts lassen sich in der App bearbeiten |
| 7 ✅ | `tools/build-mac.sh` signiert App, Erweiterung und CLI mit dem Zertifikat „Apple Development“ (kostenloses persönliches Team, ohne Bereitstellungsprofil), sonst ad hoc; `--release` für eine notarisierte Fassung (Developer ID, Hardened Runtime) | Installierbare App, mit persönlichem Team signiert. Ungetestet: Notarisierung (kein Developer-ID-Zertifikat) |
| 8 | **Linux-Hülle** (zurückgestellt, noch kein Linux-Rechner vorhanden): Scripts laufen direkt in libjavascriptcoregtk (nicht über WebView-IPC, die nur asynchron ist), Oberfläche mit GTK+WebKitGTK oder Tauri, libsecret, libnotify, Widgets als HTML-Fenster, CLI, Ordner-Abgleich | Dieselben Abnahmetests laufen auf Linux |
| 9 ✅ | Lücken zu Scriptable geschlossen: `Calendar`, `CalendarEvent`, `Reminder`, `RecurrenceRule`, `Contact` + Container/Gruppen, `Location`, `Speech`, `Dictation`; neueste Fotos, Lesezeichen, Finder-Tags und erweiterte Attribute; Widget-Knöpfe, Schalter, Fortschritt (`args.widgetAction`). App: Startbildschirm mit Ordnerwahl (auch ohne Scriptable), „Neues Script“, eigene Symbole. Übersicht mit Kacheln wie in Scriptable (Klick startet, Stift bearbeitet), Kachelfarben (automatisch oder gewählt), Galerie (awesome-scriptable, scriptables.net) | iOS-Widgets laufen unverändert. Noch von Hand zu prüfen: die Freigaben von macOS (Kalender, Kontakte, Standort, Fotos, Diktat) und Knöpfe im Schreibtisch-Widget |
| 10 | Optional: eigene iPad-/iPhone-Hülle (Sideload über Xcode) | – |

Geschätzter Zusatzaufwand für Linux (Phase 8) mit dieser Bauweise: **ca. 30–40 %** des Mac-Aufwands.

Abrundung für breite Nutzung (Lizenz, Englisch, Sicherheit, Updates, Hilfe, Schlüsselbund, …): eigener Plan in [docs/abrundung.md](docs/abrundung.md).

## Offene Punkte / Risiken

- **Keychain**: Mac- und iPad-Schlüsselbund werden nicht abgeglichen. Gelöst (docs/abrundung.md, Abschnitt 6): Fehlt ein Schlüssel, fragt ScriptX einmal danach; ein Helfer-Script überträgt alle verschlüsselt vom iPad.
- **Ordner-Abgleich unter Linux**: Für rclone-iCloud-Backend prüfen, ob es mit dem erweiterten Datenschutz (ADP) funktioniert und wie stabil es ist. Ersatzweise gleicht der Mac den Scriptable-Ordner per Syncthing, Nextcloud oder Git ab.
- **Nur auf iOS**: Kamera (`Photos.fromCamera`) → `UnsupportedError`. Kalender, Kontakte, Standort, Fotos und Diktat gibt es nur in `ScriptX.app`: Die CLI hat keine Info.plist-Begründung, macOS würde sie beim Zugriff beenden.
- **Kalender und Kontakte**: macOS fragt erst, wenn ein Script sie benutzt. `presentCreate`/`presentEdit`/`presentPicker` sind einfache Dialoge statt der iOS-Ansichten. `Contact.note` bleibt leer (braucht eine Sonderberechtigung von Apple), `Contact.image` ist das Vorschaubild.
- **Widget-Knöpfe**: Die Erweiterung legt die Aktion in `Widgets/actions/` ab, ScriptX nimmt sie an und lässt das Script laufen. Läuft ScriptX nicht, verfällt sie nach wenigen Sekunden, statt später noch etwas umzuschalten.
- **Widget-Laufzeit**: Die Widget-Erweiterung läuft in der Sandbox und darf weder den iCloud-Ordner lesen noch lange rechnen. Darum führt ScriptX.app die Scripts aus und legt nur den fertigen Baum ab; die Erweiterung zeigt ihn. Läuft ScriptX nicht, bleibt der letzte Stand stehen – dagegen hilft „Bei der Anmeldung starten“ in den Einstellungen. Widgets, die beim Laufen in iCloud schreiben (z. B. `InsiderApp`), tun das dann auch vom Mac aus.
- **Widget-Signatur**: Die Erweiterung nutzt die Ablage über eine Sandbox-Ausnahme (`temporary-exception…read-write`) statt über eine App Group, weil App Groups eine Team-ID und ein Bereitstellungsprofil brauchen (beim persönlichen Team nur 7 Tage gültig); sie meldet dort auch, welche Widgets platziert sind. Die Script-Auswahl ist ein Text mit Auswahlliste statt einer `AppEntity`, weil macOS Entity-Kennungen ad hoc signierter Apps nicht auflöst. Nach jedem Neubau kann macOS die Widgets kurz neu laden.
- **Widget-Antippen**: `URLScheme.forRunningScript()` liefert `scriptx:///run/<Name>` (Name im Pfad, damit Scripts wie `Countdown` `?p=…` anhängen können). Fest eingetragene `scriptable:///run/…`-Adressen (z. B. `Kcal-Widget`) lenkt ScriptX in Widgets, `Safari.open` und Mitteilungen auf sich um. Das Schema `scriptable` meldet ScriptX bewusst nicht an – es gehört Scriptable.
- **Mitteilungen**: macOS fragt beim ersten `schedule()` um Erlaubnis; ohne sie schlägt `schedule()` mit einem Hinweis auf die Systemeinstellungen fehl. Alle Scriptable-Töne werden zum Standardton, `preferredContentHeight` und Script-Ansichten in Mitteilungen (`runsInNotification`) gibt es auf dem Mac nicht. Die CLI sendet nur sofortige Mitteilungen (über `osascript`), ohne Antippen.
- **Kurzbefehle**: Läuft das Script schon, meldet die Aktion einen Fehler. Wie lange macOS eine Aktion im Hintergrund laufen lässt, ist nicht getestet. Geht die Aktion nicht (ad hoc signiert), hilft „Shell-Script ausführen“ mit `build/scriptx run …`.
- **ScriptX im Hintergrund**: Hilfsprogramme, die Apps nach dem letzten Fenster beenden (z. B. Vorssaint), beenden auch ScriptX – dort eine Ausnahme eintragen, sonst bleiben Widgets und Tastenkürzel stehen.
- **Widget-Darstellung**: Der SwiftUI-Renderer folgt dem Verhalten von Scriptable (linksbündig, senkrecht zentriert, flexible Abstände mindestens 8 pt, Stacks mit fester Größe zentrieren). Abweichungen im Detail sind möglich; der HTML-Renderer ist nur eine Annäherung (kein `minimumScaleFactor`).
- **Große Binärdaten**: Über die JSON-Schnittstelle werden ab 1 MB Datei-Handles übergeben statt Base64 (siehe oben).
- **Sandbox**: Die Mac-App läuft ohne Sandbox, nicht über den App Store. Nur so hat sie direkten Zugriff auf den iCloud-Ordner.
- **Fehlerzeilen in Modulen**: Laufzeitfehler aus Funktionen eines per `importModule` geladenen Moduls zeigen die richtige Zeile, aber den Namen des Haupt-Scripts. Fehler beim Laden des Moduls werden richtig zugeordnet.
- **Abbrechen**: Stoppen beendet den Lauf sofort, hält Timer an und lässt jeden weiteren Host-Aufruf des Scripts fehlschlagen. Reiner JS-Code ohne Host-Aufrufe (z. B. eine Endlosschleife) läuft trotzdem weiter, bis er von selbst endet – JSContext kann ihn nicht unterbrechen. Abhilfe später ggf. über einen eigenen Thread je Lauf.
- **Schlüsselbund-Abfragen**: Ohne feste Signatur (ad hoc, neuer Hash bei jedem Build) fragt macOS nach jedem Neubau einmal, ob ScriptX/`scriptx` den Eintrag lesen darf. Mit Zertifikat (README, „Signierung“) entfällt das.
- **Fotos und Kamera auf dem Mac**: `Photos.fromLibrary()` öffnet eine Dateiauswahl für Bilder, `Photos.save()` schreibt in die Fotos-Mediathek (nur aus `ScriptX.app`, die CLI hat keine Info.plist-Begründung). `latestPhoto`, `latestScreenshot` usw. lesen die Mediathek (Fotos als JPEG), `fromCamera` → `UnsupportedError`.
- **Mail/Message**: öffnen nur das Verfassen-Fenster von Mail bzw. Nachrichten; ob wirklich gesendet wurde, meldet macOS nicht (`send()` liefert `"unknown"`).
- **WebView-`completion`**: Ist ein Aufruf mit `useCallback` offen und startet ein zweiter, gilt `completion` für den zweiten (wie eine globale Funktion). ScriptSCAD ruft nacheinander auf und ist davon nicht betroffen.
- **Editor**: Bearbeiten lassen sich die Scripts der Liste, nicht die Module in Unterordnern. Scripts, die über Adresse, Kurzbefehl, Tastenkürzel oder als Widget laufen, nehmen den gesicherten Stand. Typen errät die Vervollständigung ohne echten Parser; bei unbekanntem Objekt schlägt sie die Mitglieder aller Klassen vor. Fehler in Modulen können als Zeile des Haupt-Scripts markiert werden (siehe Fehlerzeilen in Modulen). `tools/build-mac.sh` beendet ein laufendes ScriptX ohne Nachfrage – vorher sichern.
- **Lauf-Ende**: Ein Lauf gilt als fertig, wenn der oberste Code durch ist, keine Host-Aufrufe (Netz, Download …) und keine Timer mehr ausstehen. Ein Promise, das nie erfüllt wird und auf nichts im Host wartet, beendet den Lauf (wie in Scriptable) nicht von selbst – dafür gibt es Stoppen. Ausnahme: Nach dem Schließen eines WebView-Fensters beendet ScriptX einen Lauf, der 3 s lang nur noch wartet (in Scriptable liefe er weiter). Wer danach nur einen längeren Timer abwartet, wird also auch beendet.

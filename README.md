<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/symbol-hell.png">
  <img src="docs/bilder/symbol-dunkel.png" width="128" alt="App-Symbol von ScriptX">
</picture>

# ScriptX

**Deine Scriptable-Scripts. Jetzt auch auf dem Mac.**

[**⬇︎ ScriptX für den Mac laden**](https://github.com/DarthQuintus/ScriptX/releases/latest)

macOS 14 oder neuer · Apple-Chip und Intel · Deutsch und Englisch

</div>

![ScriptX mit Script-Liste, Editor und Konsole](docs/bilder/app.png)

## Was ist ScriptX?

Mit [Scriptable](https://scriptable.app) ([App Store](https://apps.apple.com/app/scriptable/id1405459188)) baust du dir auf iPhone und
iPad eigene Widgets und kleine Apps in JavaScript. Auf dem Mac gibt es Scriptable nicht. **Genau diese Lücke füllt ScriptX:**
Es liest denselben iCloud-Ordner und führt dieselben Scripts aus.

Einmal schreiben, überall benutzen: Was du auf dem iPad änderst, läuft kurz darauf auch am Mac, und umgekehrt.

## Was bringt es dir?

- 🧩 **Eigene Widgets auf dem Schreibtisch.** Wetter, Countdown, Kalorien: Was dein Script zeichnet, liegt als echtes Mac-Widget auf dem Schreibtisch.
- ☁️ **Nichts doppelt pflegen.** ScriptX arbeitet direkt mit deinem Scriptable-Ordner in iCloud Drive. Kein Import, kein Kopieren.
- ✏️ **Am großen Bildschirm schreiben.** Der eingebaute Editor kennt die Scriptable-Befehle und schlägt sie beim Tippen vor.
- ⚡️ **Immer griffbereit.** Scripts starten per Klick auf die Kachel, aus der Menüleiste, per Tastenkürzel, Kurzbefehle-App oder `scriptx://`-Adresse.
- 🗂️ **Ordnung nach deinem Geschmack.** Kacheln wie auf dem Home-Bildschirm verschieben und in eigene, benannte Abschnitte ordnen.
- ⏱️ **Automatisch ausführen.** Ein Script als eigenes Symbol in die Menüleiste legen oder nach Zeitplan laufen lassen: alle paar Minuten, täglich, beim Start oder Aufwachen.
- 🎨 **Galerie zum Stöbern.** Widgets und Scripts aus [awesome-scriptable](https://github.com/dersvenhesse/awesome-scriptable) und [scriptables.net](https://www.scriptables.net), mit Vorschaubildern und Suche.
- 🤖 **KI im Script.** Mit einem Claude-Abo und Claude Code oder einem ChatGPT-Konto und Codex können deine Scripts eine KI fragen, ohne API-Schlüssel –
  oder ganz lokal über Ollama bzw. Apple Intelligence (ab macOS 26). Umgekehrt kann die Claude-App über MCP Werkzeuge eines laufenden Scripts nutzen.
- 🛟 **Nichts geht verloren.** Versionsverlauf je Script, gelöschte Scripts lassen sich wiederherstellen, die Konsole zeigt Fehlerzeilen und Netzanfragen.
- 📤 **Teilen.** Scripts samt Kachelfarbe und Symbol exportieren oder über das Teilen-Menü weitergeben; die Datei läuft auch in Scriptable.

![Drei Widgets: das Jahr in Punkten, die Mondphase und eine Wochenübersicht](docs/bilder/widgets.png)

<div align="center"><sub>Diese Widgets liegen als Beispiele bei: <a href="examples/Jahr%20in%20Punkten.js">Jahr in Punkten</a>, <a href="examples/Mondphase.js">Mondphase</a>, <a href="examples/Widget-Beispiel.js">Widget-Beispiel</a></sub></div>

## Installieren

**Tipp:** Wenn du deine Scripts auch auf iPhone oder iPad nutzt, empfehlen wir den Scriptable-Ordner in iCloud Drive: Scriptable dort installieren, einmal
öffnen, fertig. ScriptX findet den Ordner von selbst. Nur am Mac? Dann brauchst du Scriptable nicht und wählst beim ersten Start einen eigenen Ordner.

1. [ScriptX laden](https://github.com/DarthQuintus/ScriptX/releases/latest), die ZIP-Datei öffnen und **ScriptX** in den Ordner „Programme“ ziehen.
2. ScriptX öffnen. Beim ersten Mal meldet macOS, dass es die App nicht überprüfen kann: auf „Fertig“ klicken.
3. **Systemeinstellungen › Datenschutz & Sicherheit** öffnen, ganz nach unten gehen und bei ScriptX „Dennoch öffnen“ wählen.

Die Meldung erscheint, weil ScriptX nicht bei Apple beglaubigt ist. Das wäre nur mit einer kostenpflichtigen Mitgliedschaft möglich. Wer lieber selbst
nachsieht: Der ganze Quellcode liegt hier und lässt sich [selbst bauen](docs/entwicklung.md).

**Updates:** Unter **ScriptX › Nach Updates suchen …** (oder in den Einstellungen) vergleicht ScriptX deine Version mit der neuesten hier auf GitHub
und führt dich direkt zum Download. Die neue Version ersetzt einfach die alte im Ordner „Programme“.

## Ein Widget auf den Schreibtisch legen

1. Rechtsklick auf den Schreibtisch › **Widgets bearbeiten …** › **ScriptX**.
2. Größe aussuchen und das Widget ablegen.
3. Rechtsklick auf das Widget › **Widget bearbeiten** und dein Script wählen.

Damit sich die Widgets aktualisieren, muss ScriptX laufen. Am bequemsten schaltest du in den Einstellungen „Bei der Anmeldung starten“ ein.

## Gut zu wissen

- **Freigaben:** ScriptX fragt erst nach Kalender, Erinnerungen, Kontakten, Standort, Fotos oder Mikrofon, wenn ein Script sie wirklich benutzt.
- **Nur auf iPhone und iPad:** Fotos mit der Kamera aufnehmen. Ein Script, das das versucht, bekommt eine klare Fehlermeldung.
- **Fremde Scripts:** Startet eine andere App oder Webseite ein Script, das du noch nie ausgeführt hast, oder will ein Script die KI nutzen, fragt ScriptX vorher nach.
- **Passwörter und Schlüssel** aus dem Schlüsselbund werden nicht abgeglichen. Fehlt einem Script ein Schlüssel, fragt ScriptX einmal danach; alle auf einmal überträgt ein Helfer-Script vom iPad (Einstellungen › Schlüsselbund).
- **Abschnitte und Reihenfolge** der Übersicht gelten nur auf diesem Mac; Scriptable auf dem iPad bleibt, wie es ist.
- **Was ist anders als auf dem iPad?** Hilfe › „Was ist auf dem Mac anders?“ in der App.
- **Scriptable-Befehle nachschlagen:** [docs.scriptable.app](https://docs.scriptable.app). Für VS Code legt ScriptX auf Wunsch passende Typen in den Scripts-Ordner (Einstellungen › Ordner).

## Für Entwickler

Bauen, Kommandozeile, Tests und Aufbau: [docs/entwicklung.md](docs/entwicklung.md).

## Lizenz und Datenschutz

ScriptX steht unter der [Apache License 2.0](LICENSE). Der Editor nutzt CodeMirror und Lezer (MIT), siehe [Fremdbausteine](THIRD-PARTY-NOTICES.md).
ScriptX sammelt keine Daten; was es trotzdem über das Netz lädt, steht unter [Datenschutz](docs/datenschutz.md).

## In English

ScriptX runs your [Scriptable](https://scriptable.app) scripts and widgets on the Mac. It reads the same Scriptable folder in iCloud Drive,
so a script you edit on your iPad runs on your Mac a moment later. You get real desktop widgets, an editor with Scriptable autocompletion,
a gallery, menu bar items, schedules, keyboard shortcuts, Shortcuts actions and optional AI through your own Claude or ChatGPT subscription
or a local model. The app is available in English and German. [Download the latest version](https://github.com/DarthQuintus/ScriptX/releases/latest);
on first launch, allow it under **System Settings › Privacy & Security › Open Anyway**.

---

<sub>ScriptX ist ein unabhängiges Projekt und steht in keiner Verbindung zu Scriptable. Danke an Simon B. Støvring für das großartige Vorbild.</sub>

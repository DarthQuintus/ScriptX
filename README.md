<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/symbol-hell.png">
  <img src="docs/bilder/symbol-dunkel.png" width="128" alt="App-Symbol von ScriptX">
</picture>

# ScriptX

**Deine Scriptable-Scripts. Jetzt auch auf dem Mac.**

[**⬇︎ ScriptX für den Mac laden**](https://github.com/DarthQuintus/ScriptX/releases/latest)

macOS 14 oder neuer · Apple-Chip und Intel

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
- ⚡️ **Immer griffbereit.** Scripts starten per Menüleiste, Tastenkürzel oder Kurzbefehle-App.
- 🤖 **KI im Script.** Mit einem Claude-Abo und Claude Code können deine Scripts Claude fragen, ohne API-Schlüssel.

![Drei Widgets: das Jahr in Punkten, die Mondphase und eine Wochenübersicht](docs/bilder/widgets.png)

<div align="center"><sub>Diese Widgets liegen als Beispiele bei: <a href="examples/Jahr%20in%20Punkten.js">Jahr in Punkten</a>, <a href="examples/Mondphase.js">Mondphase</a>, <a href="examples/Widget-Beispiel.js">Widget-Beispiel</a></sub></div>

## Installieren

Du brauchst Scriptable auf iPhone oder iPad und iCloud Drive auf beiden Geräten.

1. [ScriptX laden](https://github.com/DarthQuintus/ScriptX/releases/latest), die ZIP-Datei öffnen und **ScriptX** in den Ordner „Programme“ ziehen.
2. ScriptX öffnen. Beim ersten Mal meldet macOS, dass es die App nicht überprüfen kann: auf „Fertig“ klicken.
3. **Systemeinstellungen › Datenschutz & Sicherheit** öffnen, ganz nach unten gehen und bei ScriptX „Dennoch öffnen“ wählen.

Die Meldung erscheint, weil ScriptX nicht bei Apple beglaubigt ist. Das wäre nur mit einer kostenpflichtigen Mitgliedschaft möglich. Wer lieber selbst
nachsieht: Der ganze Quellcode liegt hier und lässt sich [selbst bauen](docs/entwicklung.md).

## Ein Widget auf den Schreibtisch legen

1. Rechtsklick auf den Schreibtisch › **Widgets bearbeiten …** › **ScriptX**.
2. Größe aussuchen und das Widget ablegen.
3. Rechtsklick auf das Widget › **Widget bearbeiten** und dein Script wählen.

Damit sich die Widgets aktualisieren, muss ScriptX laufen. Am bequemsten schaltest du in den Einstellungen „Bei der Anmeldung starten“ ein.

## Gut zu wissen

- **Noch nicht dabei:** Kalender, Erinnerungen, Kontakte, Standort und Spracheingabe. Scripts, die das nutzen, melden es mit einer klaren Fehlermeldung.
- **Passwörter und Schlüssel** aus dem Schlüsselbund werden nicht abgeglichen. Am Mac gibst du sie einmal neu ein.
- **Scriptable-Befehle nachschlagen:** [docs.scriptable.app](https://docs.scriptable.app)

## Für Entwickler

Bauen, Kommandozeile, Tests und Aufbau: [docs/entwicklung.md](docs/entwicklung.md).

---

<sub>ScriptX ist ein unabhängiges Projekt und steht in keiner Verbindung zu Scriptable. Danke an Simon B. Støvring für das großartige Vorbild.</sub>

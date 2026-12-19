# Datenschutz

[English](privacy.md) · **Deutsch**

ScriptX sammelt keine Daten und hat keinen eigenen Server. Es gibt keine Nutzungsstatistik, keine Werbung und kein Konto.

## Was ScriptX selbst über das Netz lädt

| Wann | Wohin | Was |
|---|---|---|
| Beim Öffnen der Galerie, höchstens einmal am Tag | `raw.githubusercontent.com` (awesome-scriptable), `www.scriptables.de` | Listen der Scripts und Vorschaubilder. Gesendet wird nur die normale Anfrage einer Webseite (IP-Adresse, Gerätetyp). |
| Nur wenn du „Nach Updates suchen“ wählst | `api.github.com` | Die Nummer der neuesten Version von ScriptX. |

## Was deine Scripts tun

Scripts laufen mit denselben Rechten wie in Scriptable: Sie können Dateien lesen und schreiben, Netzanfragen an beliebige Adressen senden und,
nach deiner Freigabe durch macOS, Kalender, Kontakte, Standort, Fotos und das Mikrofon nutzen. Was ein Script damit macht, entscheidet allein das Script.
Starte deshalb nur Scripts, denen du vertraust, besonders aus der Galerie oder von Webseiten.

ScriptX fragt nach, bevor eine andere App, eine Webseite oder ein Kurzbefehl ein Script startet, das du in ScriptX noch nie ausgeführt hast,
und beim ersten Start eines Scripts, das aus dem Internet geladen wurde. Zurücksetzen lässt sich das unter Einstellungen › Sicherheit.

Scripts laden in der App nur verschlüsselt (HTTPS); unverschlüsselte Adressen (HTTP) außerhalb des lokalen Netzes sperrt macOS. Unter
Einstellungen › Sicherheit › Ausnahmen für HTTP kannst du einzelne Domains freigeben. Die Liste ist anfangs leer. Andere im selben Netz können
solche Abrufe mitlesen und verändern. ScriptX führt sie mit `/usr/bin/curl` aus, die Sperre für alles andere bleibt bestehen.

## KI

Nutzt ein Script die Klasse `AI`, startet ScriptX das Programm des in Einstellungen › KI gewählten Anbieters mit deiner eigenen
Anmeldung: `claude` (Claude Code, Anfragen gehen an Anthropic) oder `chatgpt` (Codex, Anfragen gehen an OpenAI). Beim Anbieter
`ollama` fragt ScriptX nur den Ollama-Dienst auf deinem Mac (`http://127.0.0.1:11434`), bei `apple` das Modell im System; Anfragen, Bilder und der Gesprächsverlauf
(nur im Arbeitsspeicher) bleiben dann auf dem Rechner. Sonst gehen die Anfrage des Scripts
und gegebenenfalls Bilder an diesen Hersteller, nach dessen Bedingungen und Datenschutzregeln. ScriptX sieht keine Zugangsdaten
und nutzt nie API-Schlüssel. Ohne installiertes und angemeldetes Programm passiert nichts. Bilder für Codex legt ScriptX kurz als Datei in
`~/Library/Application Support/ScriptX/AI-Codex` ab und löscht sie nach der Antwort. Bevor ein Script zum ersten Mal die KI nutzt,
fragt ScriptX nach, denn die Anfragen zählen zu deinem Abo-Kontingent. Erlaubte Scripts stehen unter Einstellungen › KI.
Dort prüft ScriptX beim Öffnen nur auf dem Mac, ob die Programme installiert und angemeldet sind (`claude auth status`, `codex login status`, bei Ollama die Modell-Liste vom lokalen Dienst);
nur der Knopf „Probeanfrage“ schickt eine kurze feste Frage („Antworte nur mit dem Wort: OK“) an den jeweiligen Hersteller.

**Werkzeuge für KI-Apps (MCP):** Bietet ein Script mit `AITools` Werkzeuge, Ressourcen oder Prompts an, erreicht ScriptX sie nur über einen Socket auf deinem Mac
(`~/Library/Application Support/ScriptX/MCP`, nur für deinen Benutzer). ScriptX selbst schickt dabei nichts ins Internet. Hast du ScriptX
in einer KI-App eingetragen (Einstellungen › KI, z. B. die Claude-App), gehen die Ergebnisse an diese App und damit an
deren Hersteller – nur das, was das Script so anbietet. Schaltest du „Scripts mit der KI schreiben“ ein (anfangs aus), bekommt sie je nach
Schalter auch Namen und Quelltexte deiner Scripts (samt fest eingetragener Schlüssel), Konsole und Widget-Bilder; ausgeführt und geändert wird nur mit deiner
Freigabe. Bei einem Aufruf startet ScriptX dafür nötigenfalls im Hintergrund. „In Claude eintragen“ ändert die Datei
`~/Library/Application Support/Claude/claude_desktop_config.json` (vorher als `….scriptx-backup` gesichert) und sonst nichts.

**MCP-Server für Scripts:** Trägst du unter Einstellungen › KI eigene MCP-Server ein (anfangs keine), startet ScriptX diese Programme, wenn ein von dir
freigegebenes Script sie nutzt oder du „Prüfen“ klickst. ScriptX spricht nur mit dem Programm auf deinem Mac; was der Server ins Internet schickt oder
herunterlädt (`npx` lädt z. B. Pakete von npm), bestimmt er selbst. Name und Befehl stehen in den Einstellungen, die Werte der Umgebungsvariablen im
Schlüsselbund (Dienst „ScriptX MCP“); der Server bekommt sie beim Start, Scripts nicht.

## Wo ScriptX Daten ablegt

- Deine Scripts: im gewählten Ordner, meist dem Scriptable-Ordner in iCloud Drive.
- Einstellungen, Kachelfarben, Abschnitte und Reihenfolge der Übersicht, Widget-Stände: `~/Library/Preferences` und `~/Library/Application Support/ScriptX`.
- Versionsverlauf: `~/Library/Application Support/ScriptX/Versions` (nur auf diesem Mac).
- Werte aus `Keychain.set`: im Schlüsselbund des Macs (lokal, nicht in iCloud).
- Übertragung vom iPad: Das Helfer-Script legt die Schlüssel verschlüsselt (Passwort, PBKDF2 und HMAC-SHA256) als `ScriptX-Schluessel.sxkeys`
  in den Scriptable-Ordner in iCloud Drive. ScriptX löscht die Datei nach dem Einlesen.

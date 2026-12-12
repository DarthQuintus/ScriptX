# Datenschutz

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

## KI

Nutzt ein Script die Klasse `AI`, startet ScriptX das Programm des in Einstellungen › KI gewählten Anbieters (derzeit nur `claude`, Claude Code) mit deiner eigenen Anmeldung. Die Anfrage des Scripts und
gegebenenfalls Bilder gehen dann an Anthropic, nach deren Bedingungen und Datenschutzregeln. ScriptX sieht keine Zugangsdaten und nutzt nie
API-Schlüssel. Ohne installiertes und angemeldetes Claude Code passiert nichts. Bevor ein Script zum ersten Mal die KI nutzt,
fragt ScriptX nach, denn die Anfragen zählen zu deinem Abo-Kontingent. Erlaubte Scripts stehen unter Einstellungen › KI.
Dort prüft ScriptX beim Öffnen nur auf dem Mac, ob Claude Code installiert und angemeldet ist (`claude auth status`); nur der Knopf
„Probeanfrage“ schickt eine kurze feste Frage („Antworte nur mit dem Wort: OK“) an Anthropic.

## Wo ScriptX Daten ablegt

- Deine Scripts: im gewählten Ordner, meist dem Scriptable-Ordner in iCloud Drive.
- Einstellungen, Kachelfarben, Widget-Stände: `~/Library/Preferences` und `~/Library/Application Support/ScriptX`.
- Werte aus `Keychain.set`: im Schlüsselbund des Macs (lokal, nicht in iCloud).
- Übertragung vom iPad: Das Helfer-Script legt die Schlüssel verschlüsselt (Passwort, PBKDF2 und HMAC-SHA256) als `ScriptX-Schluessel.sxkeys`
  in den Scriptable-Ordner in iCloud Drive. ScriptX löscht die Datei nach dem Einlesen.

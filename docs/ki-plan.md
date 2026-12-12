# Plan: KI in ScriptX

Stand: 2026-12-10 · Status: K1 fertig und vom Nutzer bestätigt, als Nächstes K3 (Stand: „Fortschritt“ am Ende)

## Ziel

Scripts erkennen, dass sie in ScriptX laufen, und können dort ohne Kurzbefehle eine KI fragen.
Hier steht nur die ScriptX-Seite (allgemeine Schnittstelle). Was ein Script daraus macht, plant dessen eigenes Projekt.
**Entscheidung (2026-12-10): nur Abo-Modelle, keine API-Schlüssel.**
In Scriptable (iPad/iPhone) gibt es die Schnittstelle nicht; Scripts müssen das prüfen.

## Was geht (geprüft am 2026-12-10, macOS 27.2.1, M1, 8 GB)

| Weg | Ergebnis |
|---|---|
| Claude, Abo über Claude Code (`claude -p`) | Laut Doku möglich. Geprüft: läuft mit Abo-Anmeldung, ohne API-Schlüssel. Nur mit dem unveränderten Programm und der eigenen Anmeldung; wird ScriptX weitergegeben, Bedingungen neu prüfen |
| Claude-App über MCP | Geht: Die App startet lokale MCP-Server. Claude liest und ändert dann, was das laufende Script freigibt |
| ChatGPT, Abo über Codex (`codex exec` oder App-Server) | Voraussichtlich; Codex ist nicht installiert, Bedingungen noch zu prüfen |
| ChatGPT-App über MCP | Lokale Server laut OpenAI-Doku nur im Codex-Bereich der App, nicht im normalen Chat |
| Apple KI auf dem Mac | Läuft (Test: 9 s), aber nur 4096 Token und im Test fehlerhafter Code. Nur für kleine Aufgaben |
| Apple Private Cloud, direkt | Scheitert im Test. Apple verlangt eine Berechtigung (Small Business Program), die der Regel „kein Bereitstellungsprofil“ widerspricht |
| Apple Private Cloud über `fm` | `/usr/bin/fm` verlangt `sudo fm license`; die Bedingungen schränken den Zugriff durch Programme ein. Nicht nutzen |

## Bauweise

1. **Erkennung:** Der Kern stellt `ScriptX` global bereit (`{version, platform, supports(name)}`). Scripts prüfen `typeof ScriptX !== 'undefined'`.
2. **Neue Klasse `AI` im Kern**, Host-Gruppe `ai` (Fähigkeit `ai`): `ai.providers`, `ai.ask`, `ai.cancel`, Ereignis `ai.delta` für laufenden Text.
   Anbieter sitzen in `ScriptXKit` hinter einem `AIProvider`-Protokoll. Sie starten `claude` bzw. `codex` als Unterprozess; angemeldet wird nur in diesen Programmen selbst,
   ScriptX sieht keine Zugangsdaten.
3. **MCP-Server:** `scriptx mcp` (stdio) spricht über einen lokalen Socket mit der laufenden App. Werkzeuge stellt das laufende Script bereit
   (z. B. Inhalt lesen, Änderung vorschlagen); übernehmen kann nur der Nutzer.

## Schritte

| # | Inhalt | Fertig, wenn |
|---|---|---|
| K1 ✅ | Erkennung (`ScriptX`), `AI`-Klasse, Host-Aufrufe, Mock, Tests; Anbieter Claude Code | Beispiel-Script zeigt eine laufende Antwort über das Claude-Abo; Tests grün |
| K3 | Anbieter ChatGPT über Codex (vorher Bedingungen prüfen) | Anfrage über das ChatGPT-Abo |
| K4 | MCP-Server, Eintrag für die Claude-App (auf Wunsch auch Codex) | Claude-App ruft ein Werkzeug eines laufenden Scripts auf |
| K5 | Anbieter Apple KI lokal für kleine Aufgaben, mit Werkzeugaufrufen | Beispiel-Script erhält einen Werkzeugaufruf |

Jeder Schritt endet mit Test und Rückmeldung. K2 entfällt hier (gehörte zu einem anderen Projekt).

## Zu beachten

- **Claude Code:** ohne `--bare` starten (das nutzt die Abo-Anmeldung nicht), in einem leeren Ordner und ohne Werkzeuge. `ANTHROPIC_API_KEY` bzw.
  `OPENAI_API_KEY` aus der Umgebung entfernen, damit nie versehentlich über die API abgerechnet wird.
- **Abo-Grenzen:** Ist das Kontingent erschöpft, meldet ScriptX das (`limit_reached`); kein Ausweichen auf bezahlte Wege.
- **Datenschutz:** Anfragen und Bilder gehen an den gewählten Anbieter; nur Apple KI lokal bleibt auf dem Mac.

## Fortschritt (für eine neue Sitzung)

**Stand 2026-12-10.** K1 ist fertig; der Nutzer hat `KI-Test` in der App ausprobiert („es klappt“).

### Was K1 enthält

- Kern: `core/src/ai.js` (`AI`, `ScriptX`), eingetragen in `api.js`; Aufrufe in `host-api.js`, Mock, `docs/host-api.md` (Abschnitt „ai“).
- Mac: `AIHost.swift` (`AIProvider`-Protokoll, laufende Anfragen, Abbruch am Lauf-Ende), `ClaudeCodeProvider.swift` (`claude -p`, stream-json).
- Beispiel `examples/KI-Test.js`; auf Wunsch des Nutzers auch im Scriptable-Ordner in iCloud.
- Tests: 108 Kern-Tests grün, 52 Swift-Tests ohne Fehler (1 übersprungen). Echter Probelauf (CLI) mit Rückfrage über das Pro-Abo erfolgreich.
- Installiert: `/Applications/ScriptX.app` und `build/scriptx` (2026-12-10, 12:48), signiert mit „Apple Development“.

In einem Script:

```js
const ai = new AI()                 // gewählter Anbieter (Einstellungen › KI); new AI("claude") = fest
ai.instructions = "…"; ai.model = null   // oder "sonnet", "opus" …
ai.onText = (neu, gesamt) => {}     // laufender Text
const text = await ai.ask(prompt, [bild])  // Image oder Data; weiteres ask() = Rückfrage mit Verlauf
ai.cancel(); ai.reset(); ai.isBusy; ai.limits  // limits: {fiveHour, sevenDay} mit {used 0–1, resetsAt ms}
await AI.providers()                // [{id, name, available, plan, reason}]
```

Fehler tragen `e.code`: `login_required`, `limit_reached`, `refused`, `cancelled`, `host_error`.

### Offen

- **Nichts committet.** Im Arbeitsbaum liegen auch Änderungen, die nicht zu K1 gehören: `hosts/mac/App/ScriptXApp.swift`,
  `hosts/mac/ScriptX.xcodeproj/project.pbxproj`, `docs/design/`, `hosts/mac/App/AppIcon.icon/`, `hosts/mac/App/Assets.xcassets/` – nicht anfassen und
  nicht mit K1 vermischen.
- `limits` steht erst nach einer Antwort bereit. Beim Probelauf waren 72 % des 5-Stunden-Kontingents verbraucht; ScriptX und Claude Code teilen es sich.
- Claude Code legt die Gesprächsverläufe lokal ab (nötig für Rückfragen mit `--resume`); aufgeräumt wird bisher nichts.
- Der Swift-Build warnt in `ClaudeCodeProvider.swift` (Zeile 178, `Any?` zu `Any`); Build und Tests laufen trotzdem durch.
- `tools/build-mac.sh` beendet ein laufendes ScriptX ohne Nachfrage – vorher fragen.

**Startsatz für die neue Sitzung:** „Lies docs/ki-plan.md und mach bei K3 weiter.“

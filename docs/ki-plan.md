# Plan: KI in ScriptX

Stand: 2026-12-12 · Status: K1 ✅, K6 ✅ (Ollama); K3 gebaut, **echter Test mit Codex steht aus**; als Nächstes K4 (Stand: „Fortschritt“ am Ende)

## Ziel

Scripts erkennen, dass sie in ScriptX laufen, und können dort ohne Kurzbefehle eine KI fragen.
Hier steht nur die ScriptX-Seite (allgemeine Schnittstelle). Was ein Script daraus macht, plant dessen eigenes Projekt.
**Entscheidung (2026-12-10): nur Abo-Modelle, keine API-Schlüssel.** Seit 2026-12-12 zusätzlich lokale KI (Ollama, ohne Konto).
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
| K3 🔶 | Anbieter ChatGPT über Codex (vorher Bedingungen prüfen) | Anfrage über das ChatGPT-Abo |
| K4 | MCP-Server, Eintrag für die Claude-App (auf Wunsch auch Codex) | Claude-App ruft ein Werkzeug eines laufenden Scripts auf |
| K5 | Anbieter Apple KI lokal für kleine Aufgaben, mit Werkzeugaufrufen | Beispiel-Script erhält einen Werkzeugaufruf |
| K6 ✅ | Anbieter Ollama (lokale Modelle, ohne Konto) | Antwort eines lokalen Modells über `new AI("ollama")` |

Jeder Schritt endet mit Test und Rückmeldung. K2 entfällt hier (gehörte zu einem anderen Projekt).

## Zu beachten

- **Claude Code:** ohne `--bare` starten (das nutzt die Abo-Anmeldung nicht), in einem leeren Ordner und ohne Werkzeuge. `ANTHROPIC_API_KEY` bzw.
  `OPENAI_API_KEY` aus der Umgebung entfernen, damit nie versehentlich über die API abgerechnet wird.
- **Abo-Grenzen:** Ist das Kontingent erschöpft, meldet ScriptX das (`limit_reached`); kein Ausweichen auf bezahlte Wege.
- **Datenschutz:** Anfragen und Bilder gehen an den gewählten Anbieter; nur lokale KI (Ollama, später Apple KI) bleibt auf dem Mac.
- **Nachdenken (Denk-Modelle):** nie generell abschalten. Höchstens als Option, die ein Script selbst setzt (Entscheidung des Nutzers, 2026-12-12).

## Fortschritt (für eine neue Sitzung)

**Stand 2026-12-12.** Drei Anbieter: `claude` (Claude Code) ✅, `ollama` (lokal) ✅, `chatgpt` (Codex) gebaut, echter Test offen.
Als Nächstes: K4 (MCP-Server für die Claude-App), dann K5 (Apple KI). K3 abschließen, sobald die OpenAI-Anmeldung des Nutzers klappt.

### Überblick Code

- Kern: `core/src/ai.js` (`AI`, `ScriptX`), Aufrufe `ai.providers`/`ai.ask`/`ai.cancel` in `host-api.js`, Mock, `docs/host-api.md` (Abschnitt „ai“).
- Mac (`hosts/mac/Sources/ScriptXKit/`): `AIHost.swift` (`AIProvider`-Protokoll, `AIProviders.all`, Zustände, Rückfrage `AIPermission`,
  Modellwahl `AIProviders.preferredModel`), `AIProcess.swift` (`AIProcessTask`: Unterprozess, Zeilen lesen, Abbrechen – für Claude und Codex),
  `ClaudeCodeProvider.swift`, `CodexProvider.swift`, `OllamaProvider.swift` (HTTP an `127.0.0.1:11434`).
- App: Einstellungen › KI (`AISettings`/`AIProviderSection` in `SettingsView.swift`), Rückfrage vor der ersten Nutzung in `ScriptTrust.swift`.
- Tests: `AITests` (10), `CodexTests` (7), `OllamaTests` (5) – nur nachgebaute Programme bzw. Dienste, keine echten Anfragen.
- Beispiel: `examples/KI-Test.js`.

In einem Script:

```js
const ai = new AI()                 // gewählter Anbieter (Einstellungen › KI); fest: new AI("claude" | "chatgpt" | "ollama")
ai.instructions = "…"; ai.model = null   // z. B. "sonnet"; bei Ollama "gemma3:4b" (null = in den Einstellungen gewählt)
ai.onText = (neu, gesamt) => {}     // laufender Text (Codex: je Abschnitt auf einmal)
const text = await ai.ask(prompt, [bild])  // Image oder Data; weiteres ask() = Rückfrage mit Verlauf
ai.cancel(); ai.reset(); ai.isBusy; ai.limits  // limits nur bei Claude: {fiveHour, sevenDay} mit {used 0–1, resetsAt ms}
await AI.providers()                // [{id, name, available, plan, reason, preferred, models}]
```

Fehler tragen `e.code`: `login_required`, `limit_reached`, `refused`, `cancelled`, `invalid_params`, `host_error`.

### Stand je Anbieter

- **Claude (K1):** fertig, vom Nutzer bestätigt. `limits` erst nach einer Antwort; Claude Code legt Verläufe lokal ab (für `--resume`), aufgeräumt wird nichts.
- **ChatGPT über Codex (K3, Weg A):** Entscheidung des Nutzers: das installierte `codex` mit eigener ChatGPT-Anmeldung starten
  (OpenAI erlaubt das nicht ausdrücklich und verbietet es nicht; der offizielle Weg „Sign in with ChatGPT“ wurde verworfen, weil ScriptX
  dann Zugangsdaten verwalten müsste). Codex 0.177.3 ist installiert; `codex login` scheiterte am Konto des Nutzers („Telefonnummer bereits
  vergeben“). Details unten unter „K3“.
- **Ollama (K6):** fertig, vom Nutzer in der App bestätigt (Modell `qwen3.5:4b`). Details unten unter „K6“.

### K3: Bedingungen (geprüft 2026-12-12)

Quellen: OpenAI-Doku zu Codex (learn.chatgpt.com/docs: auth, non-interactive-mode, app-server, pricing) und zu
„Sign in with ChatGPT“ (developers.openai.com/siwc/token-sharing-open-source).

- Codex gehört zu ChatGPT Free, Go, Plus, Pro, Business, Edu und Enterprise.
- Für Automatisierung empfiehlt OpenAI API-Schlüssel. Zur Anmeldung über `codex app-server`: für kommerzielle oder gehostete Dienste nie
  erlaubt; bestehende lokale oder Open-Source-Apps dürfen weitermachen, empfohlen wird der Wechsel zu SIWC (OAuth mit PKCE, App verwaltet Tokens).
- Wird ScriptX breit verteilt, Weg B (SIWC) neu bewerten.

### K3: Umsetzung

- `codex -c … exec --json --skip-git-repo-check --ignore-user-config [resume <id>] [-i bild] -`, Anfrage über die Standardeingabe.
  `-c`: `sandbox_mode="read-only"`, `approval_policy="never"`, `web_search="disabled"`, `features.<name>=false` für alle Werkzeuge
  (`CodexProvider.disabledFeatures`, mit `codex features list` von 0.177.3 geprüft), `developer_instructions`, ggf. `model`.
  Meldet Codex trotzdem ein Werkzeug (`command_execution`, `file_change`, `mcp_tool_call`, `tool_call`, `web_search`), bricht ScriptX ab (`refused`).
- Anmeldung: `codex login status` (stderr) muss „Logged in using ChatGPT“ melden; „API key configured“ = `wrongLogin`, „Not logged in“ (Code 1).
  Umgebung ohne `OPENAI_API_KEY`/`CODEX_API_KEY`/`CODEX_ACCESS_TOKEN`; Ordner des Programms im PATH (npm-Fassung braucht `node`).
  `forced_login_method` bewusst nicht gesetzt (Codex würde den Nutzer bei falscher Anmeldung abmelden).
- Kein laufender Text, `limits` immer `null`, `plan` leer; Kontingent/Anmeldung nur am Fehlertext erkennbar („usage limit“, „401“ …).
- Mit echtem Codex geprüft (ohne Anmeldung): `login status`, die `-c`-Schlüssel werden angenommen, `resume` kennt `--json`/`-i`.

**Muss noch getestet werden** (sobald `codex login` mit dem ChatGPT-Konto klappt), erst danach K3 ✅:

1. `codex login status` → „Logged in using ChatGPT“; Einstellungen › KI › ChatGPT zeigt „Bereit“.
2. Probeanfrage in Einstellungen › KI › ChatGPT.
3. Script mit `new AI("chatgpt")`: Antwort, Rückfrage im selben Gespräch (`resume`), Bild, Abbrechen.
4. Codex benutzt kein Werkzeug (sonst bricht ScriptX mit `refused` ab – dann `disabledFeatures` ergänzen).
5. Wenn es sich ergibt: Fehlertext bei aufgebrauchtem Kontingent (`limit_reached`) und abgelaufener Anmeldung (`login_required`).

### K6: Umsetzung (Ollama)

- Ollama ist Open Source (MIT), ohne Konto und Schlüssel. HTTP an `http://127.0.0.1:11434`: `GET /api/tags` (Zustand, Modelle; Embedding-Modelle
  ausgeblendet), `POST /api/chat` mit `stream: true`, Bilder als Base64, keine `tools`. Abbrechen schließt die Verbindung.
- Ollama ist zustandslos: ScriptX hält den Verlauf je Gespräch im Speicher (20 Gespräche); nach einem Neustart beginnt ein unbekanntes Gespräch neu.
- Zustände `notRunning`, `noModel`; `AI.providers()` liefert `models`. Einstellungen › KI: „Ollama starten“ (`open -a Ollama`),
  „Ein Modell laden“ (`ollama pull gemma3:4b`), Modellwahl (UserDefaults `aiModel.ollama`), Hinweis „verlässt den Rechner nicht“.
- Info.plist: `NSAppTransportSecurity › NSAllowsLocalNetworking`.
- Probe 2026-12-12: erste Antwort kam (gut 20 s, das Modell denkt vorher; das Denken zeigt ScriptX nicht). Die CLI-Rückfrage brach ab, weil sich
  Ollama währenddessen beendete; ScriptX meldete das richtig. Rückfrage, Bild und Abbrechen sind nur durch Tests geprüft.
- **Mögliche Erweiterung:** Nachdenken abschalten nur als Option, die ein Script setzt (z. B. `ai.think = false` → `think: false` an Ollama),
  **nie als Vorgabe**. Vorher prüfen, wie Ollama bei Modellen ohne Denken reagiert; neue Eigenschaft auch in `editor/src/scriptable-api.js` eintragen.

### Sonstiges

- K3 und K6 sind committet (2026-12-12, Commit „KI-Anbieter ChatGPT (K3) und Ollama (K6) …“, nicht gepusht). Commit nur, wenn der Nutzer es möchte; pushen nur auf Wunsch.
- `tools/build-mac.sh` beendet ein laufendes ScriptX ohne Nachfrage – vorher fragen. Es legt jetzt auch die Übersetzungs-Bündel neben `build/scriptx`.
- Installiert: `/Applications/ScriptX.app` und `build/scriptx` mit allen drei Anbietern (2026-12-12 abends).
- Der Swift-Build warnt in `ClaudeCodeProvider.swift` (`Any?` zu `Any`); Build und Tests laufen trotzdem durch.

**Startsatz für die neue Sitzung:** „Lies docs/ki-plan.md und mach mit K4 weiter“ – oder, sobald die OpenAI-Anmeldung klappt: „Lies docs/ki-plan.md und teste K3 mit echtem Codex.“

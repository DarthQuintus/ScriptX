# Plan: KI in ScriptX

Stand: 2026-12-12 · Status: K1 ✅, K6 ✅ (Ollama); K3 gebaut, **echter Test mit Codex steht aus**; K4 ✅ (MCP); K5 ✅ (Apple KI mit Werkzeugen) (Stand: „Fortschritt“ am Ende)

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
| Apple Private Cloud über Kurzbefehl | Möglich (Idee, 2026-12-12, vom Nutzer zurückgestellt): ScriptX startet einen selbst angelegten Kurzbefehl „Modell verwenden“ mit `shortcuts run`; ohne laufenden Text und ohne Werkzeuge |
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
| K4 ✅ | MCP-Server, Eintrag für die Claude-App (auf Wunsch auch Codex) | Claude-App ruft ein Werkzeug eines laufenden Scripts auf |
| K5 ✅ | Anbieter Apple KI lokal für kleine Aufgaben, mit Werkzeugaufrufen | Beispiel-Script erhält einen Werkzeugaufruf |
| K6 ✅ | Anbieter Ollama (lokale Modelle, ohne Konto) | Antwort eines lokalen Modells über `new AI("ollama")` |

Jeder Schritt endet mit Test und Rückmeldung. K2 entfällt hier (gehörte zu einem anderen Projekt).

## Zu beachten

- **Claude Code:** ohne `--bare` starten (das nutzt die Abo-Anmeldung nicht), in einem leeren Ordner und ohne Werkzeuge. `ANTHROPIC_API_KEY` bzw.
  `OPENAI_API_KEY` aus der Umgebung entfernen, damit nie versehentlich über die API abgerechnet wird.
- **Abo-Grenzen:** Ist das Kontingent erschöpft, meldet ScriptX das (`limit_reached`); kein Ausweichen auf bezahlte Wege.
- **Datenschutz:** Anfragen und Bilder gehen an den gewählten Anbieter; nur lokale KI (Ollama, später Apple KI) bleibt auf dem Mac.
- **Nachdenken (Denk-Modelle):** nie generell abschalten. Höchstens als Option, die ein Script selbst setzt (Entscheidung des Nutzers, 2026-12-12).

## Fortschritt (für eine neue Sitzung)

**Stand 2026-12-12.** Vier Anbieter: `claude` (Claude Code) ✅, `ollama` (lokal) ✅, `apple` (Apple Intelligence, mit Werkzeugen) ✅,
`chatgpt` (Codex) gebaut, echter Test offen. K4 (MCP-Server, `AITools`) ✅, vom Nutzer in Claude Code und der Claude-App bestätigt.
K5 per CLI geprüft und vom Nutzer in der App bestätigt (2026-12-12). Danach sind alle Schritte bis auf K3 erledigt;
K3 abschließen, sobald die OpenAI-Anmeldung des Nutzers klappt. Mögliche Erweiterung: `ai.think` (siehe K6).

### Überblick Code

- Kern: `core/src/ai.js` (`AI`, `ScriptX`), Aufrufe `ai.providers`/`ai.ask`/`ai.cancel` in `host-api.js`, Mock, `docs/host-api.md` (Abschnitt „ai“).
- Mac (`hosts/mac/Sources/ScriptXKit/`): `AIHost.swift` (`AIProvider`-Protokoll, `AIProviders.all`, Zustände, Rückfrage `AIPermission`,
  Modellwahl `AIProviders.preferredModel`), `AIProcess.swift` (`AIProcessTask`: Unterprozess, Zeilen lesen, Abbrechen – für Claude und Codex),
  `ClaudeCodeProvider.swift`, `CodexProvider.swift`, `OllamaProvider.swift` (HTTP an `127.0.0.1:11434`), `AppleIntelligenceProvider.swift`
  (FoundationModels, `ScriptTool`, `AppleSchema`). `AsyncAITask` (in `AIHost.swift`) für Anbieter, die als Swift-Task laufen.
- App: Einstellungen › KI (`AISettings`/`AIProviderSection` in `SettingsView.swift`), Rückfrage vor der ersten Nutzung in `ScriptTrust.swift`.
- Tests: `AITests` (10), `CodexTests` (7), `OllamaTests` (5), `AppleAITests` (5) – nur nachgebaute Programme bzw. Dienste, keine echten Anfragen.
- Beispiele: `examples/KI-Test.js`, `examples/KI-Apple.js` (Werkzeuge).

In einem Script:

```js
const ai = new AI()                 // gewählter Anbieter (Einstellungen › KI); fest: new AI("claude" | "chatgpt" | "ollama" | "apple")
ai.instructions = "…"; ai.model = null   // z. B. "sonnet"; bei Ollama "gemma3:4b" (null = in den Einstellungen gewählt)
ai.onText = (neu, gesamt) => {}     // laufender Text (Codex: je Abschnitt auf einmal)
ai.tools = [{ name, description, parameters /* JSON-Schema */, run: async (args) => Text | Objekt }]  // nur "apple"; sonst invalid_params
const text = await ai.ask(prompt, [bild])  // Image oder Data; weiteres ask() = Rückfrage mit Verlauf
ai.cancel(); ai.reset(); ai.isBusy; ai.limits  // limits nur bei Claude: {fiveHour, sevenDay} mit {used 0–1, resetsAt ms}
await AI.providers()                // [{id, name, available, plan, reason, preferred, models, tools}]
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

### K4: Umsetzung (MCP)

- Script: `new AITools(name?)` (Vorgabe: Script-Name), `add({name, description, parameters (JSON-Schema, type "object"), run})`, `remove`,
  `open()`, `close()`, `isOpen`, `tools`. `run(args)` darf async sein; Rückgabe Text, `Image`/`Data` (Bild) oder sonst JSON. Ein Fehler wird
  zur Antwort mit `isError` (und steht in der Konsole). `open()` hält den Lauf offen (`tools.wait`, zählt in `run.js` als „idle“: ein
  geschlossenes Fenster beendet das Script trotzdem nach 3 s Ruhe).
- Host: `tools.open/update/close/result` (sync), `tools.wait` (async), Ereignis `tools.call`. `AIToolsHost` je Lauf, `ToolRegistry.shared`
  je Prozess: Unix-Socket `<pid>.sock` (Ordner 0700, Datei 0600, `getpeereid`), nur solange Werkzeuge offen sind. Je Verbindung eine
  JSON-Zeile: `{"op":"list"}` bzw. `{"op":"call", server, tool, arguments}`; ein Aufruf wartet höchstens 5 Minuten aufs Script.
- `MCPServer` (stdio, JSON-RPC 2.0, Protokoll 2025-06-18/2025-03-26/2024-11-05): `initialize`, `ping`, `tools/list`, `tools/call`;
  sammelt die Werkzeuge aller Sockets (gleiche Namen → `_2`), Beschreibung mit Script-Namen, prüft alle 2 s auf Änderungen und sendet
  `notifications/tools/list_changed`. Sockets beendeter Prozesse räumt er weg.
- Start: CLI `scriptx mcp`; die App selbst mit `ScriptX mcp` (`AppEntry` vor `ScriptXApp.main()`, ohne Fenster und App-Zustand) – so braucht
  die weitergegebene App keine eigene CLI.
- Eintrag: Einstellungen › KI › „Werkzeuge für KI-Apps (MCP)“: Claude-App per Knopf (`claude_desktop_config.json`, `mcpServers.scriptx`,
  Sicherung `.scriptx-backup`, danach Claude neu starten); für Claude Code und Codex ein Befehl bzw. TOML-Abschnitt zum Kopieren.
- Jeder Aufruf steht in der Konsole (Stufe „Netz“). Was ein Werkzeug darf, entscheidet das Script; Übernehmen von Änderungen soll es
  den Nutzer fragen (Beispiel `examples/KI-Werkzeuge.js` mit Alert).
- Tests: Kern `api-aitools.test.js` (3), Swift `AIToolsTests` (5: Socket + MCP, Überbleibsel, Script Ende-zu-Ende, Abbruch, Claude-Eintrag).
  Probe über echte Prozesse (`scriptx run` + `scriptx mcp`) klappte.

**Erweiterung 2026-12-19** (K4b):
- `AITools`: `readOnly`/`destructive` → MCP-`annotations`; `run(args, call)` mit `call.isCancelled`, `onCancel`, `progress` (`tools.progress`, Ereignis
  `tools.cancel`; MCP `notifications/progress` und `notifications/cancelled`). `ToolCall` trägt Antwort, Fortschritt und Abbruch; Fortschritt verlängert die 5 Minuten.
- Namen gelten, solange der MCP-Server läuft (`MCPServer.exposedName`): Ein Name zeigt nie auf ein anderes Script.
- Socket-Protokoll zusätzlich: `{"op":"app", tool, script?, arguments}`, `{"op":"cancel", call}`; mit `"wantsProgress": true` kommen Zeilen `{"progress": …}` vor der Antwort.
- Eingebaute Werkzeuge (`scriptx_…`) und Scripts auf Abruf: `ToolCatalog`, `AppTools`, `ToolScripts`, `AIRequests`. ScriptX als MCP-Client: siehe K4c.
- Geprüft mit abgetrennter Test-Kopie der App und eigenem MCP-Client (Start bei Bedarf, Lauf mit Fehlerzeile, Widget-Bild, Vorschlag übernehmen/ablehnen/abbrechen).
- Am 2026-12-19 aus einer Claude-Sitzung (Code-Bereich der Claude-App) geprüft: Auflisten, Lesen, Nachschlagen, Konsole, Widget-Vorschau; ein Pfad als
  Name (`../…`) wird abgelehnt. Danach ergänzt: `scriptx_api_reference` liefert zu `AI`/`AITools` den Abschnitt der Anleitung mit.
  Dort noch offen: `scriptx_run_script`, `scriptx_propose_script`, Werkzeuge auf Abruf.
- Hilfsprogramme, die Apps ohne Fenster beenden, schließen ScriptX auch; der nächste Aufruf startet es neu.

**MCP-Client 2026-12-19** (K4c, klein gehalten – Entscheidung des Nutzers):
- `new MCPClient("name")`: `listTools()`, `callTool(name, args)` → `{text, images, data}`, `close()`, `MCPClient.servers()`; Host-Aufrufe `mcp.*`, Fähigkeit `mcp`.
- Nur lokale Server (stdio), eingetragen vom Nutzer (Einstellungen › KI › MCP-Server für Scripts: Name, Befehl ohne Shell, Umgebungsvariablen mit Werten im Schlüsselbund).
  Freigabe je Script und Server; sie verfällt, wenn sich der Befehl ändert oder der Server entfernt wird. In der CLI ohne Rückfrage (wie bei `AI`).
- Nicht umgesetzt: Server im Netz (HTTP, Anmeldung), `list_changed`, Freigabe einzelner Werkzeuge.
- Geprüft mit nachgebautem Server (`MCPClientTests`) und in einer Test-Kopie der App mit `scriptx mcp` als Server: eintragen, prüfen, Rückfrage, Aufruf, Freigabe unter Sicherheit.
- Getestet mit einem fremden Programm und vom Nutzer abgeschlossen (2026-12-19): SolidCraft als MCP-Server, Anwendungsfall
  [usecases/mcp-solidcraft.md](usecases/mcp-solidcraft.md). In der App: Server eingetragen, Freigabe erteilt, Werkzeug `batch` aufgerufen.
  Ganzer Ablauf mit Dateien und Bild nur über die CLI (`--no-ui`); die Fenster der überarbeiteten Fassung von `Sortierkasten.js` sind nicht geprüft.
  Nicht geprüft: Server über `npx` und Umgebungsvariablen mit echtem Schlüsselbund.

**Protokoll und Ergebnisse 2026-12-19** (K4d):
- `MCPProtocol`: neue Fassung 2026-07-28 (ohne `initialize`, Angaben je Anfrage in `_meta`, `server/discover`, `subscriptions/listen`, `resultType`) neben
  2025-11-25 und älter. Der Server erkennt die Fassung an jeder Anfrage. Der Client fragt erst mit `server/discover`; bei einem Fehler folgt `initialize`,
  bei 5 s Schweigen laufen beide, beendet sich der Server daran, startet er neu und bekommt gleich `initialize` (gemerkt bis zum Ende von ScriptX).
- `AITools`: `returns` → `outputSchema`/`structuredContent` (nur Objekte, Pflichtfelder der obersten Ebene geprüft). `MCPClient.listTools()` liefert `returns`.
- `MCPClient.callTool(…, { onProgress })`, Ereignis `mcp.progress`; Fortschritt verlängert die 5 Minuten auch ohne `onProgress`.
- Geprüft mit Claude Code 2.1.341 (`claude -p`, `MCP_SDK_GENERATION=v2`): neue Fassung ausgehandelt, Abo, Fortschritt und `structuredContent` kamen an.
  In der Claude-App nach Neustart (2026-12-19): Auflisten und Nachschlagen gehen; sie verbindet lokale Server derzeit noch mit `initialize`.
- Nicht umgesetzt: Rückfragen (Elicitation), MCP Apps, Server im Netz (Ressourcen und Prompts: siehe K4e). Sampling, Roots und Logging sind seit 2026-07-28 veraltet.

**Ressourcen und Prompts 2026-12-19** (K4e, API vom Nutzer freigegeben):
- `AITools`: `addResource({name, title, description, mimeType, read})`, `addPrompt({name, title, description, arguments, run})`, `removeResource`/`removePrompt`,
  `resources`/`prompts`. Alles läuft über `tools.*`: `tools.open`/`update` tragen drei Listen, `tools.call` sagt mit `kind`, was gemeint ist, `tools.result` trägt
  `contents` bzw. `messages`. In Swift bündelt `ToolOffer` die drei Listen (Register, Socket, `ToolCatalog`); Scripts auf Abruf können damit beides.
- Adresse `script://<Script>/<Name>` vergibt `MCPServer` (nicht `scriptx://`, das startet Scripts). Namen und Adressen zeigen wie bei Werkzeugen nie auf ein anderes Script.
- `MCPServer`: `resources/list`, `resources/read`, `resources/templates/list` (immer leer), `prompts/list`, `prompts/get`; `list_changed` je Liste, in der neuen Fassung nur
  bestellte. Fehlercodes: unbekannte Ressource -32002 (alt) bzw. -32602 (neu), unbekannter Prompt oder fehlende Angabe -32602, Fehler im Script -32603.
- `MCPClient`: `listResources`, `listResourceTemplates`, `readResource`, `listPrompts`, `getPrompt`. Kennt ein Server die Listen nicht (-32601), sind sie leer.
  Es gilt die Freigabe je Script und Server, auch eine schon erteilte; der Text der Rückfrage nennt das Lesen jetzt mit.
- Was die Programme zeigen: Claude Code laut Doku `@` (Ressourcen; die KI liest sie auch von sich aus) und `/mcp__scriptx__<name>` (Prompts, Argumente durch Leerzeichen);
  Änderungen an beiden Listen übernimmt es nur interaktiv, nicht mit `-p`. Claude-App 19.39161.4 laut Programmcode (keine Doku): Plus-Menü, Untermenü des Servers,
  Prompts mit Argumenten über einen Dialog, Ressourcen hängt der Nutzer an. Was die KI selbst holen soll, bleibt ein Werkzeug.
- Geprüft mit Claude Code 2.1.341 (`claude -p`, eigener `SCRIPTX_MCP_DIR`, `KI-Werkzeuge.js`), alte und neue Fassung (`MCP_SDK_GENERATION=v1`/`v2`): Ressource gelistet
  und gelesen, Prompt mit Argument geholt. `MCPClient` gegen `scriptx mcp`: alle fünf Methoden.
- Geprüft in der Claude-App (2026-12-19, vom Nutzer): Ressource aus `KI-Werkzeuge.js` angehängt, Claude gab den Inhalt richtig wieder (`resources/read` im Protokoll);
  Prompt `woche_planen` mit „KW 52“ gewählt, er kommt als angehängter Text in den Chat und Claude plante die Woche.
  Bei `list_changed` holt die Claude-App nur die Werkzeuge neu; Ressourcen und Prompts fragt sie nur beim Start ab. Das Script muss also schon laufen oder auf Abruf bereitstehen.
- **Noch offen:** `list_changed` in einer interaktiven Sitzung, Ressourcen auf Abruf in der App,
  Bilder als Ressource in den KI-Apps.
- Nicht umgesetzt, weil Claude es nicht zeigt bzw. nicht unterstützt: eigene Adressvorlagen in `AITools`, Meldungen über geänderte Inhalte (`resources/updated`).

**Geprüft am 2026-12-12 in Claude Code** (`claude mcp add`): `notizen_lesen` lieferte die Liste; `notiz_vorschlagen` zeigte den Alert,
der Nutzer übernahm, die Notiz stand danach in der Liste. Werkzeuge, die erst während der Sitzung kamen, übernahm Claude Code (`list_changed`).

**Geprüft am 2026-12-12 in der Claude-App** (vom Nutzer): Eintrag per Knopf, Connector sichtbar, alle Punkte unten wie erwartet. Die Testliste bleibt zum Nachprüfen:

1. Einstellungen › KI › „In Claude eintragen“, Claude-App neu starten; ScriptX erscheint dort als Connector/MCP-Server.
2. `examples/KI-Werkzeuge.js` in ScriptX starten, dann in der Claude-App fragen: „Was steht in meinen ScriptX-Notizen?“ → Aufruf von
   `notizen_lesen`; „Schlag eine Notiz vor“ → Alert in ScriptX.
3. Werkzeuge, die erst nach dem Start der Claude-App kommen: Übernimmt die Claude-App `list_changed`? Falls nicht: Ausweg überlegen
   (z. B. festes Werkzeug `scriptx_werkzeuge` + `scriptx_aufrufen`).
4. Script beenden → Werkzeuge verschwinden bzw. melden „nicht mehr bereit“.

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

### K5: Umsetzung (Apple Intelligence, mit Werkzeugen)

- FoundationModels (ab macOS 26, alles hinter `#available`); Zustand aus `SystemLanguageModel.default.availability`:
  `deviceNotEligible` → `notInstalled`, `appleIntelligenceNotEnabled` → `notLoggedIn`, `modelNotReady` → `noModel`.
  Einstellungen › KI: `setup.builtIn` – statt Terminal-Schritten „Systemeinstellungen öffnen“.
- `model`: `null`/`"general"` oder `"contentTagging"`. Keine Bilder (`invalid_params`). Verlauf: `Transcript` je Gespräch im Speicher
  (20 Gespräche); je Anfrage eine neue `LanguageModelSession` aus dem Verlauf, damit sie die Werkzeuge dieser Anfrage bekommt.
  Zu langes Gespräch → `limit_reached`, Schutzregeln/Ablehnung → `refused`.
- Werkzeuge: `ai.tools` im Kern (gleiche Form wie `AITools.add`, Prüfung `checkAITool` in `ai.js`). `ai.ask` schickt `tools` mit;
  ein Anbieter ohne `supportsTools` lehnt sie ab (`invalid_params`) – Claude, Codex, Ollama bekommen weiterhin keine Werkzeuge.
  Aufruf: `ScriptTool` (Arguments = `GeneratedContent`, Schema aus dem JSON-Schema über `AppleSchema`/`DynamicGenerationSchema`) →
  `AIRequest.callTool` → `AIHost` sendet `ai.tool {id, call, tool, arguments}` → Script → `ai.toolResult {call, text, isError}`.
  Fehler des Werkzeugs gehen als „Fehler: …“ an das Modell; Rückgabe Text oder JSON, Bilder nicht. 5 Minuten Frist, Abbrechen beendet offene Aufrufe.
- Probe 2026-12-12 per CLI (`.build/debug/scriptx run KI-Apple --root examples --no-ui`): beide Werkzeuge aufgerufen, richtige Antwort, 6,5 s.

**In der App geprüft** (2026-12-12, vom Nutzer: alles funktioniert):

1. Einstellungen › KI › Apple Intelligence zeigt „Bereit“; Probeanfrage.
2. `examples/KI-Apple.js` in der App starten: Rückfrage „KI nutzen?“ (lokal), dann Antwort mit Uhrzeit und Summe.
3. Eigene Frage über die Argumente oder ein eigenes Werkzeug; Rückfrage im selben Gespräch.

### Sonstiges

- K3 und K6 sind committet (2026-12-12, Commit „KI-Anbieter ChatGPT (K3) und Ollama (K6) …“, nicht gepusht). Commit nur, wenn der Nutzer es möchte; pushen nur auf Wunsch.
- `tools/build-mac.sh` beendet ein laufendes ScriptX ohne Nachfrage – vorher fragen. Es legt jetzt auch die Übersetzungs-Bündel neben `build/scriptx`.
- Installiert: `/Applications/ScriptX.app` und `build/scriptx` mit allen drei Anbietern und K4 (2026-12-12 abends).
- Der Swift-Build warnt in `ClaudeCodeProvider.swift` (`Any?` zu `Any`); Build und Tests laufen trotzdem durch.

**Startsatz für die neue Sitzung:** „Lies docs/ki-plan.md und teste K3 mit echtem Codex“ (sobald die OpenAI-Anmeldung klappt) – oder eine Erweiterung wie `ai.think`.

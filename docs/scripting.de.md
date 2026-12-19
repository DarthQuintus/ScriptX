# Scripts für ScriptX schreiben

[English](scripting.md) · **Deutsch** · Zurück zur [README](../README.de.md)

Deine Scriptable-Scripts laufen in ScriptX unverändert. Diese Anleitung zeigt, was **nur ScriptX** kann: KI, Werkzeuge für KI-Apps,
Menüleiste, Zeitpläne und Knöpfe in Widgets. Für alles andere gilt die [Scriptable-Dokumentation](https://docs.scriptable.app).

Jeder Abschnitt hat ein kleines Beispiel. Vollständige Scripts liegen im Ordner [examples](../examples); hast du beim ersten Start einen eigenen
Ordner mit „Beispiele dazulegen“ gewählt, sind sie schon da.

## 1. In beiden Apps laufen: erst prüfen, wo das Script läuft

Scriptable auf iPhone und iPad kennt diese Extras nicht. Soll ein Script dort weiter funktionieren, prüfe zuerst:

```js
if (typeof ScriptX === "undefined") {
  // Scriptable auf iPhone/iPad – auf dem gewohnten Weg
} else {
  console.log(`ScriptX ${ScriptX.version} auf ${ScriptX.platform}`)
  if (ScriptX.supports("ai")) { /* … */ }
}
```

`ScriptX.supports(name)` sagt, ob es eine Fähigkeit gibt, z. B. `"ai"`, `"tools"`, `"widgets"`, `"calendar"`, `"contacts"`.

## 2. Eine KI fragen

```js
const ai = new AI()                       // der in Einstellungen › KI gewählte Anbieter
ai.instructions = "Antworte kurz."        // Regeln für das ganze Gespräch
try {
  const antwort = await ai.ask("Was ist die Hauptstadt von Australien?")
  console.log(antwort)
  console.log(await ai.ask("Und wie viele Menschen leben dort?")) // Rückfrage im selben Gespräch
} catch (e) {
  console.error(`${e.code}: ${e.message}`)
}
```

**Damit es klappt**, richte einmal einen Anbieter unter **Einstellungen › KI** ein. ScriptX zeigt dort, was fehlt, und hat einen Knopf „Probeanfrage“.

| Anbieter | `new AI("…")` | Was du brauchst | Wohin die Daten gehen |
|---|---|---|---|
| Claude | `"claude"` | Claude-Abo, [Claude Code](https://claude.com/claude-code) installiert und angemeldet | Anthropic |
| ChatGPT | `"chatgpt"` | ChatGPT-Konto, [Codex](https://github.com/openai/codex) installiert und angemeldet | OpenAI |
| Ollama | `"ollama"` | [Ollama](https://ollama.com) läuft mit mindestens einem Modell | bleibt auf dem Mac |
| Apple Intelligence | `"apple"` | macOS 26 oder neuer, Apple Intelligence eingeschaltet | bleibt auf dem Mac |

ScriptX nutzt nie API-Schlüssel und weicht nie von selbst auf einen anderen Anbieter aus. Beim ersten Mal fragt ScriptX, ob das Script die KI
nutzen darf; erlaubte Scripts stehen unter Einstellungen › KI.

**Was es gibt:**

| | |
|---|---|
| `ai.ask(frage, bilder)` | Schickt eine Frage; liefert den Antworttext. `bilder` ist optional: ein `Image` oder `Data` (PNG/JPEG) oder eine Liste davon. Nicht mit Apple Intelligence. |
| `ai.instructions` | Regeln für das ganze Gespräch („Antworte auf Englisch“, „Nur Code ausgeben“). |
| `ai.model` | z. B. `"sonnet"` oder `"opus"` bei Claude, ein Modellname bei Ollama; `null` = Voreinstellung. |
| `ai.onText = (neu, gesamt) => …` | Wird aufgerufen, während die Antwort eintrifft, z. B. um sie live zu zeigen. |
| `ai.reset()` | Vergisst das Gespräch; das nächste `ask()` beginnt neu. |
| `ai.cancel()` | Bricht die laufende Anfrage ab; `ask()` schlägt dann mit `cancelled` fehl. |
| `ai.limits` | Nach einer Antwort: Verbrauch des Abos, `{fiveHour, sevenDay}` mit `{used (0–1), resetsAt}` – oder `null`, wenn unbekannt. |
| `await AI.providers()` | Alle Anbieter mit `available`, `reason` (was fehlt), `preferred`, `models` und `tools`. |

**Fehler** haben einen `code`: `login_required` (im Programm des Anbieters anmelden), `limit_reached` (Abo-Grenze erreicht oder Gespräch für
Apple Intelligence zu lang), `refused` (du hast das Script nicht erlaubt), `cancelled`, `invalid_params`.

**Die KI Funktionen deines Scripts aufrufen lassen** (nur Apple Intelligence, siehe `examples/KI-Apple.js`):

```js
const ai = new AI("apple")
ai.tools = [{
  name: "addieren",
  description: "Rechnet zwei Zahlen zusammen.",
  parameters: { type: "object", properties: { a: { type: "number" }, b: { type: "number" } }, required: ["a", "b"] },
  run: ({ a, b }) => ({ summe: a + b }),   // darf auch async sein; Text oder Objekt zurückgeben
}]
console.log(await ai.ask("Was ist 1234 plus 4321?"))
```

Die KI bekommt nur die Werkzeuge, die dein Script mitgibt – nie Zugriff auf Dateien oder Befehle des Macs.

## 3. Werkzeuge für KI-Apps anbieten (MCP)

Andersherum: Solange dein Script läuft, kann eine KI-App wie die Claude-App Funktionen aufrufen, die dein Script anbietet.
Einmal einrichten unter **Einstellungen › KI › Werkzeuge für KI-Apps (MCP)** („In Claude eintragen“). Vollständig: `examples/KI-Werkzeuge.js`.

```js
const notizen = ["Milch kaufen"]
const tools = new AITools("Notizen")
tools.add({ name: "notizen_lesen", description: "Liefert alle Notizen.", run: () => notizen })
tools.add({
  name: "notiz_anlegen",
  description: "Legt eine Notiz an.",
  parameters: { type: "object", properties: { text: { type: "string" } }, required: ["text"] },
  run: ({ text }) => { notizen.push(text); return "Angelegt." },
})
tools.open()   // das Script läuft weiter, bis tools.close() oder du es stoppst
```

Dann frag in der Claude-App z. B. „Was steht in meinen ScriptX-Notizen?“. Jeder Aufruf steht in der Konsole des Scripts.
Tipp: Frag mit einem `Alert` nach, bevor ein Werkzeug etwas ändert.

**Hinweise, Fortschritt, Abbruch:** `readOnly: true` (ändert nichts) und `destructive: true` (kann etwas löschen oder überschreiben) helfen der
KI-App zu entscheiden, ob sie dich vorher fragt. Für längere Arbeiten bekommt `run` einen zweiten Parameter:

```js
tools.add({
  name: "alle_laden",
  readOnly: true,
  run: async (args, call) => {
    const texte = []
    for (let i = 0; i < adressen.length; i++) {
      if (call.isCancelled) return                       // die KI-App will die Antwort nicht mehr; auch: call.onCancel(() => …)
      texte.push(await new Request(adressen[i]).loadString())
      call.progress((i + 1) / adressen.length, `${i + 1} geladen`)   // 0 bis 1, Text freiwillig
    }
    return texte
  },
})
```

ScriptX wartet 5 Minuten auf eine Antwort; jeder Fortschritt verlängert das.

**Strukturierte Ergebnisse:** Mit `returns` (JSON-Schema mit `type: "object"`) beschreibst du, was ein Werkzeug liefert. Die KI-App bekommt das
Ergebnis dann auch als Daten, nicht nur als Text. `run` muss dafür ein Objekt mit allen Feldern aus `required` zurückgeben:

```js
tools.add({
  name: "heute",
  returns: { type: "object", properties: { kcal: { type: "number" } }, required: ["kcal"] },
  run: () => ({ kcal: 1850 }),
})
```

**Ressourcen und Prompts:** Neben Werkzeugen kann ein Script Inhalte zum Anhängen (Ressourcen) und fertige Anfragen (Prompts) anbieten:

```js
tools.addResource({
  name: "notizen",
  title: "Alle Notizen",               // Anzeige im Menü
  description: "Die aktuelle Liste",
  mimeType: "text/markdown",           // freiwillig; Text, Image, Data oder ein Objekt (geht als JSON hinaus)
  read: () => notizen.join("\n"),      // läuft erst, wenn die KI-App fragt; darf async sein
})
tools.addPrompt({
  name: "woche",
  title: "Woche planen",
  arguments: [{ name: "woche", description: "z. B. KW 52", required: true }],
  run: ({ woche }) => `Plane ${woche} mit diesen Notizen:\n${notizen.join("\n")}`,
})
```

- `run` eines Prompts liefert Text oder eine Liste wie `[{ role: "user", content: "…" }, { role: "assistant", content: "…" }]`. Die Werte der
  Argumente sind immer Text. `read(call)` und `run(args, call)` bekommen dasselbe `call` wie Werkzeuge.
- Die Claude-App fragt Ressourcen und Prompts nur beim Start ab. Starte also erst dein Script und dann Claude, oder schalte **Werkzeuge auf Abruf bereitstellen** ein.
- Claude-App: Beides steht im **+**-Menü beim Connector ScriptX; eine Ressource hängst du selbst an. Claude Code: `@` für Ressourcen (Claude kann sie
  auch von sich aus lesen), `/` für Prompts, z. B. `/mcp__scriptx__woche 52`. Was Claude selbst holen soll, ist als Werkzeug besser aufgehoben.
- Die Adresse einer Ressource vergibt ScriptX: `script://<Script>/<Name>`. Entfernen mit `removeResource(name)` und `removePrompt(name)`.

**Auf Abruf:** Rechtsklick auf die Kachel › **Automatisch ausführen …** › **Werkzeuge auf Abruf bereitstellen**. Die KI-App sieht Werkzeuge, Ressourcen und Prompts dann immer,
und ScriptX startet das Script erst beim Aufruf (`config.runsForTools` ist dann `true`). Nach 2 Minuten ohne Aufruf schließt ScriptX die
Werkzeuge wieder; was bleiben soll, gehört also in eine Datei oder den Schlüsselbund. Rufe `open()` auch in diesem Fall auf und zeige beim Start keine Fenster.

### Scripts von der KI schreiben lassen

Unter **Einstellungen › KI › Scripts mit der KI schreiben** schaltest du Werkzeuge ein, die ScriptX selbst mitbringt. Anfangs sind alle aus:

| Schalter | Werkzeuge | Was du entscheidest |
|---|---|---|
| Scripts lesen | `scriptx_list_scripts`, `scriptx_read_script`, `scriptx_api_reference` | – |
| Scripts ausführen | `scriptx_run_script`, `scriptx_preview_widget`, `scriptx_read_console` | ScriptX fragt beim ersten Mal und nach jeder Änderung des Scripts |
| Änderungen vorschlagen | `scriptx_propose_script` | Du siehst die Änderungen Zeile für Zeile; gesichert wird erst mit „Übernehmen“ |

Dann z. B.: „Schreib mir ein Widget mit dem nächsten Feiertag und prüf, ob es läuft.“ Der vorige Stand bleibt im Versionsverlauf.
Die KI-App bekommt den Quelltext deiner Scripts: Schlüssel gehören in den Schlüsselbund, nicht ins Script.

## 4. Werkzeuge anderer MCP-Server nutzen

Dein Script kann auch selbst Werkzeuge aufrufen: von MCP-Servern, die du unter **Einstellungen › KI › MCP-Server für Scripts** einträgst.
Dort gibst du Name, Befehl (aus der Anleitung des Servers, z. B. `npx -y @modelcontextprotocol/server-github`) und nötige Umgebungsvariablen an.
„Prüfen“ startet den Server und zeigt, ob er antwortet. Ein Script kennt nur den Namen; eintragen kann es keine Server.

```js
const github = new MCPClient("github")
const tools = await github.listTools()      // [{name, description, parameters, returns, readOnly, destructive}]
const r = await github.callTool("search_repositories", { query: "scriptable widget" })
console.log(r.text)                         // r.images: [Image], r.data: strukturierte Daten oder null
```

Ressourcen (Inhalte) und Prompts (fertige Anfragen) eines Servers gehen genauso:

```js
const dateien = await github.listResources()       // [{uri, name, title, description, mimeType}]
const datei = await github.readResource(dateien[0].uri)
console.log(datei.text)                             // datei.images: [Image], datei.contents: [{uri, mimeType, text, data}]
const prompts = await github.listPrompts()          // [{name, title, description, arguments}]
const p = await github.getPrompt("review", { pr: "12" })
console.log(p.text)                                 // p.messages: [{role, text, images}]; z. B. weiter an new AI().ask(p.text)
```

Manche Server nennen nur Muster wie `file:///{path}`: `listResourceTemplates()` liefert sie als `uriTemplate`; den Platzhalter ersetzt du selbst und
gibst die Adresse an `readResource`. Bietet ein Server nichts davon an, sind die Listen leer.

- Vor der ersten Nutzung fragt ScriptX je Script und Server einmal nach, nach einer Änderung des Befehls wieder. Danach darf das Script alle
  Werkzeuge des Servers aufrufen und alle Ressourcen und Prompts lesen. Entziehen: **Einstellungen › Sicherheit**.
- Fehler tragen `e.code`: `not_found` (Server nicht eingetragen oder keine Ressource unter dieser Adresse), `cancelled` (nicht erlaubt), `tool_error` (das Werkzeug meldet einen Fehler,
  Text in `e.message`), `host_error` (Server startet oder antwortet nicht).
- Ein Aufruf schlägt fehl, wenn 5 Minuten lang weder Antwort noch Fortschritt kommt. Lange Aufrufe verfolgst du mit
  `callTool(name, args, { onProgress: (p) => console.log(p.progress, p.total, p.message) })`; `total` und `message` können `null` sein, und nicht jeder Server meldet Fortschritt.
- Der Server startet beim ersten Aufruf und endet mit dem Lauf (früher mit `github.close()`). Im Widget heißt das: Er startet bei jeder Aktualisierung neu.
- `await MCPClient.servers()` nennt die eingetragenen Namen, `ScriptX.supports("mcp")` sagt, ob diese Fassung es kann.
- Es gehen nur Server, die als Programm auf deinem Mac laufen (stdio), keine Adressen im Netz. Die Werte der Variablen liegen im Schlüsselbund, Scripts können sie nicht lesen.

## 5. Ein Script in der Menüleiste zeigen

Rechtsklick auf eine Kachel › **Automatisch ausführen …** › **In der Menüleiste zeigen**. ScriptX lässt das Script dann regelmäßig laufen und
zeigt das Ergebnis als Eintrag in der Menüleiste. Vollständig: `examples/Menueleiste.js`.

```js
if (typeof ScriptX !== "undefined" && config.runsInMenuBar) {
  if (args.menuBarAction === "reset") { /* „Zurücksetzen“ gewählt */ }
  ScriptX.setMenuBar({
    title: "21 °C",                   // Text in der Menüleiste
    symbol: "thermometer",            // Name eines SF Symbols (optional)
    items: [
      "Stand 10:15",                  // einfache Zeile
      "-",                            // Trenner
      { title: "Zurücksetzen", action: "reset", symbol: "arrow.counterclockwise" },
      { title: "Webseite öffnen", url: "https://example.com" },
    ],
    refreshAfter: new Date(Date.now() + 15 * 60 * 1000), // nächste Aktualisierung (sonst alle 5 Minuten)
  })
}
```

Ein Eintrag kann außerdem `checked`, `disabled` und eigene `items` (Untermenü) haben. Wählst du einen Eintrag mit `action`, läuft das Script
erneut mit diesem Wert in `args.menuBarAction`. **Kein `setMenuBar`?** Setzt das Script stattdessen ein Widget (`Script.setWidget`), baut ScriptX
den Eintrag daraus: Der erste Text wird zum Titel, weitere Texte und Daten kommen ins Menü. Die meisten Widget-Scripts funktionieren also so, wie sie sind.

## 6. Nach Zeitplan ausführen

Rechtsklick auf eine Kachel › **Automatisch ausführen …** und einen Zeitplan anlegen: alle paar Minuten, täglich zu einer Uhrzeit (auf Wunsch an
bestimmten Wochentagen), beim Start von ScriptX oder wenn der Mac aufwacht. Das Script erfährt, warum es läuft:

```js
if (config.runsOnSchedule) {
  console.log(`Gestartet durch: ${args.trigger}`)   // "interval", "daily", "launch" oder "wake"
}
```

Zeitpläne laufen nur, solange ScriptX läuft (in den Einstellungen „Bei der Anmeldung starten“ einschalten). Ein verpasster Abstand wird einmal
nachgeholt, ein verpasster täglicher Lauf nicht. Wer eine Menüleiste oder einen Zeitplan einrichtet, vertraut dem Script damit; ScriptX fragt nie aus einem Zeitgeber nach.

## 7. Knöpfe, Schalter und Fortschritt in Widgets

Schreibtisch-Widgets in ScriptX reagieren auf Klicks. Ein Klick lässt das Script erneut als Widget laufen, mit `args.widgetAction`,
und zeigt dann das neue Ergebnis. Diese Befehle gibt es in Scriptable nicht – darum absichern:

```js
const w = new ListWidget()
let zahl = Keychain.contains("zahl") ? Number(Keychain.get("zahl")) : 0
if (args.widgetAction?.id === "plus") zahl++
Keychain.set("zahl", String(zahl))
w.addText(`Zähler: ${zahl}`)

if (typeof ScriptX !== "undefined") {
  w.addButton("+1", { id: "plus" })
  w.addToggle("Nachtmodus", false, { id: "nacht" })   // args.widgetAction.isOn = gewünschter Zustand
  w.addRefreshButton("Neu laden")                      // lässt das Script nur neu laufen
  w.addProgress(65, { style: "linear", progressColor: Color.green() })  // 0–100; Vorgabe "circular"
}
Script.setWidget(w)
```

Auch ein ganzer Stack lässt sich anklicken: `stack.setAction("Beschreibung für VoiceOver", { id: "oeffnen" })`.
Knöpfe wirken nur, solange ScriptX läuft.

## 8. Gut zu wissen

- **Was auf dem Mac anders ist** (Schlüsselbund, Mitteilungen, Kurzbefehle, Dialoge): Hilfe › „Was ist auf dem Mac anders?“ in der App.
- **Links auf Scripts:** `URLScheme.forRunningScript()` liefert eine `scriptx://`-Adresse. Vorhandene `scriptable:///run/…`-Links lenkt ScriptX auf sich um.
- **Typen für VS Code:** Einstellungen › Ordner legt Typen für die ganze Schnittstelle (mit den ScriptX-Extras) in den Scripts-Ordner.
- **Der Editor** in ScriptX schlägt alle diese Klassen und Befehle beim Tippen vor.

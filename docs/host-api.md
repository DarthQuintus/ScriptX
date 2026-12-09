# Host-Schnittstelle v1

Die Schnittstelle zwischen dem plattformneutralen JS-Kern (`core/`) und der jeweiligen Hülle
(`hosts/mac`, `hosts/linux`, `hosts/test`). Maschinenlesbar in `core/src/host-api.js`.
Ein Test prüft, dass jeder Aufruf hier dokumentiert und im Mock-Host umgesetzt ist.

Ziel: **so schmal wie möglich**. Alles, was sich in reinem JS bauen lässt (Color, Font, Data,
Widget-Bäume, Formatierer …), gehört in den Kern, nicht hierher.

## Transport

Der Host stellt dem Kern ein Objekt mit drei Funktionen bereit; alle Nachrichten sind JSON-Strings.

| Funktion | Richtung | Zweck |
|---|---|---|
| `callSync(request) → response` | Kern → Host | synchroner Aufruf, Antwort sofort |
| `post(request)` | Kern → Host | asynchroner Aufruf, Antwort kommt später über `onMessage` |
| `onMessage(fn)` | Host → Kern | Antworten auf `post` und Ereignisse |

```jsonc
// Anfrage (id nur bei post)
{ "v": 1, "id": 7, "name": "net.request", "params": { "url": "https://…" } }
// Antwort
{ "id": 7, "ok": true,  "result": { … } }
{ "id": 7, "ok": false, "error": { "code": "network", "message": "…" } }
// Ereignis
{ "event": "web.message", "data": { "id": "w1", "message": … } }
```

Warum synchron *und* asynchron: Teile der Scriptable-API sind synchron (`FileManager.readString`,
`Keychain.get`, `Pasteboard.paste`, `importModule`). Diese Aufrufe müssen ohne Promise antworten.
Folge für Linux: Scripts laufen direkt in libjavascriptcoregtk, nicht hinter einer rein asynchronen WebView-IPC.

## Fehler

`error.code` ist einer von:

| Code | Bedeutung |
|---|---|
| `unsupported` | Fähigkeit fehlt auf dieser Plattform (zusätzlich `feature`, `platform`) |
| `not_found` | Datei, Eintrag o. Ä. existiert nicht |
| `invalid_params` | Parameter fehlen oder sind falsch |
| `cancelled` | Nutzer hat abgebrochen |
| `network` | Netzwerkfehler |
| `unknown_call` | Aufruf unbekannt |
| `host_error` | sonstiger Fehler |

Der Kern macht daraus `HostError` bzw. `UnsupportedError` (siehe `core/src/errors.js`).
Ruft ein Script eine Fähigkeit auf, die der Host in `host.info` nicht meldet, wirft der Kern
`UnsupportedError`, ohne den Host zu fragen.

## Binärdaten

Binärdaten werden als Base64 übertragen (`encoding: "base64"`). Ab etwa 1 MB sollen Hosts später
Datei-Handles übergeben (Erweiterung v1.1, noch offen).

## Aufrufe

### meta

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `host.info` | sync | – | `{apiVersion, platform, hostVersion, capabilities[], locale, languages[], darkMode, device}` |
| `log.write` | sync | `{level: "log"\|"warn"\|"error", text}` | `null` |

Fähigkeiten: `fs`, `net`, `ui`, `web`, `secret`, `clipboard`, `notify`, `photos`, `widgets`.

`device` (für `Device`, alle Felder optional):
`{name, model, systemName, systemVersion, kind: "mac"|"pad"|"phone"|"pc", screen: {width, height, scale}, battery: {level, state: "full"|"charging"|"discharging"}}`.
`locale` ist ein BCP-47-Tag (`de-DE`); der Kern macht daraus für Scripts die Scriptable-Form `de_DE`.

### fs – Dateien (Fähigkeit `fs`)

Pfade sind absolut. Die Wurzeln liefert `fs.roots`; auf dem Mac ist `icloud` der Scriptable-Ordner.

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `fs.roots` | sync | – | `{icloud, local, cache, temp}` |
| `fs.read` | sync | `{path, encoding: "utf8"\|"base64"}` | `{data}` |
| `fs.write` | sync | `{path, data, encoding}` | `null` (Elternordner muss existieren) |
| `fs.list` | sync | `{path}` | `{names[]}` (sortiert, nur direkte Einträge) |
| `fs.stat` | sync | `{path}` | `{exists, isDirectory, size, created, modified, downloaded}` (Zeiten in ms; `downloaded: false` = nur iCloud-Platzhalter) |
| `fs.mkdir` | sync | `{path, recursive}` | `null` |
| `fs.remove` | sync | `{path}` | `null` (rekursiv) |
| `fs.move` | sync | `{from, to}` | `null` |
| `fs.copy` | sync | `{from, to}` | `null` |
| `fs.download` | async | `{path}` | `null` – lädt eine iCloud-Datei herunter |

### net (Fähigkeit `net`)

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `net.request` | async | `{url, method, headers, body (base64) \| null, timeout (s), followRedirects, allowInsecure}` | `{status, headers, body (base64), url}` |

Ein HTTP-Fehlerstatus (404, 500 …) ist kein Fehler, sondern ein normales Ergebnis. Fehler `network` nur,
wenn keine Antwort kam (keine Verbindung, Zeitüberschreitung, ungültige URL).

### ui – Oberfläche (Fähigkeit `ui`)

Der Kern schickt fertige Modelle; der Host zeigt sie nur an.

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `ui.alert` | async | `{title, message, actions: [{title, style}], textFields: [{placeholder, text, secure}], sheet}` | `{index, texts[]}`; `index = -1` bei Abbruch |
| `ui.table` | async | `{id, rows[], fullscreen}` | `null` sobald geschlossen; Auswahl über Ereignis `ui.tableSelect` |
| `ui.quicklook` | async | `{path}` oder `{data, encoding}` | `null` |
| `ui.pickFile` | async | `{types[], multiple}` | `{paths[]}` (leer bei Abbruch) |
| `ui.exportFile` | async | `{path}` oder `{data, encoding, name}` | `{path}` oder `{path: null}` |
| `ui.share` | async | `{items[]}` | `null` |

### web – WebView (Fähigkeit `web`)

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `web.open` | async | `{id, html?, url?, baseURL?, fullscreen, present}` | `null` |
| `web.evaluate` | async | `{id, js, useCallback}` | `{result}` |
| `web.close` | async | `{id}` | `null` |

Ereignisse: `web.message {id, message}`, `web.closed {id}`.

### secret – Schlüsselbund (Fähigkeit `secret`)

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `secret.get` | sync | `{key}` | `{value}`, sonst Fehler `not_found` |
| `secret.set` | sync | `{key, value}` | `null` |
| `secret.remove` | sync | `{key}` | `null` |
| `secret.contains` | sync | `{key}` | `{exists}` |

### sys – System

| Aufruf | Modus | Fähigkeit | Parameter | Ergebnis |
|---|---|---|---|---|
| `sys.clipboardRead` | sync | `clipboard` | – | `{text}` |
| `sys.clipboardWrite` | sync | `clipboard` | `{text}` | `null` |
| `sys.openURL` | async | – | `{url}` | `{opened}` |
| `sys.sleep` | async | – | `{ms}` | `null` nach `ms` Millisekunden (für `Timer`; JSContext hat kein `setTimeout`) |
| `sys.notify` | async | `notify` | `{title, subtitle, body, sound, openURL, scriptName, userInfo}` | `{id}` |
| `sys.photoSave` | async | `photos` | `{data (base64)}` | `null` |

### widget (Fähigkeit `widgets`)

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `widget.publish` | sync | `{tree, family, refreshAfter}` | `null` |

`tree` ist der JSON-Baum aus `ListWidget` (Format folgt in Phase 4).

## Ereignisse

| Ereignis | Daten |
|---|---|
| `web.message` | `{id, message}` |
| `web.closed` | `{id}` |
| `ui.tableSelect` | `{id, row}` |

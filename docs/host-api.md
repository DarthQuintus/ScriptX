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
| `cancelled` | Nutzer hat abgebrochen (auch: KI-Nutzung für dieses Script nicht erlaubt) |
| `network` | Netzwerkfehler |
| `unknown_call` | Aufruf unbekannt |
| `login_required` | KI-Anbieter fehlt oder ist nicht mit einem Abo angemeldet |
| `limit_reached` | Abo-Kontingent der KI aufgebraucht |
| `refused` | Die KI hat die Anfrage abgelehnt |
| `host_error` | sonstiger Fehler |

`error.message` schreibt der Host in der Sprache der Oberfläche (Mac: String Catalog von ScriptXKit, Deutsch/Englisch).
Der Kern macht daraus `HostError` bzw. `UnsupportedError` (siehe `core/src/errors.js`); seine eigenen Meldungen wählt er nach
`host.info().languages` (erste Sprache, die er kann: `de` oder `en`, sonst Deutsch – `core/src/messages.js`).
Hosts werten nie den Text einer Meldung aus: Abbrechen erkennt der Host am Feld `cancelled` im Lauf-Ergebnis.
Ruft ein Script eine Fähigkeit auf, die der Host in `host.info` nicht meldet, wirft der Kern
`UnsupportedError`, ohne den Host zu fragen.

## Binärdaten

Binärdaten werden als Base64 übertragen (`encoding: "base64"`). Ab etwa 1 MB sollen Hosts später
Datei-Handles übergeben (Erweiterung v1.1, noch offen).

## Aufrufe

### meta

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `host.info` | sync | – | `{apiVersion, platform, hostVersion, capabilities[], locale, languages[], darkMode, firstWeekday (1 = Sonntag), device}` |
| `log.write` | sync | `{level: "log"\|"warn"\|"error", text, line?}` – `line`: Zeile im Script bei einem Fehler, der dort entstand | `null` |

Fähigkeiten: `fs`, `net`, `ui`, `web`, `secret`, `clipboard`, `images`, `notify`, `callback`, `photos`, `photosRead`, `widgets`, `ai`, `tools`, `mcp`, `calendar`, `contacts`, `location`, `speech`.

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
| `fs.bookmarks` | sync | – | `{bookmarks: [{name, path}]}` – vom Nutzer angelegte Lesezeichen |
| `fs.tags` | sync | `{path, set (Liste oder null = nur lesen)}` | `{tags[]}` (Finder-Tags) |
| `fs.xattr` | sync | `{path, action: "list"\|"get"\|"set"\|"remove", name, value}` | `{names[], value}` (`value: null` = nicht vorhanden) |
| `fs.download` | async | `{path}` | `null` – lädt eine iCloud-Datei herunter |

### net (Fähigkeit `net`)

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `net.request` | async | `{url, method, headers, body (base64) \| null, timeout (s), followRedirects, allowInsecure}` | `{status, headers, body (base64), url}` |

Ein HTTP-Fehlerstatus (404, 500 …) ist kein Fehler, sondern ein normales Ergebnis. Fehler `network` nur,
wenn keine Antwort kam (keine Verbindung, Zeitüberschreitung, ungültige URL).

### ui – Oberfläche (Fähigkeit `ui`)

Der Kern schickt fertige Modelle; der Host zeigt sie nur an. Farben sind `{hex, alpha}` bzw. `{light, dark}`
(wie `Color.toJSON`), Schriften wie `Font.toJSON`, Bilder `{data}` (Base64, PNG/JPEG …).

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `ui.alert` | async | `{title, message, actions: [{title, style: "default"\|"destructive"\|"cancel"}], textFields: [{placeholder, text, secure}], sheet}` | `{index, texts[]}`; `index` zählt in `actions`, `-1` = ohne Auswahl geschlossen |
| `ui.table` | async | `{id, rows[], showSeparators, fullscreen}` | `null`, sobald die Tabelle geschlossen ist |
| `ui.tableUpdate` | sync | `{id, rows[], showSeparators}` | `null` (neuer Inhalt einer offenen Tabelle) |
| `ui.quicklook` | async | `{path}` oder `{data, name}`, `fullscreen` | `null`, sobald die Vorschau geschlossen ist |
| `ui.pickFile` | async | `{types[] (UTIs), multiple, directory}` | `{paths[]}` (leer bei Abbruch) |
| `ui.exportFile` | async | `{path}` oder `{data, name}` | `{paths[]}` (leer bei Abbruch) |
| `ui.share` | async | `{items: [{type: "text"\|"url"\|"file"\|"image", value}]}` (`image`: Base64) | `{completed, activityType}` |
| `ui.datePicker` | async | `{mode: "date"\|"time"\|"dateAndTime"\|"countdown", initial, min, max (ms), minuteInterval, countdown (s)}` | `{value}` (ms bzw. s bei `countdown`); `null` bei Abbruch |
| `ui.compose` | async | `{kind: "mail"\|"message", to[], cc[], bcc[], subject, body, isHTML, attachments[] (Pfade)}` | `{result: "sent"\|"cancelled"\|"unknown"}` |

Tabellenzeile in `rows[]`: `{height, isHeader, cellSpacing, backgroundColor, selectable, dismissOnSelect, cells[]}`;
Zelle: `{type: "text"\|"image"\|"button", title, subtitle, titleColor, subtitleColor, titleFont, subtitleFont,
align: "left"\|"center"\|"right", widthWeight, image, url, tappable, dismissOnTap}`.
Klickt der Nutzer eine auswählbare Zeile oder einen Knopf, sendet der Host `ui.tableSelect {id, row, cell}`
(`cell` = Index der Zelle bei Knöpfen, sonst `null`) und schließt die Tabelle selbst, wenn `dismissOnSelect`/`dismissOnTap` gesetzt ist.

### web – WebView (Fähigkeit `web`)

Eine WebView wird beim ersten Aufruf mit ihrer `id` angelegt (unsichtbar), lädt und rechnet auch ohne Fenster
und lebt bis zum Ende des Laufs. `web.present` zeigt sie in einem Fenster.

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `web.load` | async | `{id, html?, url?, file?, baseURL?, method?, headers?, intercept}` | `null`, sobald die Seite geladen ist |
| `web.evaluate` | async | `{id, js, useCallback}` | `{result}` – Wert des letzten Ausdrucks bzw. von `completion(…)`, JSON-fähig |
| `web.present` | async | `{id, fullscreen, intercept}` | `null`, sobald das Fenster geschlossen ist |
| `web.allowRequest` | sync | `{id, requestId, allow}` | `null` – Antwort auf `web.request` |

`js` läuft im globalen Bereich der Seite. Mit `useCallback` endet der Aufruf erst, wenn die Seite `completion(wert)` aufruft.
Hat der Nutzer das Fenster geschlossen (`web.present` ist fertig) und tut das Script danach 3 s lang nichts mehr außer
zu warten (Timer, Abfragen an die Seite), beendet der Kern den Lauf – außer es ist noch ein anderes Fenster offen.

Mit `intercept: true` meldet der Host jede Navigation als Ereignis `web.request {id, requestId, url, method, navigationType}`
und wartet auf `web.allowRequest` (nach 10 s ohne Antwort: erlauben).

### Bilder (Fähigkeit `images`)

`Image` lebt im Kern als Bytes + Größe; der Host liest und wandelt nur.

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `img.info` | sync | `{data}` | `{width, height, format}`; Fehler `invalid_params`, wenn kein lesbares Bild |
| `img.encode` | sync | `{data, format: "png"\|"jpeg", quality}` | `{data}` |
| `img.draw` | sync | `{width, height, scale, opaque, ops[]}` | `{data}` (PNG mit `width·scale` × `height·scale` Pixeln) |
| `img.symbol` | sync | `{name, size, weight, scale}` | `{data, width, height}` (PNG, Pixel); Fehler `not_found` bei unbekanntem Symbol |

`img.draw` zeichnet die gesammelten Befehle eines `DrawContext` in einem Rutsch. Koordinaten in Punkten, Ursprung oben links.
Farben wie `Color.toJSON`, Schriften wie `Font.toJSON` (`null` = Systemschrift 17 pt).

| Befehl | Felder |
|---|---|
| `fill` | `{op, path, color}` |
| `stroke` | `{op, path, color, lineWidth}` |
| `image` | `{op, image: {data}, rect}` – Bild in das Rechteck skaliert |
| `text` | `{op, text, font, color, align: "left"\|"center"\|"right", rect \| point}` – mit `rect` umbrechend, mit `point` einzeilig ab dem Punkt |

`path` ist eine Liste von Abschnitten: `["M", x, y]`, `["L", x, y]`, `["Q", cx, cy, x, y]`, `["C", c1x, c1y, c2x, c2y, x, y]`,
`["Z"]`, `["R", x, y, w, h]` (Rechteck), `["E", x, y, w, h]` (Ellipse), `["RR", x, y, w, h, rx, ry]` (abgerundetes Rechteck).

`img.symbol` zeichnet ein SF Symbol (Vorlagenbild, schwarz auf transparent) für `SFSymbol.image`. Der Kern merkt sich zusätzlich
den Namen, damit Widget-Renderer das Symbol selbst (und einfärbbar) darstellen können.

### secret – Schlüsselbund (Fähigkeit `secret`)

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `secret.get` | sync | `{key}` | `{value}`, sonst Fehler `not_found` (die Mac-App fragt vorher einmal nach dem Wert und sichert ihn) |
| `secret.set` | sync | `{key, value}` | `null` |
| `secret.remove` | sync | `{key}` | `null` |
| `secret.contains` | sync | `{key}` | `{exists}` |

### sys – System

| Aufruf | Modus | Fähigkeit | Parameter | Ergebnis |
|---|---|---|---|---|
| `sys.clipboardRead` | sync | `clipboard` | `{type: "text"\|"image"}` | `{text}` bzw. `{image}` (Base64-PNG); `null`-Wert, wenn leer |
| `sys.clipboardWrite` | sync | `clipboard` | `{text}` oder `{image}` | `null` |
| `sys.openURL` | async | – | `{url}` | `{opened}` |
| `sys.sleep` | async | – | `{ms}` | `null` nach `ms` Millisekunden (für `Timer`; JSContext hat kein `setTimeout`) |
| `sys.callbackURL` | async | `callback` | `{url}` – der Host hängt `x-source`, `x-success`, `x-error`, `x-cancel` an | `{parameters}`, sobald die andere App zurückspringt; Fehler `host_error` bzw. `cancelled` |
| `sys.notify` | async | `notify` | Mitteilung (siehe unten) | `{id}` |
| `sys.notifications` | async | `notify` | `{state: "pending"\|"delivered"}` | `{notifications: [Mitteilung + {deliveryDate, nextTriggerDate}]}` (ms oder `null`) |
| `sys.notifyRemove` | async | `notify` | `{state, ids}` (`ids: null` = alle) | `null` |
| `sys.photoSave` | async | `photos` | `{data (base64)}` | `null` |
| `sys.photosLatest` | async | `photosRead` | `{kind: "photo"\|"screenshot", count}` | `{images[] (Base64)}`, neueste zuerst |
| `sys.photosRemove` | async | `photosRead` | `{kind, count}` | `null`; das System fragt vorher nach |
| `sys.location` | async | `location` | `{accuracy: "best"\|"tenMeters"\|"hundredMeters"\|"kilometer"\|"threeKilometers"}` | `{latitude, longitude, altitude, horizontalAccuracy, verticalAccuracy}` |
| `sys.geocode` | async | `location` | `{latitude, longitude, locale}` | `{placemarks[]}` (Felder wie in Scriptable) |
| `sys.speak` | async | `speech` | `{text}` | `null`, sobald der Text gesprochen ist |
| `sys.dictate` | async | `speech` | `{locale}` | `{text}`, `text: null` bei Abbruch; braucht eine Oberfläche |

Mitteilung: `{id, title, subtitle, body, sound, badge, threadId, openURL, scriptName, userInfo, actions: [{title, url, destructive}], trigger}`.
`trigger` ist `null` (sofort), `{type: "date", date (ms)}` oder `{type: "calendar", weekday (1 = Sonntag, null = täglich), hour, minute, repeats}`.
Beim Antippen öffnet der Host `openURL`, sonst startet er `scriptName` mit der Mitteilung in `args.notification`.

### cal – Kalender und Erinnerungen (Fähigkeit `calendar`)

Beim ersten Aufruf fragt der Host den Nutzer um Erlaubnis (getrennt für Kalender und Erinnerungen); ohne sie kommt `host_error`.
Schreiben ist synchron, weil `save()`/`remove()` in Scriptable synchron sind. Zeiten in ms.

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `cal.calendars` | async | `{type: "event"\|"reminder"}` | `{calendars: [Kalender], defaultId}` |
| `cal.saveCalendar` | sync | `{id (null = neu), type, title, color}` | Kalender |
| `cal.removeCalendar` | sync | `{id}` | `null` |
| `cal.events` | async | `{start, end, calendarIds (null = alle)}` | `{calendars, events: [Termin]}` (Serientermine einzeln) |
| `cal.saveEvent` | sync | Termin + `recurrence` | `{id, occurrence}` |
| `cal.removeEvent` | sync | `{id, occurrence}` | `null` |
| `cal.reminders` | async | `{status: "all"\|"completed"\|"incomplete", calendarIds}` | `{calendars, reminders: [Erinnerung]}` |
| `cal.saveReminder` | sync | Erinnerung + `recurrence` | `{id, completionDate, creationDate}` |
| `cal.removeReminder` | sync | `{id}` | `null` |

Kalender: `{id, type, title, color (Hex), isSubscribed, allowsContentModifications, availabilities[]}`.
Termin: `{id, title, location, notes, start, end, isAllDay, availability: "busy"\|"free"\|"tentative"\|"unavailable"\|null, timeZone, calendarId, occurrence, attendees: [{isCurrentUser, name, status, type, role}]}`;
`occurrence` (ms) kennzeichnet einen einzelnen Termin einer Serie, geändert und gelöscht wird nur dieser.
Erinnerung: `{id, title, notes, isCompleted, priority, due, dueIncludesTime, completionDate, creationDate, calendarId}`.
`recurrence` ist `null` (unverändert) oder `{clear, add: [{frequency: "daily"\|"weekly"\|"monthly"\|"yearly", interval, daysOfTheWeek?, daysOfTheMonth?, monthsOfTheYear?, weeksOfTheYear?, daysOfTheYear?, setPositions?, endDate? | count?}]}`.

### contacts – Kontakte (Fähigkeit `contacts`)

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `contacts.containers` | async | – | `{containers: [{id, name}], defaultId}` |
| `contacts.groups` | async | `{containerIds (null = alle)}` | `{groups: [{id, name}]}` |
| `contacts.list` | async | `{containerIds, groupIds}` (`null` = ohne Einschränkung) | `{contacts: [Kontakt]}` |
| `contacts.persist` | async | `{changes: [{type, contact?, group?, containerId?}]}` | `{ids}` – vorläufige → endgültige Kennung neuer Einträge |

`type` ist `addContact`, `updateContact`, `deleteContact`, `addGroup`, `updateGroup`, `deleteGroup`, `addMember` oder `removeMember`; alle Änderungen gelten gemeinsam oder gar nicht.
Kontakt: `{id, namePrefix, givenName, middleName, familyName, nickname, organizationName, departmentName, jobTitle, birthday (ms), image (Base64), emailAddresses[], phoneNumbers[], postalAddresses[], socialProfiles[], urlAddresses[], dates[], available? (geladene Felder)}`;
Listeneinträge `{identifier, label, localizedLabel, value, …}`, Adressen mit `street, city, state, postalCode, country`, Datumswerte als `date` (ms). Fehlt `image` in einer Änderung, bleibt das Bild.

### ai – KI über das Abo (Fähigkeit `ai`)

Der Host startet das Programm des Anbieters als Unterprozess (Mac: `claude` = Claude Code, `chatgpt` = Codex) bzw. fragt den lokalen
Dienst (`ollama` = Ollama auf `127.0.0.1:11434`) bzw. das Modell im System (`apple` = Apple KI, ab macOS 26); bei beiden verlässt nichts den Mac.
Angemeldet wird nur dort; ScriptX sieht keine Zugangsdaten und weicht nie auf bezahlte API-Schlüssel aus. Die KI bekommt keine Werkzeuge des
Systems (keine Dateien, keine Befehle); nur Anbieter mit `tools: true` (Apple KI) rufen Werkzeuge auf, die das Script selbst mitgibt.

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `ai.providers` | async | – | `{providers: [{id, name, available, plan, reason, preferred, models, tools}]}`; `reason` sagt, was fehlt; `preferred` = vom Nutzer gewählt; `models` = lokal vorhandene Modelle (Ollama), sonst `[]`; `tools` = kann Werkzeuge des Scripts aufrufen |
| `ai.ask` | async | `{id, provider, prompt, instructions, model, images: [{mediaType, data (base64)}], session, tools: [{name, description, parameters (JSON-Schema)}]}` (`null` = Voreinstellung bzw. neues Gespräch; `provider: null` = gewählter Anbieter) | `{text, session, model, limits, provider}`; Fehler `login_required`, `limit_reached`, `refused`, `cancelled`, `invalid_params` (u. a. Werkzeuge bei einem Anbieter ohne `tools`) |
| `ai.cancel` | sync | `{id}` | `null`; das offene `ai.ask` endet mit `cancelled` |
| `ai.toolResult` | sync | `{call, text, isError}` | `null`; Antwort auf das Ereignis `ai.tool` |

Welchen Anbieter `provider: null` meint, wählt der Nutzer im Host (Mac: Einstellungen › KI). Ist er nicht bereit, schlägt die Anfrage
fehl; der Host weicht nie von selbst auf einen anderen Anbieter aus (die Daten gingen sonst an einen anderen Hersteller).
Während der Antwort sendet der Host `ai.delta`. `session` im nächsten `ai.ask` setzt das Gespräch fort.
`limits` ist `{fiveHour, sevenDay}` mit je `{used (0–1), resetsAt (ms)}` oder `null`, wenn unbekannt (Codex meldet nie Kontingente).
Codex liefert jeden Antworttext erst fertig; `ai.delta` kommt dann einmal je Textabschnitt.
Ollama: `model: null` = in den Einstellungen gewähltes Modell, sonst das erste; ein nicht geladenes Modell ergibt `invalid_params`.
Den Verlauf hält der Host im Speicher (höchstens 20 Gespräche); nach einem Neustart beginnt ein unbekanntes `session` neu.
Apple KI: kleines Modell im System (etwa 4000 Token je Gespräch, keine Bilder); `model` ist `null`, `"general"` oder `"contentTagging"`.
Verlauf wie bei Ollama im Speicher. Ist das Gespräch zu lang, endet `ai.ask` mit `limit_reached` (dann neues Gespräch).
Werkzeuge: Will die KI eines aufrufen, sendet der Host `ai.tool` `{id, call, tool, arguments}`; das Script antwortet mit `ai.toolResult`.
Ohne Antwort beendet der Host den Aufruf nach 5 Minuten mit Fehler; Abbrechen beendet auch offene Aufrufe.

### tools – Werkzeuge, Ressourcen und Prompts für KI-Apps (Fähigkeit `tools`, nur ScriptX)

Ein laufendes Script stellt Werkzeuge bereit (`AITools`), die KI-Apps über MCP aufrufen (Mac: `scriptx mcp` bzw. `ScriptX mcp` in der App,
eingetragen in der Claude-App, in Claude Code oder Codex). Der Host meldet sie dort an und reicht Aufrufe als Ereignis `tools.call` weiter.
Ressourcen (Inhalte zum Anhängen) und Prompts (fertige Anfragen) laufen über dieselben Aufrufe; `kind` im Ereignis sagt, was gemeint ist.

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `tools.open` | sync | `{id, name, tools: [{name, description, parameters (JSON-Schema), returns (JSON-Schema des Ergebnisses oder null), readOnly, destructive (je true, false oder null = keine Angabe)}], resources: [{name, title, description, mimeType}], prompts: [{name, title, description, arguments: [{name, description, required}]}]}` (`title`, `mimeType` Text oder null) | `null`; ab jetzt aufrufbar |
| `tools.update` | sync | `{id, tools, resources, prompts}` | `null`; ersetzt alle drei Listen |
| `tools.close` | sync | `{id}` | `null`; offene Aufrufe enden mit Fehler, `tools.wait` endet |
| `tools.result` | sync | `{call, content: [{type: "text", text} \| {type: "image", mimeType, data (base64)}], isError, structuredContent (Objekt oder null), contents, messages}` | `null`; Antwort auf `tools.call`; `structuredContent` bei Werkzeugen mit `returns`, `contents: [{mimeType, text} \| {mimeType, blob (base64)}]` bei Ressourcen, `messages: [{role, content}]` bei Prompts; Fehler immer als Text in `content` |
| `tools.progress` | sync | `{call, progress (0–1), message (Text oder null)}` | `null`; Fortschritt eines offenen Aufrufs, verlängert auch die Wartezeit |
| `tools.wait` | async | `{id}` | `null`, sobald die Werkzeuge geschlossen sind (hält den Lauf offen) |

Namen von Werkzeugen, Ressourcen und Prompts: Buchstaben, Ziffern, `_` und `-`, höchstens 64 Zeichen. Am Ende des Laufs schließt der Host alle Werkzeuge.
Aufrufe beendet der Host mit Fehler, wenn 5 Minuten lang weder Antwort noch Fortschritt kommt.

### mcp – fremde MCP-Server (Fähigkeit `mcp`, nur ScriptX)

Ein Script nutzt Werkzeuge, Ressourcen und Prompts von MCP-Servern (`MCPClient`), die der Nutzer im Host eingetragen hat (Mac: Einstellungen › KI). Ein Script kann
keine Server eintragen und keine Befehle angeben, nur einen Namen. Vor der ersten Nutzung fragt der Host je Script und Server nach.
Der Host startet den Server als Unterprozess (stdio), je Lauf und Server höchstens einmal, und beendet ihn am Ende des Laufs.

| Aufruf | Modus | Parameter | Ergebnis |
|---|---|---|---|
| `mcp.servers` | async | – | `{servers: [Name]}` |
| `mcp.listTools` | async | `{server}` | `{tools}` im MCP-Format (`name, description, inputSchema, outputSchema, annotations`) |
| `mcp.callTool` | async | `{server, tool, arguments, progress (Kennung oder null)}` | `{content, structuredContent, isError}` im MCP-Format; mit `progress` kommt Fortschritt als Ereignis `mcp.progress` |
| `mcp.listResources` | async | `{server}` | `{resources}` im MCP-Format (`uri, name, title, description, mimeType`); leer, wenn der Server keine anbietet |
| `mcp.listResourceTemplates` | async | `{server}` | `{templates}` im MCP-Format (`uriTemplate, name, title, description, mimeType`); sonst wie oben |
| `mcp.readResource` | async | `{server, uri}` | `{contents: [{uri, mimeType, text \| blob (base64)}]}`; unbekannte Adresse: `not_found` |
| `mcp.listPrompts` | async | `{server}` | `{prompts}` im MCP-Format (`name, title, description, arguments`); leer, wenn der Server keine anbietet |
| `mcp.getPrompt` | async | `{server, prompt, arguments (Werte als Text)}` | `{description, messages: [{role, content}]}` im MCP-Format |
| `mcp.close` | sync | `{server}` | `null`; beendet den Server, offene Aufrufe enden mit `cancelled` |

Fehler: `not_found` (Server nicht eingetragen), `cancelled` (nicht erlaubt oder Lauf beendet), sonst `host_error` (startet nicht, antwortet nicht,
meldet einen Protokollfehler). Ein Aufruf endet, wenn 5 Minuten lang weder Antwort noch Fortschritt kommt; der Start dauert höchstens 2 (manche Server lädt `npx` erst herunter).


### widget

| Aufruf | Modus | Fähigkeit | Parameter | Ergebnis |
|---|---|---|---|---|
| `widget.present` | async | `ui` | `{tree, family}` | `null`, sobald das Vorschaufenster geschlossen ist |

`tree` ist der JSON-Baum aus `ListWidget` – Format in [widget-tree.md](widget-tree.md); `family` ist
`small`, `medium`, `large`, `extraLarge`, `accessoryCircular`, `accessoryRectangular` oder `accessoryInline`.

Für den Schreibtisch gibt es keinen eigenen Aufruf: Der Host startet das Script mit `config.runsInWidget`
und `config.widgetFamily`; `Script.setWidget(w)` legt den Baum ins Lauf-Ergebnis (`boot().runFileJSON` → `{ok, widget}`).
Fähigkeit `widgets` heißt: Der Host kann solche Bäume als echte Widgets anzeigen (Mac: WidgetKit-Erweiterung).

### Menüleiste und Zeitpläne (nur ScriptX)

Auch hier kein eigener Aufruf, sondern Lauf-Optionen und Lauf-Ergebnis:

- **Menüleiste:** Der Host startet das Script mit `config.runsInMenuBar = true` (und `config.runsInApp = false`); hat der Nutzer
  einen Menüeintrag mit `action` gewählt, steht dessen Kennung in `args.menuBarAction`. Das Script ruft `ScriptX.setMenuBar(m)` auf.
  `m` ist ein Text oder `{title, symbol, items, refreshAfter}`; ein Eintrag in `items` ist ein Text, `"-"` (Trenner) oder
  `{title, symbol, action, url, checked, disabled, items}` (Untermenüs bis 4 Ebenen, höchstens 200 Einträge).
  Ohne `setMenuBar`, aber mit `Script.setWidget`, baut der Kern den Eintrag aus dem Widget (erster Text oben, weitere Texte und Daten im Menü;
  Daten als `{date (ms), style}`). Ergebnis: `{ok, menuBar: {title, symbol, items, refreshAfter (ms)|null}}`.
  Mac: ohne `refreshAfter` alle 5 Minuten, frühestens nach 30 Sekunden (`MenuBarContent`).
- **Start für ein Werkzeug** (KI-App ruft ein Werkzeug eines Scripts auf, das nicht läuft): `config.runsForTools = true`, `config.runsInApp = false`.
- **Zeitplan/Auslöser:** `config.runsOnSchedule = true`, `config.runsInApp = false`, `args.trigger` = `"interval"`, `"daily"`,
  `"launch"` (Start von ScriptX) oder `"wake"` (Mac aufgewacht).

## Ereignisse

| Ereignis | Daten |
|---|---|
| `web.request` | `{id, requestId, url, method, navigationType}` |
| `ui.tableSelect` | `{id, row, cell}` |
| `ai.delta` | `{id, text}` – nächstes Stück der Antwort |
| `ai.tool` | `{id, call, tool, arguments}` – die KI ruft ein Werkzeug des Scripts auf; Antwort mit `ai.toolResult` |
| `tools.call` | `{id, call, kind ("tool", "resource", "prompt"), tool (Name), arguments}` – eine KI-App ruft ein Werkzeug auf, liest eine Ressource oder holt einen Prompt; Antwort mit `tools.result` |
| `tools.cancel` | `{id, call}` – die KI-App hat den Aufruf abgebrochen; eine Antwort ist nicht mehr nötig |
| `mcp.progress` | `{id, progress, total (Zahl oder null), message (Text oder null)}` – Fortschritt eines `mcp.callTool`; `id` ist dessen `progress` |

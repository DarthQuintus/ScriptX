// Fehlermeldungen für Script-Autoren auf Deutsch oder Englisch (Abrundung 2b).
// Schlüssel ist der deutsche Text; {0}, {1} … sind Platzhalter. Die Sprache folgt der Oberfläche:
// die erste bevorzugte Sprache des Systems, die ScriptX kann (de/en), sonst Deutsch (Ausgangssprache der App).
// messages.test.js prüft, dass jeder msg('…') im Kern eine englische Fassung mit denselben Platzhaltern hat.

let messageLanguage = 'de';

/** Sprache aus host.info().languages wählen (z. B. ['fr-FR', 'en-US'] → 'en'). */
export function setMessageLanguage(languages) {
  const list = Array.isArray(languages) ? languages : [languages];
  const hit = list.map((l) => String(l || '').toLowerCase().split(/[-_]/)[0]).find((l) => l === 'de' || l === 'en');
  messageLanguage = hit || 'en'; // andere Sprachen: Englisch
}

export function getMessageLanguage() {
  return messageLanguage;
}

/** Meldung in der gewählten Sprache; Platzhalter {n} werden durch args[n] ersetzt. */
export function msg(german, ...args) {
  const template = (messageLanguage === 'en' && MESSAGES_EN[german]) || german;
  return template.replace(/\{(\d+)\}/g, (_, i) => String(args[Number(i)]));
}

export const MESSAGES_EN = {
  '{0}: refreshAfter muss ein Datum sein.': '{0}: refreshAfter must be a date.',
  'ScriptX.setMenuBar: höchstens {0} Einträge.': 'ScriptX.setMenuBar: at most {0} items.',
  'ScriptX.setMenuBar: Untermenüs höchstens {0} Ebenen tief.': 'ScriptX.setMenuBar: submenus at most {0} levels deep.',
  'ScriptX.setMenuBar: items muss ein Array sein.': 'ScriptX.setMenuBar: items must be an array.',
  'MCPClient: Name des Servers fehlt, z. B. new MCPClient("github").': 'MCPClient: The server name is missing, e.g. new MCPClient("github").',
  'MCPClient.callTool: Name des Werkzeugs fehlt.': 'MCPClient.callTool: The tool name is missing.',
  'MCPClient.callTool: Argumente müssen ein Objekt sein.': 'MCPClient.callTool: Arguments must be an object.',
  'MCPClient.callTool: onProgress muss eine Funktion sein.': 'MCPClient.callTool: onProgress must be a function.',
  '{0}: returns von „{1}“ muss ein JSON-Schema mit type "object" sein.': '{0}: returns of "{1}" must be a JSON schema with type "object".',
  '„{0}“ muss ein Objekt zurückgeben (siehe returns).': '"{0}" must return an object (see returns).',
  'Im Ergebnis von „{0}“ fehlt: {1}': 'The result of "{0}" is missing: {1}',
  'Das Werkzeug „{0}“ meldet einen Fehler.': 'The tool “{0}” reports an error.',
  'AI: Bilder müssen Image oder Data (PNG/JPEG) sein.': 'AI: Images must be Image or Data (PNG/JPEG).',
  'AI: Die Anfrage ist leer.': 'AI: The request is empty.',
  'AI: Es läuft schon eine Anfrage.': 'AI: A request is already running.',
  '{0}: Werkzeug muss ein Objekt sein.': '{0}: A tool must be an object.',
  '{0}: Ungültiger Name „{1}“ (nur Buchstaben, Ziffern, _ und -, höchstens 64 Zeichen).': '{0}: Invalid name "{1}" (letters, digits, _ and - only, at most 64 characters).',
  '{0}: „{1}“ braucht eine Funktion run.': '{0}: "{1}" needs a run function.',
  '{0}: parameters von „{1}“ muss ein JSON-Schema mit type "object" sein.': '{0}: parameters of "{1}" must be a JSON schema with type "object".',
  'AI.tools: Werkzeugname „{0}“ kommt doppelt vor.': 'AI.tools: Tool name "{0}" appears twice.',
  'AI.tools muss eine Liste von Werkzeugen sein.': 'AI.tools must be a list of tools.',
  'AI: Werkzeuge können der KI nur Text oder JSON zurückgeben.': 'AI: Tools can only return text or JSON to the AI.',
  '{0}: {1} muss true oder false sein.': '{0}: {1} must be true or false.',
  '„{0}“ muss Text oder eine Liste von { role: "user" | "assistant", content } liefern.': '"{0}" must return text or a list of { role: "user" | "assistant", content }.',
  '{0}: Angaben müssen ein Objekt sein.': '{0}: The definition must be an object.',
  '{0}: arguments von „{1}“ muss eine Liste von { name, description, required } sein.': '{0}: arguments of "{1}" must be a list of { name, description, required }.',
  '{0}: Argument „{1}“ kommt doppelt vor.': '{0}: Argument "{1}" appears twice.',
  '{0}: „{1}“ braucht eine Funktion {2}.': '{0}: "{1}" needs a function {2}.',
  '„{0}“ gibt es nicht (mehr).': '"{0}" does not exist (anymore).',
  'MCPClient.readResource: Adresse (uri) fehlt.': 'MCPClient.readResource: The address (uri) is missing.',
  'MCPClient.getPrompt: Name des Prompts fehlt.': 'MCPClient.getPrompt: The prompt name is missing.',
  'MCPClient.getPrompt: Argumente müssen ein Objekt sein.': 'MCPClient.getPrompt: Arguments must be an object.',
  'onCancel braucht eine Funktion.': 'onCancel needs a function.',
  'Die Werkzeuge sind nicht mehr bereit.': 'The tools are no longer available.',
  'Unbekanntes Werkzeug: {0}': 'Unknown tool: {0}',
  'Abbrechen': 'Cancel',
  'Antwort ist kein gültiges JSON: {0}': 'Response is not valid JSON: {0}',
  'Antwort ist kein lesbares Bild.': 'Response is not a readable image.',
  'CDATA außerhalb des Wurzelelements': 'CDATA outside the root element',
  'CDATA nicht beendet': 'Unterminated CDATA',
  'Calendar hat keinen Konstruktor – z. B. Calendar.forEvents() verwenden.': 'Calendar has no constructor – use e.g. Calendar.forEvents().',
  'CalendarEvent braucht startDate und endDate.': 'CalendarEvent needs startDate and endDate.',
  'ContactsContainer hat keinen Konstruktor – ContactsContainer.default() oder all() verwenden.': 'ContactsContainer has no constructor – use ContactsContainer.default() or all().',
  'DOCTYPE nicht beendet': 'Unterminated DOCTYPE',
  'Datei nicht gefunden: {0}': 'File not found: {0}',
  'Die Tabelle wird schon angezeigt.': 'The table is already being presented.',
  'Element <{0}> nicht geschlossen': 'Element <{0}> not closed',
  'End-Tag </{0}> passt nicht zu <{1}>': 'End tag </{0}> does not match <{1}>',
  'End-Tag nicht beendet': 'Unterminated end tag',
  'Erwartet ein Image.': 'Expected an Image.',
  'Fertig': 'Done',
  'Host spricht Schnittstelle v{0}, Kern erwartet v{1}.': 'Host speaks interface v{0}, core expects v{1}.',
  'Image hat keinen Konstruktor – Image.fromFile() oder Image.fromData() verwenden.': 'Image has no constructor – use Image.fromFile() or Image.fromData().',
  'Kalender auswählen': 'Choose Calendar',
  'Kein Bild in der Fotos-Mediathek.': 'No image in the Photos library.',
  'Kein Eintrag im Schlüsselbund für „{0}“.': 'No keychain entry for “{0}”.',
  'Kein Kalender „{0}“ gefunden.': 'No calendar named “{0}” found.',
  'Kein Standardkalender eingestellt.': 'No default calendar set.',
  'Kein Wurzelelement': 'No root element',
  'Kein lesbares Bild: {0}': 'Not a readable image: {0}',
  'Kommentar nicht beendet': 'Unterminated comment',
  'Lesezeichen nicht gefunden: {0}': 'Bookmark not found: {0}',
  'Mehr als ein Wurzelelement': 'More than one root element',
  'Modul nicht gefunden: {0}': 'Module not found: {0}',
  'Notification.setTriggerDate braucht ein gültiges Datum.': 'Notification.setTriggerDate needs a valid date.',
  'RecurrenceRule hat keinen Konstruktor – z. B. RecurrenceRule.daily(1) verwenden.': 'RecurrenceRule has no constructor – use e.g. RecurrenceRule.daily(1).',
  'RecurrenceRule.{0}EndDate braucht ein gültiges Enddatum.': 'RecurrenceRule.{0}EndDate needs a valid end date.',
  'RecurrenceRule: interval muss mindestens 1 sein.': 'RecurrenceRule: interval must be at least 1.',
  'SFSymbol hat keinen Konstruktor – SFSymbol.named() verwenden.': 'SFSymbol has no constructor – use SFSymbol.named().',
  'Script wurde abgebrochen.': 'Script was cancelled.',
  'Tag <{0}> nicht beendet': 'Unterminated tag <{0}>',
  'Text außerhalb des Wurzelelements': 'Text outside the root element',
  'Unbekannter Host-Aufruf: {0}': 'Unknown host call: {0}',
  'Unbekannter Host-Fehler': 'Unknown host error',
  'Ungültiges Attribut in <{0}>': 'Invalid attribute in <{0}>',
  'Ungültiges Base64': 'Invalid Base64',
  'atob: Ungültiges Base64': 'atob: Invalid Base64',
  'btoa: Der Text enthält Zeichen außerhalb von Latin-1. Für beliebigen Text Data.fromString(text).toBase64String() verwenden.': 'btoa: The string contains characters outside of Latin-1. For arbitrary text use Data.fromString(text).toBase64String().',
  'Ungültiges Tag': 'Invalid tag',
  'Verarbeitungsanweisung nicht beendet': 'Unterminated processing instruction',
  'Weiter': 'Continue',
  'addPath erwartet einen Path.': 'addPath expects a Path.',
  'addRecurrenceRule erwartet eine RecurrenceRule.': 'addRecurrenceRule expects a RecurrenceRule.',
  'dieser Plattform': 'this platform',
  '{0} (Zeichen {1})': '{0} (character {1})',
  '{0} (braucht Image)': '{0} (needs Image)',
  '{0} braucht options.id (nicht leerer Text).': '{0} needs options.id (non-empty text).',
  '{0} ist asynchron (call).': '{0} is asynchronous (call).',
  '{0} ist in ScriptX noch nicht umgesetzt (geplant: Phase {1}).': '{0} is not implemented in ScriptX yet (planned: phase {1}).',
  '{0} ist in ScriptX noch nicht umgesetzt (noch nicht eingeplant).': '{0} is not implemented in ScriptX yet (not planned yet).',
  '{0} ist synchron (callSync).': '{0} is synchronous (callSync).',
  '{0} wird auf {1} nicht unterstützt.': '{0} is not supported on {1}.',
  '{0}: abgebrochen.': '{0}: cancelled.',
};

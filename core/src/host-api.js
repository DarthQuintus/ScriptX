// Host-Schnittstelle v1 – maschinenlesbare Fassung von docs/host-api.md.
// Ein Test (core/tests/spec.test.js) prüft, dass Dokument, Spezifikation und Mock-Host übereinstimmen.
//
// mode: 'sync'  → host.callSync(), Ergebnis sofort (die Scriptable-API ist an diesen Stellen synchron)
//       'async' → host.call(), liefert ein Promise
// cap:  Fähigkeit, die der Host in host.info.capabilities melden muss; null = immer vorhanden

export const HOST_API_VERSION = 1;

export const CAPABILITIES = ['fs', 'net', 'ui', 'web', 'secret', 'clipboard', 'images', 'notify', 'callback', 'photos', 'photosRead', 'widgets', 'ai', 'tools', 'mcp', 'calendar', 'contacts', 'location', 'speech'];

export const HOST_CALLS = {
  // meta
  'host.info':         { mode: 'sync',  cap: null },
  'log.write':         { mode: 'sync',  cap: null },
  // Dateien
  'fs.roots':          { mode: 'sync',  cap: 'fs' },
  'fs.read':           { mode: 'sync',  cap: 'fs' },
  'fs.write':          { mode: 'sync',  cap: 'fs' },
  'fs.list':           { mode: 'sync',  cap: 'fs' },
  'fs.stat':           { mode: 'sync',  cap: 'fs' },
  'fs.mkdir':          { mode: 'sync',  cap: 'fs' },
  'fs.remove':         { mode: 'sync',  cap: 'fs' },
  'fs.move':           { mode: 'sync',  cap: 'fs' },
  'fs.copy':           { mode: 'sync',  cap: 'fs' },
  'fs.bookmarks':     { mode: 'sync',  cap: 'fs' },
  'fs.tags':          { mode: 'sync',  cap: 'fs' },
  'fs.xattr':         { mode: 'sync',  cap: 'fs' },
  'fs.download':       { mode: 'async', cap: 'fs' },
  // Netz
  'net.request':       { mode: 'async', cap: 'net' },
  // Oberfläche
  'ui.alert':          { mode: 'async', cap: 'ui' },
  'ui.table':          { mode: 'async', cap: 'ui' },
  'ui.tableUpdate':    { mode: 'sync',  cap: 'ui' },
  'ui.quicklook':      { mode: 'async', cap: 'ui' },
  'ui.pickFile':       { mode: 'async', cap: 'ui' },
  'ui.exportFile':     { mode: 'async', cap: 'ui' },
  'ui.share':          { mode: 'async', cap: 'ui' },
  'ui.datePicker':     { mode: 'async', cap: 'ui' },
  'ui.compose':        { mode: 'async', cap: 'ui' },
  // WebView
  'web.load':          { mode: 'async', cap: 'web' },
  'web.evaluate':      { mode: 'async', cap: 'web' },
  'web.present':       { mode: 'async', cap: 'web' },
  'web.allowRequest':  { mode: 'sync',  cap: 'web' },
  // Bilder
  'img.info':          { mode: 'sync',  cap: 'images' },
  'img.encode':        { mode: 'sync',  cap: 'images' },
  'img.draw':          { mode: 'sync',  cap: 'images' },
  'img.symbol':        { mode: 'sync',  cap: 'images' },
  // Schlüsselbund
  'secret.get':        { mode: 'sync',  cap: 'secret' },
  'secret.set':        { mode: 'sync',  cap: 'secret' },
  'secret.remove':     { mode: 'sync',  cap: 'secret' },
  'secret.contains':   { mode: 'sync',  cap: 'secret' },
  // System
  'sys.clipboardRead': { mode: 'sync',  cap: 'clipboard' },
  'sys.clipboardWrite':{ mode: 'sync',  cap: 'clipboard' },
  'sys.openURL':       { mode: 'async', cap: null },
  'sys.sleep':         { mode: 'async', cap: null },
  'sys.callbackURL':   { mode: 'async', cap: 'callback' },
  'sys.notify':        { mode: 'async', cap: 'notify' },
  'sys.notifications': { mode: 'async', cap: 'notify' },
  'sys.notifyRemove':  { mode: 'async', cap: 'notify' },
  'sys.photoSave':     { mode: 'async', cap: 'photos' },
  'sys.photosLatest': { mode: 'async', cap: 'photosRead' },
  'sys.photosRemove': { mode: 'async', cap: 'photosRead' },
  'sys.location':     { mode: 'async', cap: 'location' },
  'sys.geocode':      { mode: 'async', cap: 'location' },
  'sys.speak':        { mode: 'async', cap: 'speech' },
  'sys.dictate':      { mode: 'async', cap: 'speech' },
  // Kalender und Erinnerungen
  'cal.calendars':      { mode: 'async', cap: 'calendar' },
  'cal.saveCalendar':   { mode: 'sync',  cap: 'calendar' },
  'cal.removeCalendar': { mode: 'sync',  cap: 'calendar' },
  'cal.events':         { mode: 'async', cap: 'calendar' },
  'cal.saveEvent':      { mode: 'sync',  cap: 'calendar' },
  'cal.removeEvent':    { mode: 'sync',  cap: 'calendar' },
  'cal.reminders':      { mode: 'async', cap: 'calendar' },
  'cal.saveReminder':   { mode: 'sync',  cap: 'calendar' },
  'cal.removeReminder': { mode: 'sync',  cap: 'calendar' },
  // Kontakte
  'contacts.containers': { mode: 'async', cap: 'contacts' },
  'contacts.groups':     { mode: 'async', cap: 'contacts' },
  'contacts.list':       { mode: 'async', cap: 'contacts' },
  'contacts.persist':    { mode: 'async', cap: 'contacts' },
  // KI über das Abo des Nutzers
  'ai.providers':      { mode: 'async', cap: 'ai' },
  'ai.ask':            { mode: 'async', cap: 'ai' },
  'ai.cancel':         { mode: 'sync',  cap: 'ai' },
  'ai.toolResult':     { mode: 'sync',  cap: 'ai' },
  // Werkzeuge für KI-Apps (MCP)
  'tools.open':        { mode: 'sync',  cap: 'tools' },
  'tools.update':      { mode: 'sync',  cap: 'tools' },
  'tools.close':       { mode: 'sync',  cap: 'tools' },
  'tools.result':      { mode: 'sync',  cap: 'tools' },
  'tools.progress':    { mode: 'sync',  cap: 'tools' },
  'tools.wait':        { mode: 'async', cap: 'tools' },
  // Fremde MCP-Server, die der Nutzer eingetragen hat
  'mcp.servers':       { mode: 'async', cap: 'mcp' },
  'mcp.listTools':     { mode: 'async', cap: 'mcp' },
  'mcp.callTool':      { mode: 'async', cap: 'mcp' },
  'mcp.listResources': { mode: 'async', cap: 'mcp' },
  'mcp.listResourceTemplates': { mode: 'async', cap: 'mcp' },
  'mcp.readResource':  { mode: 'async', cap: 'mcp' },
  'mcp.listPrompts':   { mode: 'async', cap: 'mcp' },
  'mcp.getPrompt':     { mode: 'async', cap: 'mcp' },
  'mcp.close':         { mode: 'sync',  cap: 'mcp' },
  // Widgets (Vorschau im Fenster; den Baum für den Schreibtisch liefert das Lauf-Ergebnis)
  'widget.present':    { mode: 'async', cap: 'ui' },
};

export const HOST_EVENTS = ['web.request', 'ui.tableSelect', 'ai.delta', 'ai.tool', 'tools.call', 'tools.cancel', 'mcp.progress'];

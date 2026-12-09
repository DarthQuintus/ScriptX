// Host-Schnittstelle v1 – maschinenlesbare Fassung von docs/host-api.md.
// Ein Test (core/tests/spec.test.js) prüft, dass Dokument, Spezifikation und Mock-Host übereinstimmen.
//
// mode: 'sync'  → host.callSync(), Ergebnis sofort (die Scriptable-API ist an diesen Stellen synchron)
//       'async' → host.call(), liefert ein Promise
// cap:  Fähigkeit, die der Host in host.info.capabilities melden muss; null = immer vorhanden

export const HOST_API_VERSION = 1;

export const CAPABILITIES = ['fs', 'net', 'ui', 'web', 'secret', 'clipboard', 'notify', 'photos', 'widgets'];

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
  'fs.download':       { mode: 'async', cap: 'fs' },
  // Netz
  'net.request':       { mode: 'async', cap: 'net' },
  // Oberfläche
  'ui.alert':          { mode: 'async', cap: 'ui' },
  'ui.table':          { mode: 'async', cap: 'ui' },
  'ui.quicklook':      { mode: 'async', cap: 'ui' },
  'ui.pickFile':       { mode: 'async', cap: 'ui' },
  'ui.exportFile':     { mode: 'async', cap: 'ui' },
  'ui.share':          { mode: 'async', cap: 'ui' },
  // WebView
  'web.open':          { mode: 'async', cap: 'web' },
  'web.evaluate':      { mode: 'async', cap: 'web' },
  'web.close':         { mode: 'async', cap: 'web' },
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
  'sys.notify':        { mode: 'async', cap: 'notify' },
  'sys.photoSave':     { mode: 'async', cap: 'photos' },
  // Widgets
  'widget.publish':    { mode: 'sync',  cap: 'widgets' },
};

export const HOST_EVENTS = ['web.message', 'web.closed', 'ui.tableSelect'];

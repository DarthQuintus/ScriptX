import { test, ok, eq, readText } from './harness.js';
import { msg, setMessageLanguage, getMessageLanguage, MESSAGES_EN } from '../src/messages.js';
import { createMockHost } from '../../hosts/test/mock-host.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';

// Alle Kern-Dateien, die msg('…') verwenden (messages.js selbst nicht).
const FILES = ['ai', 'aitools', 'bridge', 'calendar', 'contacts', 'data', 'dialogs', 'drawing', 'encoding', 'errors', 'filemanager', 'image',
  'keychain', 'mcpclient', 'menubar', 'modules', 'notification', 'request', 'run', 'runtime', 'speech', 'stubs', 'uitable', 'widget', 'xmlparser'];
const placeholders = (s) => (s.match(/\{\d+\}/g) || []).sort().join();

test('Meldungen: jeder msg()-Text hat eine englische Fassung mit denselben Platzhaltern', async () => {
  const used = new Set();
  for (const f of FILES) {
    const src = await readText(`core/src/${f}.js`);
    for (const m of src.matchAll(/msg\('((?:[^'\\]|\\.)*)'/g)) used.add(m[1].replace(/\\'/g, "'"));
  }
  ok(used.size > 50, `nur ${used.size} Meldungen gefunden`);
  for (const de of used) {
    ok(Object.prototype.hasOwnProperty.call(MESSAGES_EN, de), `keine englische Fassung: ${de}`);
    eq(placeholders(MESSAGES_EN[de]), placeholders(de), de);
  }
  for (const de of Object.keys(MESSAGES_EN)) ok(used.has(de), `englische Fassung wird nicht mehr gebraucht: ${de}`);
});

test('Meldungen: Sprache aus den bevorzugten Sprachen', () => {
  setMessageLanguage(['fr-FR', 'en-US', 'de-DE']); eq(getMessageLanguage(), 'en');
  setMessageLanguage(['de-CH']); eq(getMessageLanguage(), 'de');
  setMessageLanguage(['ja-JP']); eq(getMessageLanguage(), 'en');
  setMessageLanguage(['en']);
  eq(msg('Datei nicht gefunden: {0}', '/a.txt'), 'File not found: /a.txt');
  eq(msg('Text ohne Übersetzung'), 'Text ohne Übersetzung');
  setMessageLanguage(['de-DE']);
  eq(msg('Datei nicht gefunden: {0}', '/a.txt'), 'Datei nicht gefunden: /a.txt');
});

test('Meldungen: Script-Lauf auf Englisch, wenn das System Englisch spricht', async () => {
  const host = createMockHost({ languages: ['en-GB', 'de-DE'] });
  const bridge = createBridge(host.transport);
  const r = await runScript('importModule("gibt-es-nicht")', { bridge });
  ok(!r.ok);
  ok(/Module not found: gibt-es-nicht/.test(r.error.message), r.error.message);
  setMessageLanguage(['de-DE']);
});

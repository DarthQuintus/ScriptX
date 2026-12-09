import { test, eq, ok, throws } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { listScripts, parseHeader, ICON_COLORS } from '../src/scripts.js';
import { runScript } from '../src/runtime.js';
import { createStubs, NotImplementedError } from '../src/stubs.js';
import { boot } from '../src/index.js';
import { createMockHost } from '../../hosts/test/mock-host.js';

const HEAD = (color, glyph) =>
  `// Variables used by Scriptable.\n// These must be at the very top of the file. Do not edit.\n// icon-color: ${color}; icon-glyph: ${glyph};\n`;

test('parseHeader: Farbe und Glyph aus dem Scriptable-Kopf', () => {
  eq(parseHeader(HEAD('deep-purple', 'magic') + 'code'), { iconColor: 'deep-purple', iconGlyph: 'magic', colorHex: ICON_COLORS['deep-purple'] });
  eq(parseHeader('console.log(1)'), { iconColor: 'gray', iconGlyph: null, colorHex: ICON_COLORS.gray });
  eq(parseHeader(HEAD('neonfarbe', 'x')).colorHex, ICON_COLORS.gray);
});

test('listScripts: nur .js direkt im Ordner, alphabetisch, mit Kopfdaten', () => {
  const host = createMockHost({
    files: {
      '/icloud/Zeta.js': HEAD('teal', 'search-dollar'),
      '/icloud/Äpfel.js': 'console.log(1)',
      '/icloud/alpha.js': HEAD('red', 'cube'),
      '/icloud/daten.json': '{}',
      '/icloud/Ordner/Innen.js': '',
    },
  });
  const list = listScripts(createBridge(host.transport));
  eq(list.map((s) => s.name), ['alpha', 'Äpfel', 'Zeta']);
  eq(list[2].iconGlyph, 'search-dollar');
  eq(list[2].path, '/icloud/Zeta.js');
});

test('Platzhalter: fehlende Scriptable-Klasse meldet die geplante Phase', async () => {
  const host = createMockHost();
  const bridge = createBridge(host.transport);
  const r = await runScript(`const n = new Notification()`, { bridge, name: 'Mitteilung' });
  ok(r.error instanceof NotImplementedError);
  eq(host.state.logs[0].text, 'Mitteilung: NotImplementedError: Notification ist in ScriptX noch nicht umgesetzt (geplant: Phase 5).');
  await runScript(`Notification.removeAllPending()`, { bridge });
  ok(host.state.logs[1].text.includes('Notification ist in ScriptX'));
  await runScript(`console.log(typeof CallbackURL, typeof Speech)`, { bridge });
  eq(host.state.logs[2].text, 'function function');
  await runScript(`Speech.speak("x")`, { bridge });
  ok(host.state.logs[3].text.includes('noch nicht eingeplant'));
});

test('Platzhalter: echte Umsetzungen ersetzen den Platzhalter', () => {
  const stubs = createStubs({ Color: class {} });
  ok(!('Color' in stubs));
  throws(() => new stubs.Font(), (e) => eq(e.api, 'Font'));
});

test('boot: JSON-Schnittstelle für native Hosts', async () => {
  const host = createMockHost({ files: { '/icloud/A.js': HEAD('blue', 'cube') + 'console.log(args.queryParameters.q)', '/icloud/F.js': 'nope()' } });
  const sx = boot(host.transport);
  eq(JSON.parse(sx.infoJSON()).platform, 'test');
  eq(JSON.parse(sx.listScriptsJSON()).map((s) => s.name), ['A', 'F']);
  eq(JSON.parse(await sx.runFileJSON('/icloud/A.js', JSON.stringify({ args: { queryParameters: { q: 'hi' } } }))), { ok: true, shortcutOutput: null, widget: null });
  eq(host.state.logs[0].text, 'hi');
  const f = JSON.parse(await sx.runFileJSON('/icloud/F.js'));
  eq(f.ok, false);
  eq(f.error.name, 'ReferenceError');
  eq(f.error.line, 1);
});

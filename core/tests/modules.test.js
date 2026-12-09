import { test, eq, ok } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runFile } from '../src/runtime.js';
import { createMockHost } from '../../hosts/test/mock-host.js';

function setup(files) {
  const host = createMockHost({ files });
  return { host, bridge: createBridge(host.transport) };
}

test('importModule: relativ, mit/ohne .js, Ordner mit index.js', async () => {
  const { host, bridge } = setup({
    '/icloud/Main.js': `
      const a = importModule('lib/a')
      const b = importModule('lib/b.js')
      const c = importModule('pack')
      console.log(a.name, b(), c.name)`,
    '/icloud/lib/a.js': `module.exports = { name: 'a' }`,
    '/icloud/lib/b.js': `module.exports = () => 'b'`,
    '/icloud/pack/index.js': `exports.name = 'pack'`,
  });
  const r = await runFile('/icloud/Main.js', { bridge });
  ok(r.ok, r.error && r.error.message);
  eq(host.state.logs[0].text, 'a b pack');
});

test('importModule: verschachtelt relativ zum Modul, Rückfall auf Scripts-Ordner', async () => {
  const { host, bridge } = setup({
    '/icloud/App/Main.js': `console.log(importModule('teil').wert)`,
    '/icloud/App/teil.js': `module.exports = { wert: importModule('./unter/x').v + importModule('gemeinsam').v }`,
    '/icloud/App/unter/x.js': `module.exports = { v: 1 }`,
    '/icloud/gemeinsam.js': `module.exports = { v: 41 }`,
  });
  await runFile('/icloud/App/Main.js', { bridge });
  eq(host.state.logs[0].text, '42');
});

test('importModule: Cache – ein Modul läuft pro Lauf nur einmal, Kreis-Importe brechen nicht', async () => {
  const { host, bridge } = setup({
    '/icloud/Main.js': `importModule('z'); importModule('z'); console.log(importModule('k1').name)`,
    '/icloud/z.js': `console.log('z geladen')`,
    '/icloud/k1.js': `exports.name = 'k1'; importModule('k2')`,
    '/icloud/k2.js': `exports.other = importModule('k1').name`,
  });
  await runFile('/icloud/Main.js', { bridge });
  eq(host.state.logs.map((l) => l.text), ['z geladen', 'k1']);
});

test('importModule: fehlendes Modul und Fehler im Modul werden klar gemeldet', async () => {
  const { host, bridge } = setup({
    '/icloud/A.js': `importModule('gibtsnicht')`,
    '/icloud/B.js': `importModule('kaputt')`,
    '/icloud/kaputt.js': `const x = 1\nnull.y`,
  });
  const a = await runFile('/icloud/A.js', { bridge });
  eq(a.ok, false);
  eq(host.state.logs[0].text, 'A: HostError: Modul nicht gefunden: gibtsnicht');
  const b = await runFile('/icloud/B.js', { bridge });
  eq(b.ok, false);
  ok(host.state.logs[1].text.startsWith('kaputt.js:2: TypeError'), host.state.logs[1].text);
});

test('runFile: fehlende Datei → ok:false mit Meldung', async () => {
  const { host, bridge } = setup({});
  const r = await runFile('/icloud/Weg.js', { bridge });
  eq(r.ok, false);
  ok(host.state.logs[0].text.includes('Nicht gefunden'), host.state.logs[0].text);
});

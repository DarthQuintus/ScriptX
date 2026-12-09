import { test, ok, eq, readText } from './harness.js';
import { HOST_CALLS, CAPABILITIES } from '../src/host-api.js';
import { createMockHost } from '../../hosts/test/mock-host.js';

test('Spezifikation: jeder Aufruf hat Modus sync/async und bekannte Fähigkeit', () => {
  for (const [name, s] of Object.entries(HOST_CALLS)) {
    ok(s.mode === 'sync' || s.mode === 'async', `${name}: Modus ${s.mode}`);
    ok(s.cap === null || CAPABILITIES.includes(s.cap), `${name}: Fähigkeit ${s.cap}`);
  }
});

test('Spezifikation: Mock-Host setzt jeden Aufruf um (und keinen zusätzlichen)', () => {
  const { handlers } = createMockHost();
  eq(Object.keys(handlers).sort(), Object.keys(HOST_CALLS).sort());
});

test('Spezifikation: Mock-Host-Handler passen zum Modus', () => {
  const { handlers } = createMockHost();
  for (const [name, s] of Object.entries(HOST_CALLS)) {
    const isAsync = handlers[name].constructor.name === 'AsyncFunction';
    ok(isAsync === (s.mode === 'async'), `${name} ist ${isAsync ? 'async' : 'sync'}, Spezifikation sagt ${s.mode}`);
  }
});

test('Spezifikation: docs/host-api.md dokumentiert jeden Aufruf mit richtigem Modus', async () => {
  const doc = await readText('docs/host-api.md');
  for (const [name, s] of Object.entries(HOST_CALLS)) {
    const row = doc.split('\n').find((l) => l.startsWith(`| \`${name}\` |`));
    ok(row, `${name} fehlt in docs/host-api.md`);
    ok(row.includes(`| ${s.mode} |`), `${name}: Modus in docs/host-api.md stimmt nicht (${s.mode})`);
  }
});

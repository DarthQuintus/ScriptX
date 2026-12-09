import { test, eq, ok, throws, rejects } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { HostError, UnsupportedError } from '../src/errors.js';
import { HOST_API_VERSION } from '../src/host-api.js';
import { createMockHost } from '../../hosts/test/mock-host.js';

function setup(opts) {
  const host = createMockHost(opts);
  return { host, bridge: createBridge(host.transport) };
}

test('Bridge: host.info wird einmal geholt und zwischengespeichert', () => {
  const { host, bridge } = setup({ platform: 'mac' });
  eq(bridge.info().platform, 'mac');
  eq(bridge.info().apiVersion, HOST_API_VERSION);
  bridge.callSync('fs.roots');
  bridge.callSync('fs.roots');
  eq(host.state.calls.filter((c) => c.name === 'host.info').length, 1);
});

test('Bridge: synchron schreiben und lesen (utf8 und base64)', () => {
  const { bridge } = setup();
  const { icloud } = bridge.callSync('fs.roots');
  bridge.callSync('fs.write', { path: `${icloud}/a.txt`, data: 'Grüße' });
  eq(bridge.callSync('fs.read', { path: `${icloud}/a.txt` }).data, 'Grüße');
  eq(bridge.callSync('fs.read', { path: `${icloud}/a.txt`, encoding: 'base64' }).data, 'R3LDvMOfZQ==');
  eq(bridge.callSync('fs.stat', { path: `${icloud}/a.txt` }).size, 7);
});

test('Bridge: Dateibaum – mkdir, list, copy, move, remove', () => {
  const { bridge } = setup({ files: { '/icloud/Mod/x.js': 'x' } });
  bridge.callSync('fs.mkdir', { path: '/icloud/A/B', recursive: true });
  eq(bridge.callSync('fs.list', { path: '/icloud' }).names, ['A', 'Mod']);
  bridge.callSync('fs.copy', { from: '/icloud/Mod', to: '/icloud/A/Mod2' });
  eq(bridge.callSync('fs.read', { path: '/icloud/A/Mod2/x.js' }).data, 'x');
  bridge.callSync('fs.move', { from: '/icloud/Mod', to: '/local/Mod' });
  eq(bridge.callSync('fs.stat', { path: '/icloud/Mod' }).exists, false);
  eq(bridge.callSync('fs.list', { path: '/local/Mod' }).names, ['x.js']);
  bridge.callSync('fs.remove', { path: '/icloud/A' });
  eq(bridge.callSync('fs.list', { path: '/icloud' }).names, []);
});

test('Bridge: Host-Fehler werden zu HostError mit Code', () => {
  const { bridge } = setup();
  throws(() => bridge.callSync('fs.read', { path: '/icloud/fehlt.txt' }), (e) => {
    ok(e instanceof HostError, 'HostError erwartet');
    eq(e.code, 'not_found');
    eq(e.call, 'fs.read');
  });
  throws(() => bridge.callSync('fs.write', { path: '/icloud/kein/ordner.txt', data: '' }), (e) => eq(e.code, 'not_found'));
  throws(() => bridge.callSync('secret.get', { key: 'x' }), (e) => eq(e.code, 'not_found'));
});

test('Bridge: asynchroner Aufruf (net.request)', async () => {
  const { bridge } = setup({ responses: { 'https://example.org/a': { status: 201, body: 'hallo' } } });
  const r = await bridge.call('net.request', { url: 'https://example.org/a' });
  eq(r.status, 201);
  eq(r.body, 'aGFsbG8=');
  await rejects(bridge.call('net.request', { url: 'https://example.org/b' }), (e) => eq(e.code, 'network'));
});

test('Bridge: mehrere asynchrone Aufrufe gleichzeitig behalten ihre Antworten', async () => {
  const { bridge } = setup({ alertAnswers: [{ index: 1 }, { index: 0, texts: ['x'] }] });
  const [a, b, c] = await Promise.all([
    bridge.call('ui.alert', { title: 'A' }),
    bridge.call('ui.alert', { title: 'B' }),
    bridge.call('sys.openURL', { url: 'https://example.org' }),
  ]);
  eq(a, { index: 1, texts: [] });
  eq(b, { index: 0, texts: ['x'] });
  eq(c, { opened: true });
});

test('Bridge: fehlende Fähigkeit → UnsupportedError, Host wird nicht gefragt', async () => {
  const { host, bridge } = setup({ platform: 'linux', capabilities: ['fs'] });
  throws(() => bridge.callSync('widget.publish', { tree: {} }), (e) => {
    ok(e instanceof UnsupportedError, 'UnsupportedError erwartet');
    eq(e.platform, 'linux');
    eq(e.feature, 'widget.publish');
  });
  await rejects(bridge.call('sys.notify', { title: 'x' }), (e) => ok(e instanceof UnsupportedError));
  eq(host.state.calls.map((c) => c.name), ['host.info']);
  ok(!bridge.supports('widgets'));
  ok(bridge.supports('fs'));
});

test('Bridge: unbekannter Aufruf und falscher Modus', async () => {
  const { bridge } = setup();
  throws(() => bridge.callSync('fs.zaubern'), (e) => eq(e.code, 'unknown_call'));
  throws(() => bridge.callSync('net.request', {}), (e) => eq(e.code, 'wrong_mode'));
  await rejects(bridge.call('fs.read', {}), (e) => eq(e.code, 'wrong_mode'));
});

test('Bridge: falsche Schnittstellen-Version wird erkannt', () => {
  const { bridge } = setup({ apiVersion: 99 });
  throws(() => bridge.callSync('fs.roots'), (e) => eq(e.code, 'version_mismatch'));
});

test('Bridge: Ereignisse vom Host, Abmelden', () => {
  const { host, bridge } = setup();
  const got = [];
  const off = bridge.on('web.message', (d) => got.push(d.message));
  host.emit('web.message', { id: 'w1', message: 'eins' });
  off();
  host.emit('web.message', { id: 'w1', message: 'zwei' });
  eq(got, ['eins']);
});

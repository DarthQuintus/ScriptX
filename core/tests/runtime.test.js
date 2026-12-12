import { test, eq, ok } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript, formatValue } from '../src/runtime.js';
import { createMockHost } from '../../hosts/test/mock-host.js';

function setup(opts) {
  const host = createMockHost(opts);
  return { host, bridge: createBridge(host.transport) };
}

test('Runtime: console.log/warn/error landen im Host-Log', async () => {
  const { host, bridge } = setup();
  const r = await runScript(`console.log("Hallo", 42, {a: 1}); console.warn("w"); console.error(new Error("kaputt"))`, { bridge });
  ok(r.ok);
  eq(host.state.logs, [
    { level: 'log', text: 'Hallo 42 {\n  "a": 1\n}' },
    { level: 'warn', text: 'w' },
    { level: 'error', text: 'Error: kaputt' },
  ]);
});

test('Runtime: await auf oberster Ebene', async () => {
  const { host, bridge } = setup();
  const r = await runScript(`const x = await Promise.resolve(41); console.log(x + 1)`, { bridge });
  ok(r.ok);
  eq(host.state.logs[0].text, '42');
});

test('Runtime: Fehler im Script → ok:false und Fehler im Log', async () => {
  const { host, bridge } = setup();
  const r = await runScript(`await null; throw new TypeError("nope")`, { bridge });
  eq(r.ok, false);
  eq(r.error.name, 'TypeError');
  eq(host.state.logs, [{ level: 'error', text: 'Script:1: TypeError: nope', line: 1 }]);
});

test('Runtime: Syntaxfehler → ok:false', async () => {
  const { host, bridge } = setup();
  const r = await runScript(`let = = 1`, { bridge, name: 'Kaputt.js' });
  eq(r.ok, false);
  eq(r.error.name, 'SyntaxError');
  eq(host.state.logs[0].level, 'error');
});

test('Runtime: args und config mit Scriptable-Standardwerten', async () => {
  const { host, bridge } = setup();
  await runScript(`console.log(config.runsInApp, config.runsInWidget, config.widgetFamily, args.shortcutParameter, args.queryParameters.x)`, {
    bridge,
    args: { queryParameters: { x: 'y' } },
  });
  eq(host.state.logs[0].text, 'true false null null y');
  await runScript(`console.log(config.runsInWidget, config.widgetFamily, args.widgetParameter)`, {
    bridge,
    config: { runsInApp: false, runsInWidget: true, widgetFamily: 'small' },
    args: { widgetParameter: 'p' },
  });
  eq(host.state.logs[1].text, 'true small p');
});

test('Runtime: module.exports wird zurückgegeben', async () => {
  const { bridge } = setup();
  const r = await runScript(`module.exports = { add: (a, b) => a + b }`, { bridge });
  eq(r.exports.add(2, 3), 5);
});

test('Runtime: zusätzliche Globals (für spätere API-Objekte)', async () => {
  const { host, bridge } = setup();
  await runScript(`console.log(Device.name())`, { bridge, globals: { Device: { name: () => 'Mac' } } });
  eq(host.state.logs[0].text, 'Mac');
});

test('formatValue: Sonderfälle', () => {
  eq(formatValue(undefined), 'undefined');
  eq(formatValue(null), 'null');
  eq(formatValue([1, 'a']), '[\n  1,\n  "a"\n]');
  const zyklisch = {};
  zyklisch.self = zyklisch;
  eq(formatValue(zyklisch), '[object Object]');
});

test('Runtime: Fehlerzeile zeigt auf die Script-Zeile', async () => {
  const { host, bridge } = setup();
  const r = await runScript(`let a = 1\nlet b = 2\nnull.x`, { bridge, name: 'Zeilen' });
  eq(r.error.scriptLine, 3);
  ok(host.state.logs[0].text.startsWith('Zeilen:3: TypeError'), host.state.logs[0].text);
  eq(host.state.logs[0].line, 3);
  const s = await runScript(`\n\nlet = = 1`, { bridge, name: 'Syntax' });
  eq(s.error.scriptLine, 3);
});

test('Runtime: Zeilen bei Fehlern in Funktionen und nativem Code, keine bei Kern-Fehlern', async () => {
  const { host, bridge } = setup();
  const a = await runScript(`let a = 1\nfunction f() { null.x }\nf()`, { bridge });
  eq(a.error.scriptLine, 2);
  const b = await runScript(`\nJSON.parse('x')`, { bridge });
  eq(b.error.scriptLine, 2);
  const c = await runScript(`\n\nthrow "nur Text"`, { bridge, name: 'T' });
  eq(c.ok, false);
  eq(host.state.logs[2].text, 'nur Text');
  eq(host.state.logs[2].line, undefined);
});

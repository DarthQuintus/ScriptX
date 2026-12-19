// AITools: Werkzeuge eines laufenden Scripts für KI-Apps (MCP).
import { test, eq, ok } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';
import { base64Encode } from '../src/encoding.js';
import { createMockHost, fakePNG } from '../../hosts/test/mock-host.js';

const flush = async (n = 60) => { for (let i = 0; i < n; i++) await Promise.resolve(); };

function start(source, hostOpts = {}) {
  const host = createMockHost(hostOpts);
  const done = runScript(source, { bridge: createBridge(host.transport), name: 'Kcal' });
  const logs = () => host.state.logs.map((l) => l.text);
  const server = () => [...host.state.toolServers.entries()].find(([, s]) => !s.closed);
  return { host, done, logs, server };
}

test('AITools: bereitstellen, aufrufen, Ergebnisarten, Fehler', async () => {
  const png = base64Encode(fakePNG(2, 2));
  const { host, done, logs, server } = start(`
    const tools = new AITools()
    tools.add({ name: "heute", description: "Kalorien heute", run: async () => ({ kcal: 1200 }) })
    tools.add({ name: "echo", parameters: { type: "object", properties: { text: { type: "string" } } }, run: (a) => a.text })
    tools.add({ name: "bild", run: () => Data.fromBase64String("${png}") })
    tools.add({ name: "kaputt", run: () => { throw new Error("geht nicht") } })
    tools.open()
    console.log(tools.isOpen, tools.name, tools.tools.join(","))
  `);
  await flush();
  const [id, s] = server();
  eq(s.name, 'Kcal');
  eq(s.tools.map((t) => [t.name, t.description]), [['heute', 'Kalorien heute'], ['echo', ''], ['bild', ''], ['kaputt', '']]);
  eq(s.tools[0].parameters, { type: 'object', properties: {} });
  eq(await host.callTool(id, 'heute'), { content: [{ type: 'text', text: '{\n  "kcal": 1200\n}' }], isError: false });
  eq(await host.callTool(id, 'echo', { text: 'hallo' }), { content: [{ type: 'text', text: 'hallo' }], isError: false });
  eq(await host.callTool(id, 'bild'), { content: [{ type: 'image', mimeType: 'image/png', data: png }], isError: false });
  eq(await host.callTool(id, 'kaputt'), { content: [{ type: 'text', text: 'geht nicht' }], isError: true });
  eq((await host.callTool(id, 'fehlt')).isError, true);
  // Lauf bleibt offen, bis die Werkzeuge geschlossen werden
  let finished = false;
  done.then(() => { finished = true; });
  await flush();
  ok(!finished, 'Lauf darf nicht enden, solange Werkzeuge bereitstehen');
  host.handlers['tools.close']({ id });
  const r = await done;
  ok(r.ok);
  eq(logs(), ['true Kcal heute,echo,bild,kaputt', 'AITools kaputt: Error: geht nicht']);
});

test('AITools: ändern, schließen, Lauf endet', async () => {
  const { host, done } = start(`
    const tools = new AITools("Meine Werkzeuge")
    tools.add({ name: "a", run: () => "A" })
    tools.open(); tools.open()
    tools.add({ name: "b", run: () => "B" })
    tools.remove("a")
    const t = new Timer(); t.timeInterval = 10
    t.schedule(() => { tools.close(); console.log(tools.isOpen) })
  `, { });
  await flush();
  const [, s] = [...host.state.toolServers.entries()][0];
  eq([s.name, s.tools.map((t) => t.name)], ['Meine Werkzeuge', ['b']]);
  eq(host.state.calls.filter((c) => c.name === 'tools.open').length, 1);
  const r = await done;
  ok(r.ok);
  eq(host.state.logs.map((l) => l.text), ['false']);
});

test('AITools: falsche Werkzeuge, ohne Fähigkeit', async () => {
  const { done, logs } = start(`
    const tools = new AITools()
    for (const t of [null, { name: "mit Leerzeichen", run: () => 1 }, { name: "x" }, { name: "x", run: () => 1, parameters: { type: "string" } }])
      try { tools.add(t) } catch (e) { console.log(e.name) }
    try { tools.open() } catch (e) { console.log(e.name) }
  `, { capabilities: ['fs'] });
  await done;
  eq(logs(), ['TypeError', 'TypeError', 'TypeError', 'TypeError', 'UnsupportedError']);
});

test('AITools: Hinweise, Fortschritt und Abbruch', async () => {
  const { host, done, logs, server } = start(`
    const tools = new AITools()
    tools.add({ name: "lesen", readOnly: true, run: async (a, call) => {
      call.progress(0.25, "halb halb"); call.progress(0.1); call.progress(7); return "fertig" } })
    tools.add({ name: "lang", destructive: true, run: (a, call) => new Promise((resolve) => {
      call.onCancel(() => { console.log("Abbruch", call.isCancelled); call.progress(0.5); resolve("zu spät") }) }) })
    try { tools.add({ name: "x", readOnly: "ja", run: () => 1 }) } catch (e) { console.log(e.name) }
    tools.open()
  `);
  await flush();
  const [id, s] = server();
  eq(s.tools.map((t) => [t.readOnly, t.destructive]), [[true, null], [null, true]]);
  eq((await host.callTool(id, 'lesen')).content[0].text, 'fertig');
  eq(host.state.toolProgress.map((p) => [p.progress, p.message]), [[0.25, 'halb halb'], [1, null]]);
  const open = host.callTool(id, 'lang');
  await flush();
  host.cancelTool(id, open.call);
  await open;
  eq(host.state.toolProgress.length, 2);
  host.handlers['tools.close']({ id });
  await done;
  eq(logs(), ['TypeError', 'Abbruch true']);
});

test('AITools: strukturierte Ergebnisse (returns)', async () => {
  const { host, done, logs, server } = start(`
    const tools = new AITools()
    const returns = { type: "object", properties: { kcal: { type: "number" } }, required: ["kcal"] }
    tools.add({ name: "gut", returns, run: () => ({ kcal: 5, wann: new Date(0), leer: undefined }) })
    tools.add({ name: "fehlt", returns, run: () => ({ x: 1 }) })
    tools.add({ name: "liste", returns, run: () => [1] })
    tools.add({ name: "ohne", run: () => ({ kcal: 5 }) })
    try { tools.add({ name: "x", returns: { type: "array" }, run: () => 1 }) } catch (e) { console.log(e.name) }
    tools.open()
  `);
  await flush();
  const [id, s] = server();
  eq(s.tools.map((t) => t.returns?.required ?? null), [['kcal'], ['kcal'], ['kcal'], null]);
  const good = await host.callTool(id, 'gut');
  eq(good.structuredContent, { kcal: 5, wann: '1970-01-01T00:00:00.000Z' });
  eq(JSON.parse(good.content[0].text), good.structuredContent);
  for (const name of ['fehlt', 'liste']) {
    const r = await host.callTool(id, name);
    eq([r.isError, 'structuredContent' in r], [true, false]);
  }
  eq('structuredContent' in (await host.callTool(id, 'ohne')), false);
  host.handlers['tools.close']({ id });
  await done;
  eq(logs()[0], 'TypeError');
});

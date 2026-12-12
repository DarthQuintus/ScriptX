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

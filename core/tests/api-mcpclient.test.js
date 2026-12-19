// MCPClient: Werkzeuge fremder MCP-Server im Script.
import { test, eq, ok } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';
import { base64Encode } from '../src/encoding.js';
import { createMockHost, fakePNG } from '../../hosts/test/mock-host.js';

async function run(source, hostOpts = {}) {
  const host = createMockHost(hostOpts);
  const result = await runScript(source, { bridge: createBridge(host.transport), name: 'Test' });
  return { host, result, logs: host.state.logs.map((l) => l.text) };
}

const github = {
  tools: [
    { name: 'suchen', description: 'Sucht', inputSchema: { type: 'object', properties: { q: { type: 'string' } } }, annotations: { readOnlyHint: true }, outputSchema: { type: 'object' } },
    { name: 'leer' },
  ],
  call: (tool, args, report) => {
    report({ progress: 1, total: 4, message: 'los' });
    report({ progress: 2 });
    if (tool === 'kaputt') return { content: [{ type: 'text', text: 'geht nicht' }], isError: true };
    if (tool === 'stumm') return { isError: true };
    return {
      content: [{ type: 'text', text: `Suche ${args.q}` }, { type: 'image', mimeType: 'image/png', data: base64Encode(fakePNG(3, 2)) },
        { type: 'resource', resource: { uri: 'x://1', text: 'Anhang' } }, { type: 'audio', data: 'AAAA' }],
      structuredContent: { treffer: 2 },
    };
  },
};

test('MCPClient: Server, Werkzeuge, Aufruf', async () => {
  const { result, logs, host } = await run(`
    console.log((await MCPClient.servers()).join())
    const c = new MCPClient(" github ")
    console.log(JSON.stringify(await c.listTools()))
    const r = await c.callTool("suchen", { q: "x" })
    console.log(r.text, r.images.length, r.images[0].size.width, r.data.treffer)
    c.close()
  `, { mcpServers: { github } });
  ok(result.ok);
  eq(logs, ['github', JSON.stringify([
    { name: 'suchen', description: 'Sucht', parameters: { type: 'object', properties: { q: { type: 'string' } } }, returns: { type: 'object' }, readOnly: true, destructive: null },
    { name: 'leer', description: '', parameters: { type: 'object', properties: {} }, returns: null, readOnly: null, destructive: null },
  ]), 'Suche x\nAnhang 1 3 2']);
  eq(host.state.calls.filter((c) => c.name === 'mcp.close').map((c) => c.params), [{ server: 'github' }]);
});

test('MCPClient: Fehler', async () => {
  const { logs } = await run(`
    const c = new MCPClient("github")
    const versuche = [() => new MCPClient(), () => c.callTool(), () => c.callTool("suchen", [1]), () => c.callTool("kaputt"),
      () => c.callTool("stumm"), () => new MCPClient("fehlt").listTools()]
    for (const v of versuche) try { await v() } catch (e) { console.log(e.name, e.code ?? "-") }
    try { await c.callTool("kaputt") } catch (e) { console.log(e.message) }
  `, { mcpServers: { github } });
  eq(logs, ['TypeError -', 'TypeError -', 'TypeError -', 'Error tool_error', 'Error tool_error', 'HostError not_found', 'geht nicht']);
});

test('MCPClient: Fortschritt', async () => {
  const { logs, host } = await run(`
    const c = new MCPClient("github")
    await c.callTool("suchen", { q: "x" }, { onProgress: (p) => console.log(p.progress, p.total, p.message) })
    await c.callTool("suchen", { q: "x" }, { onProgress: () => { throw new Error("ups") } })
    await c.callTool("suchen", { q: "x" })
    try { await c.callTool("suchen", {}, { onProgress: 1 }) } catch (e) { console.log(e.name) }
  `, { mcpServers: { github } });
  eq(logs, ['1 4 los', '2 null null', 'MCPClient suchen: Error: ups', 'MCPClient suchen: Error: ups', 'TypeError']);
  eq(host.state.calls.filter((c) => c.name === 'mcp.callTool').map((c) => typeof c.params.progress), ['string', 'string', 'object']);
});

test('MCPClient: Ressourcen und Prompts', async () => {
  const png = base64Encode(fakePNG(3, 2));
  const server = {
    resources: [{ uri: 'x://1', name: 'eins', mimeType: 'text/plain' }],
    templates: [{ uriTemplate: 'x://{id}', name: 'alle', title: 'Alle' }],
    read: () => [{ uri: 'x://1', text: 'Hallo' }, { uri: 'x://b', mimeType: 'image/png', blob: png }, { uri: 'x://c', mimeType: 'application/pdf', blob: 'AAE=' }],
    prompts: [{ name: 'plan', arguments: [{ name: 'a', required: true }] }, { name: 'leer' }],
    get: (name, args) => ({ messages: [{ role: 'user', content: { type: 'text', text: JSON.stringify(args) } }, { role: 'assistant', content: { type: 'image', data: png } }] }),
  };
  const { logs } = await run(`
    const c = new MCPClient("s")
    console.log(JSON.stringify([await c.listResources(), await c.listResourceTemplates(), await c.listPrompts()]))
    const r = await c.readResource("x://1")
    console.log(r.text, r.images.length, r.contents.map((x) => x.text ?? x.data.length).join())
    const p = await c.getPrompt("plan", { a: 1, b: null })
    console.log(p.text, p.description === "", p.messages.map((m) => m.role + m.images.length).join())
    for (const v of [() => c.readResource(), () => c.getPrompt(), () => c.getPrompt("x", [])]) try { await v() } catch (e) { console.log(e.name) }
  `, { mcpServers: { s: server } });
  eq(JSON.parse(logs[0]), [
    [{ uri: 'x://1', name: 'eins', title: null, description: '', mimeType: 'text/plain' }],
    [{ uriTemplate: 'x://{id}', name: 'alle', title: 'Alle', description: '', mimeType: null }],
    [{ name: 'plan', title: null, description: '', arguments: [{ name: 'a', description: '', required: true }] }, { name: 'leer', title: null, description: '', arguments: [] }],
  ]);
  eq(logs[1], `Hallo 1 Hallo,${fakePNG(3, 2).length},2`);
  eq(logs.slice(2), ['{"a":"1"} true user0,assistant1', 'TypeError', 'TypeError', 'TypeError']);
});

test('MCPClient: ohne Fähigkeit', async () => {
  const { logs } = await run(`
    console.log(ScriptX.supports("mcp"))
    try { await new MCPClient("x").listTools() } catch (e) { console.log(e.name) }
  `, { capabilities: ['fs'] });
  eq(logs, ['false', 'UnsupportedError']);
});

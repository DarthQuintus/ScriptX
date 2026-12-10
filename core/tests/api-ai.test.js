// AI (KI über das Abo) und die Erkennung von ScriptX.
import { test, eq } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';
import { base64Encode } from '../src/encoding.js';
import { createMockHost, fakePNG } from '../../hosts/test/mock-host.js';

async function run(source, hostOpts = {}) {
  const host = createMockHost(hostOpts);
  const r = await runScript(source, { bridge: createBridge(host.transport), name: 'T' });
  const logs = host.state.logs.map((l) => l.text);
  if (!r.ok) throw new Error('Script fehlgeschlagen: ' + logs.join(' | '));
  return { host, logs };
}

test('ScriptX: Script erkennt die Laufzeit', async () => {
  const src = 'console.log(typeof ScriptX !== "undefined", ScriptX.platform, ScriptX.version, ScriptX.supports("ai"))';
  eq((await run(src)).logs, ['true test mock true']);
  eq((await run(src, { capabilities: ['fs'] })).logs, ['true test mock false']);
});

test('AI: Antwort, laufender Text, Rückfrage mit Verlauf, neues Gespräch', async () => {
  const { host, logs } = await run(`
    const ai = new AI()
    ai.instructions = "Regeln"; ai.model = "sonnet"
    ai.onText = (neu, alles) => console.log("+" + neu, alles)
    const p = ai.ask("Frage 1"); console.log(ai.isBusy)
    console.log(await p, ai.isBusy, JSON.stringify(ai.limits))
    await ai.ask("Frage 2")
    ai.reset(); await ai.ask("Frage 3")
  `, { ai: async (p, emit) => {
    if (p.prompt === 'Frage 1') { emit('Hal'); emit('lo'); }
    return { text: 'Hallo', session: 'S', limits: { fiveHour: { used: 0.5, resetsAt: 1 }, sevenDay: null } };
  } });
  eq(logs, ['true', '+Hal Hal', '+lo Hallo', 'Hallo false {"fiveHour":{"used":0.5,"resetsAt":1},"sevenDay":null}']);
  eq(host.state.aiRequests.map((r) => [r.prompt, r.session]), [['Frage 1', null], ['Frage 2', 'S'], ['Frage 3', null]]);
  const first = host.state.aiRequests[0];
  eq([first.provider, first.instructions, first.model, first.images], ['claude', 'Regeln', 'sonnet', []]);
});

test('AI: Bilder, falsche Eingaben, doppelte Anfrage', async () => {
  const png = base64Encode(fakePNG(4, 3));
  const { host, logs } = await run(`
    const d = Data.fromBase64String("${png}")
    const ai = new AI()
    await ai.ask("Bild", [d, Image.fromData(d)])
    for (const f of [() => ai.ask("  "), () => ai.ask("x", ["kein Bild"])]) try { await f() } catch (e) { console.log(e.name) }
    const p = ai.ask("a")
    try { await ai.ask("b") } catch (e) { console.log(e.message) }
    await p
  `);
  eq(host.state.aiRequests[0].images, [{ mediaType: 'image/png', data: png }, { mediaType: 'image/png', data: png }]);
  eq(logs, ['TypeError', 'TypeError', 'AI: Es läuft schon eine Anfrage.']);
});

test('AI: Abbrechen und Fehler; danach geht es weiter', async () => {
  const { logs } = await run(`
    const ai = new AI()
    const p = ai.ask("warten"); await Promise.resolve(); await Promise.resolve(); await Promise.resolve()
    ai.cancel()
    try { await p } catch (e) { console.log(e.code, ai.isBusy) }
    try { await ai.ask("voll") } catch (e) { console.log(e.code, e.message) }
    console.log(await ai.ask("gut"))
    console.log((await AI.providers())[0].id)
  `, { ai: (p) => {
    if (p.prompt === 'warten') return new Promise(() => {});
    if (p.prompt === 'voll') return Object.assign(new Error('Kontingent aufgebraucht'), { code: 'limit_reached' });
    return { text: 'ok' };
  } });
  eq(logs, ['cancelled false', 'limit_reached Kontingent aufgebraucht', 'ok', 'claude']);
});

test('AI: ohne Fähigkeit kommt UnsupportedError', async () => {
  const { logs } = await run('try { await new AI().ask("x") } catch (e) { console.log(e.name) }', { capabilities: ['fs'] });
  eq(logs, ['UnsupportedError']);
});

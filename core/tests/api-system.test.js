// Phase 5: Mitteilungen, CallbackURL, URLScheme, Location.
import { test, eq } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';
import { createMockHost } from '../../hosts/test/mock-host.js';

async function run(source, opts = {}, hostOpts = {}) {
  const host = createMockHost(hostOpts);
  const r = await runScript(source, { bridge: createBridge(host.transport), name: 'T', ...opts });
  const logs = host.state.logs.map((l) => l.text);
  if (!r.ok) throw new Error('Script fehlgeschlagen: ' + logs.join(' | '));
  return { host, logs };
}

test('Notification: sofort senden mit allen Feldern', async () => {
  const { host } = await run(`
    const n = new Notification()
    n.identifier = "x"; n.title = "Titel"; n.body = "Text"; n.sound = "default"; n.openURL = URLScheme.forRunningScript()
    n.userInfo = { a: 1 }; n.threadIdentifier = "t"
    n.addAction("Öffnen", "https://example.com"); n.addAction("Weg", null, true)
    await n.schedule()
  `);
  eq(host.state.notifications, [{
    id: 'x', title: 'Titel', subtitle: '', body: 'Text', sound: 'default', badge: null, threadId: 't',
    openURL: 'scriptx:///run/T', scriptName: 'T', userInfo: { a: 1 },
    actions: [{ title: 'Öffnen', url: 'https://example.com', destructive: false }, { title: 'Weg', url: null, destructive: true }],
    trigger: null,
  }]);
});

test('Notification: Auslöser, Abfragen, Entfernen', async () => {
  const { logs } = await run(`
    const mk = (id) => { const n = new Notification(); n.identifier = id; n.title = id; return n }
    const a = mk("a"); a.setTriggerDate(new Date(2000000000000)); await a.schedule()
    const b = mk("b"); b.setWeeklyTrigger(2, 8, 30, true); await b.schedule()
    const c = mk("c"); c.setDailyTrigger(7, 5); await c.schedule()
    const d = mk("d"); await d.schedule()
    const p = await Notification.allPending()
    console.log(p.map(n => n.identifier).join(","), p[0] instanceof Notification, p[0].nextTriggerDate.getTime())
    console.log(JSON.stringify(p[1]._trigger), JSON.stringify(p[2]._trigger))
    console.log((await Notification.allDelivered()).map(n => n.title + n.deliveryDate.getTime()).join(","))
    await Notification.removePending(["a"]); await b.remove()
    console.log((await Notification.allPending()).length)
    await Notification.removeAllPending(); await Notification.removeAllDelivered()
    console.log((await Notification.allPending()).length, (await Notification.allDelivered()).length)
    try { a.setTriggerDate("morgen") } catch (e) { console.log(e.name) }
  `);
  eq(logs, ['a,b,c true 2000000000000',
    '{"type":"calendar","weekday":2,"hour":8,"minute":30,"repeats":true} {"type":"calendar","weekday":null,"hour":7,"minute":5,"repeats":false}',
    'd' + Date.UTC(2026, 0, 1), '1', '0 0', 'TypeError']);
});

test('Notification: args.notification und Notification.current()', async () => {
  const src = 'console.log(args.notification ? args.notification.userInfo.k : null, Notification.current() === args.notification)\nNotification.resetCurrent(); console.log(Notification.current())';
  eq((await run(src, { args: { notification: { id: 'n', title: 'x', userInfo: { k: 7 } } } })).logs, ['7 true', 'null']);
  eq((await run(src)).logs, ['null true', 'null']);
});

test('CallbackURL: URL bauen, Antwort, Abbruch', async () => {
  const src = `
    const cb = new CallbackURL("shortcuts://x-callback-url/run-shortcut")
    cb.addParameter("name", "Bild & mehr"); cb.addParameter("input", "text")
    console.log(cb.getURL())
    try { console.log((await cb.open()).result) } catch (e) { console.log(e.code, e.message) }
    const q = new CallbackURL("x://y?z=1"); q.addParameter("a", 2); console.log(q.getURL())`;
  const url = 'shortcuts://x-callback-url/run-shortcut?name=Bild%20%26%20mehr&input=text';
  eq((await run(src, {}, { callback: () => ({ result: 'ok' }) })).logs, [url, 'ok', 'x://y?z=1&a=2']);
  const err = Object.assign(new Error('Abgebrochen'), { code: 'cancelled' });
  eq((await run(src, {}, { callback: () => err })).logs, [url, 'cancelled Abgebrochen', 'x://y?z=1&a=2']);
});

test('Fähigkeit fehlt → UnsupportedError (Notification, CallbackURL, Location)', async () => {
  const { logs } = await run(`
    for (const f of [() => new Notification().schedule(), () => new CallbackURL("a://b").open(), () => Location.current()])
      try { await f(); console.log("kein Fehler") } catch (e) { console.log(e.name) }
    try { Location.setAccuracyToBest() } catch (e) { console.log(e.name) }
  `, {}, { capabilities: ['fs'] });
  eq(logs, Array(4).fill('UnsupportedError'));
});

test('URLScheme: Adressen zum Starten und Öffnen, Parameter anhängbar', async () => {
  eq((await run('console.log(URLScheme.forRunningScript() + "?p=1", URLScheme.forOpeningScript())', { name: 'Mein Script' })).logs,
    ['scriptx:///run/Mein%20Script?p=1 scriptx:///open/Mein%20Script']);
});

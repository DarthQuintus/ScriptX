// Phase 2: Klassen mit Host-Aufrufen und der Ablauf eines Laufs (Timer, Script.complete, Abbrechen).
import { test, eq, ok } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';
import { createMockHost } from '../../hosts/test/mock-host.js';

function setup(opts) {
  const host = createMockHost(opts);
  return { host, bridge: createBridge(host.transport) };
}
const flush = async (n = 60) => { for (let i = 0; i < n; i++) await Promise.resolve(); };
const logs = (host) => host.state.logs.map((l) => l.text);

async function run(source, opts = {}, hostOpts = {}) {
  const { host, bridge } = setup(hostOpts);
  const r = await runScript(source, { bridge, name: 'T', ...opts });
  if (!r.ok && !opts.expectError) throw new Error('Script fehlgeschlagen: ' + logs(host).join(' | '));
  return { host, r, logs: logs(host) };
}

test('FileManager: Ordner, schreiben, lesen, listen, verschieben, löschen', async () => {
  const { host, logs: l } = await run(`
    const fm = FileManager.iCloud()
    const dir = fm.joinPath(fm.documentsDirectory(), "App")
    fm.createDirectory(fm.joinPath(dir, "a/b"), true)
    fm.writeString(fm.joinPath(dir, "s.json"), JSON.stringify({x: 1}))
    fm.write(fm.joinPath(dir, "bin"), Data.fromBytes([0, 255]))
    console.log(fm.documentsDirectory(), FileManager.local().documentsDirectory(), fm.cacheDirectory(), fm.temporaryDirectory())
    console.log(fm.fileExists(dir), fm.isDirectory(dir), fm.isDirectory(dir + "/s.json"), fm.fileExists(dir + "/fehlt"))
    console.log(JSON.parse(fm.readString(dir + "/s.json")).x, fm.read(dir + "/bin").getBytes().join(","))
    console.log(fm.listContents(dir).join(","))
    fm.move(dir + "/s.json", dir + "/t.json"); fm.copy(dir + "/t.json", dir + "/u.json"); fm.remove(dir + "/a")
    console.log(fm.listContents(dir).join(","), fm.fileSize(dir + "/t.json"), fm.modificationDate(dir + "/t.json").getTime())
    console.log(fm.fileName("/x/Bild.final.png"), fm.fileName("/x/Bild.png", true), fm.fileExtension("/x/a.JSON"), fm.getUTI("a.json"))
    console.log(fm.isFileStoredIniCloud(dir + "/t.json"), FileManager.local().isFileStoredIniCloud("/local/x"))
  `);
  eq(l, [
    '/icloud /local /cache /tmp',
    'true true false false',
    '1 0,255',
    'a,bin,s.json',
    'bin,t.json,u.json 0.007 ' + Date.UTC(2026, 0, 1),
    'Bild.final Bild.png JSON public.json',
    'true false',
  ]);
  ok(host.state.files.has('/icloud/App/u.json'));
});

test('FileManager: Fehler bei fehlenden Dateien, iCloud-Download', async () => {
  const { logs: l } = await run(`
    const fm = FileManager.iCloud()
    try { fm.readString("/icloud/weg.txt") } catch (e) { console.log("Fehler", e.code) }
    console.log(Data.fromFile("/icloud/weg.txt"))
    console.log(fm.isFileDownloaded("/icloud/w.txt"))
    await fm.downloadFileFromiCloud("/icloud/w.txt")
    console.log(fm.isFileDownloaded("/icloud/w.txt"))
  `, {}, { files: { '/icloud/w.txt': 'x' }, notDownloaded: ['/icloud/w.txt'] });
  eq(l, ['Fehler not_found', 'null', 'false', 'true']);
});

test('Keychain: set, get, contains, remove; fehlender Eintrag wirft', async () => {
  const { host, logs: l } = await run(`
    Keychain.set("k", "geheim")
    console.log(Keychain.contains("k"), Keychain.get("k"), Keychain.get("alt"))
    Keychain.remove("k")
    console.log(Keychain.contains("k"))
    try { Keychain.get("k") } catch (e) { console.log(e.code) }
  `, {}, { secrets: { alt: 'a' } });
  eq(l, ['true geheim a', 'false', 'not_found']);
  eq([...host.state.secrets.keys()], ['alt']);
});

test('Keychain ohne Fähigkeit → UnsupportedError', async () => {
  const { logs: l } = await run(`try { Keychain.get("k") } catch (e) { console.log(e.name) }`, {}, { capabilities: ['fs'] });
  eq(l, ['UnsupportedError']);
});

test('Request: loadJSON, loadString, load, response, Header, Body', async () => {
  const { host, logs: l } = await run(`
    const r = new Request("https://api.example/x")
    r.headers = { "X-Key": "1" }
    r.timeoutInterval = 5
    const j = await r.loadJSON()
    console.log(j.a, r.response.statusCode, r.response.mimeType, r.response.textEncodingName)
    const p = new Request("https://api.example/post")
    p.method = "post"; p.body = JSON.stringify({ q: 1 })
    console.log(await p.loadString(), p.response.statusCode)
    const b = await new Request("https://api.example/bin").load()
    console.log(b.getBytes().join(","))
  `, {}, {
    responses: {
      'https://api.example/x': { body: '{"a": 42}', headers: { 'Content-Type': 'application/json; charset=UTF-8' } },
      'POST https://api.example/post': (p) => ({ status: 201, body: 'echo:' + p.body }),
      'https://api.example/bin': { body: Uint8Array.from([7, 8]) },
    },
  });
  eq(l, ['42 200 application/json utf-8', 'echo:eyJxIjoxfQ== 201', '7,8']);
  eq(host.state.requests[0].headers, { 'X-Key': '1' });
  eq(host.state.requests[0].timeout, 5);
  eq(host.state.requests[0].body, null);
});

test('Request: Netzfehler und ungültiges JSON werfen, HTTP-Fehlerstatus nicht', async () => {
  const { logs: l } = await run(`
    try { await new Request("https://weg").load() } catch (e) { console.log(e.code) }
    try { await new Request("https://html").loadJSON() } catch (e) { console.log(e.code) }
    const r = new Request("https://404"); await r.loadString(); console.log(r.response.statusCode)
  `, {}, { responses: { 'https://html': { body: '<html>' }, 'https://404': { status: 404, body: 'x' } } });
  eq(l, ['network', 'invalid_json', '404']);
});

test('Request: Multipart', async () => {
  const { host } = await run(`
    const r = new Request("https://up")
    r.method = "POST"
    r.addParameterToMultipart("a", "1")
    r.addFileDataToMultipart(Data.fromString("hi"), "text/plain", "f", "f.txt")
    await r.load()
  `, {}, { responses: { 'POST https://up': {} } });
  const req = host.state.requests[0];
  ok(/^multipart\/form-data; boundary=/.test(req.headers['Content-Type']));
  const { base64Decode, utf8Decode } = await import('../src/encoding.js');
  const body = utf8Decode(base64Decode(req.body));
  ok(body.includes('name="a"\r\n\r\n1\r\n') && body.includes('filename="f.txt"\r\nContent-Type: text/plain\r\n\r\nhi\r\n'), body);
});

test('Device: Angaben aus host.info', async () => {
  const { logs: l } = await run(`
    console.log(Device.name(), Device.model(), Device.systemName(), Device.systemVersion(), Device.isPad(), Device.isPhone())
    console.log(Device.locale(), Device.language(), Device.preferredLanguages().join(","), Device.isUsingDarkAppearance())
    console.log(Device.screenSize().width, Device.screenScale(), Device.screenResolution().width)
  `, {}, { darkMode: true });
  eq(l, ['Test-Mac Mac macOS 26.0 false false', 'de_DE de de-DE,en-US true', '1512 2 3024']);
});

test('Color.dynamic im Lauf folgt darkMode des Hosts', async () => {
  const { logs: l } = await run(`console.log(Color.dynamic(Color.white(), Color.black()).hex)`, {}, { darkMode: true });
  eq(l, ['000000']);
});

test('Script und URLScheme', async () => {
  const { r, logs: l } = await run(`
    console.log(Script.name(), URLScheme.forRunningScript(), URLScheme.parameter("q"), URLScheme.allParameters().q)
    Script.setShortcutOutput({ a: 1 })
  `, { name: 'Mein Script', args: { queryParameters: { q: 'x' } } });
  eq(l, ['Mein Script scriptx://run?scriptName=Mein%20Script x x']);
  eq(r.shortcutOutput, { a: 1 });
});

test('Timer: einmalig und wiederholt, Lauf wartet auf Timer', async () => {
  const { logs: l } = await run(`
    Timer.schedule(300, false, () => console.log("spät"))
    Timer.schedule(100, false, () => console.log("früh"))
    let n = 0
    Timer.schedule(50, true, (t) => { console.log("tick", ++n); if (n === 3) t.invalidate() })
    console.log("oben fertig")
  `);
  // bei 100 ms sind „früh“ und „tick 2“ gleichzeitig fällig: „früh“ wurde zuerst angemeldet
  eq(l, ['oben fertig', 'tick 1', 'früh', 'tick 2', 'tick 3', 'spät']);
});

test('Timer: invalidate vor dem Feuern', async () => {
  const { logs: l } = await run(`
    const t = new Timer(); t.timeInterval = 100
    t.schedule(() => console.log("nie"))
    t.invalidate()
    console.log("ok")
  `);
  eq(l, ['ok']);
});

test('Lauf endet erst, wenn offene Netz-Aufrufe fertig sind', async () => {
  const { logs: l } = await run(`
    new Request("https://a").loadString().then((s) => console.log("später", s))
    console.log("oben fertig")
  `, {}, { responses: { 'https://a': { body: 'A' } } });
  eq(l, ['oben fertig', 'später A']);
});

test('Script.complete beendet den Lauf sofort, auch mit laufendem Timer', async () => {
  const { r, logs: l } = await run(`
    Timer.schedule(100, true, () => console.log("tick"))
    Script.complete()
  `);
  ok(r.ok);
  eq(l, []);
});

test('Abbrechen: Lauf endet mit cancelled, weitere Host-Aufrufe schlagen fehl', async () => {
  const { host, bridge } = setup({ manualClock: true });
  let theRun = null;
  const p = runScript(`
    Timer.schedule(1000, true, () => console.log("tick"))
    await new Promise(() => {}) // hängt für immer
  `, { bridge, name: 'Hänger', onRun: (r) => { theRun = r; } });
  await flush();
  host.advance(1000);
  await flush();
  ok(theRun.cancel());
  const r = await p;
  eq(r.ok, false);
  eq(r.error.code, 'cancelled');
  eq(logs(host), ['tick', 'Script wurde abgebrochen.']);
  host.advance(5000);
  await flush();
  eq(logs(host).length, 2, 'nach dem Abbrechen tickt nichts mehr');
  eq(theRun.cancel(), false);
});

test('Lauf wartet auf längere .then-Ketten nach dem letzten Host-Aufruf', async () => {
  const { logs: l } = await run(`
    const fm = FileManager.local()
    new Request("https://a").loadString()
      .then(async (s) => { await null; await null; return s + "B" })
      .then(async (s) => { for (let i = 0; i < 10; i++) await null; console.log(s + "C") })
  `, {}, { responses: { 'https://a': { body: 'A' } } });
  eq(l, ['ABC']);
});

test('Fehler im Script beendet den Lauf trotz Timer', async () => {
  const { r, logs: l } = await run(`
    Timer.schedule(100, true, () => {})
    await null
    throw new Error("kaputt")
  `, { expectError: true });
  eq(r.ok, false);
  eq(l, ['T:4: Error: kaputt']);
});

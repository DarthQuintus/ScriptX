// Phase 3: Fenster und Dialoge gegen den Mock-Host.
import { test, eq, ok } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';
import { base64Encode, base64Decode } from '../src/encoding.js';
import { createMockHost, fakePNG, fakeJPEG } from '../../hosts/test/mock-host.js';

const logs = (host) => host.state.logs.map((l) => l.text);
const flush = async (n = 40) => { for (let i = 0; i < n; i++) await Promise.resolve(); };

async function run(source, hostOpts = {}, { expectError = false } = {}) {
  const host = createMockHost(hostOpts);
  const bridge = createBridge(host.transport);
  const r = await runScript(source, { bridge, name: 'T' });
  if (!r.ok && !expectError) throw new Error('Script fehlgeschlagen: ' + logs(host).join(' | '));
  return { host, r, logs: logs(host) };
}

test('Alert: Aktionen, Abbrechen = -1, Textfelder, Sheet', async () => {
  const { host, logs: l } = await run(`
    const a = new Alert()
    a.title = "Titel"; a.message = "Text"
    a.addAction("Eins"); a.addCancelAction("Abbrechen"); a.addDestructiveAction("Löschen")
    const f = a.addTextField("Name", "Vorgabe"); f.setNumberPadKeyboard()
    a.addSecureTextField("Passwort")
    console.log(await a.presentAlert(), a.textFieldValue(0), a.textFieldValue(1))
    console.log(await a.presentSheet())
    console.log(await a.presentAlert())
    const b = new Alert(); b.title = "Nur OK"
    console.log(await b.presentAlert())
  `, { alertAnswers: [{ index: 1, texts: ['Ida', 'geheim'] }, { index: 2 }, { index: -1 }, { index: 0 }] });
  eq(l, ['1 Ida geheim', '-1', '-1', '0']);
  const first = host.state.presented[0];
  eq(first.actions.map((x) => x.style), ['default', 'destructive', 'cancel']);
  eq(first.textFields, [{ placeholder: 'Name', text: 'Vorgabe', secure: false }, { placeholder: 'Passwort', text: '', secure: true }]);
  eq([first.sheet, host.state.presented[1].sheet], [false, true]);
  eq(host.state.presented[3].actions, [{ title: 'OK', style: 'default' }]);
});

test('Alert ohne Fähigkeit ui → UnsupportedError', async () => {
  const { logs: l } = await run(`try { await new Alert().presentAlert() } catch (e) { console.log(e.name, e.feature) }`, { capabilities: ['fs'] });
  eq(l, ['UnsupportedError ui.alert']);
});

test('UITable: Modell, Auswahl, Knopf, reload, Lauf wartet bis zum Schließen', async () => {
  let rowsAtReload = null;
  const { host, logs: l } = await run(`
    const t = new UITable(); t.showSeparators = true
    const h = new UITableRow(); h.isHeader = true; h.addText("Kopf"); t.addRow(h)
    const r = new UITableRow(); r.height = 60; r.backgroundColor = new Color("#ff0000")
    const c = r.addText("A", "a"); c.titleFont = Font.boldSystemFont(14); c.titleColor = Color.blue(); c.centerAligned(); c.widthWeight = 3
    const btn = r.addButton("Los"); btn.onTap = () => console.log("Knopf")
    r.onSelect = (i) => { console.log("Zeile", i); const n = new UITableRow(); n.addText("neu"); t.addRow(n); t.reload() }
    r.dismissOnSelect = false
    t.addRow(r)
    await t.present(true)
    console.log("zu")
  `, {
    onTable: async (state, params, host) => {
      host.emit('ui.tableSelect', { id: params.id, row: 1, cell: 1 });
      host.emit('ui.tableSelect', { id: params.id, row: 1, cell: null });
      await flush();
      rowsAtReload = state.tables.get(params.id).rows.length;
    },
  });
  eq(l, ['Knopf', 'Zeile 1', 'zu']);
  eq(rowsAtReload, 3);
  const t = host.state.presented[0];
  eq([t.fullscreen, t.showSeparators, t.rows.length], [true, true, 2]);
  eq(t.rows[0].isHeader, true);
  const row = t.rows[1];
  eq([row.height, row.selectable, row.dismissOnSelect, row.backgroundColor], [60, true, false, { hex: 'FF0000', alpha: 1 }]);
  eq(row.cells[0], {
    type: 'text', title: 'A', subtitle: 'a', titleColor: { hex: '0000FF', alpha: 1 }, subtitleColor: null,
    titleFont: { name: 'system', size: 14, weight: 'bold', design: 'default' }, subtitleFont: null,
    align: 'center', widthWeight: 3, image: null, url: null, tappable: false, dismissOnTap: false,
  });
  eq([row.cells[1].type, row.cells[1].tappable], ['button', true]);
});

test('WebView: laden, evaluateJavaScript mit/ohne completion, getHTML, present', async () => {
  const { host, logs: l } = await run(`
    const wv = new WebView()
    await wv.loadHTML("<b>Hallo</b>", "https://basis/")
    console.log(await wv.evaluateJavaScript("1+1"), await wv.evaluateJavaScript("completion(42)", true))
    console.log(await wv.getHTML())
    await wv.loadFile("file:///icloud/App/index.html")
    await wv.waitForLoad()
    await wv.present(true)
    const w2 = new WebView(); await w2.loadURL("https://example.org")
    await WebView.loadHTML("<i>x</i>")
  `, { evaluate: (js, cb) => (js === '1+1' ? 2 : cb ? 42 : js.includes('outerHTML') ? '<html></html>' : null) });
  eq(l, ['2 42', '<html></html>']);
  const w1 = host.state.webViews.get('w1');
  eq(w1.loads.map((x) => x.html ?? x.file), ['<b>Hallo</b>', '/icloud/App/index.html']);
  eq(w1.loads[0].baseURL, 'https://basis/');
  eq(host.state.webViews.get('w2').loads[0].url, 'https://example.org');
  eq(host.state.presented.map((p) => [p.kind, p.id, p.fullscreen]), [['web', 'w1', true], ['web', 'w3', false]]);
});

test('WebView.shouldAllowRequest: Host fragt, Kern antwortet', async () => {
  const { host, logs: l } = await run(`
    const wv = new WebView()
    wv.shouldAllowRequest = (req) => { console.log("Anfrage", req.url); return !req.url.startsWith("app://") }
    await wv.loadHTML("<a href='app://x'>x</a>")
    await wv.present()
  `, {
    onPresentWeb: async (state, params, host) => {
      ok(params.intercept, 'intercept fehlt');
      host.emit('web.request', { id: params.id, requestId: 7, url: 'app://knopf', method: 'GET' });
      host.emit('web.request', { id: params.id, requestId: 8, url: 'https://ok', method: 'GET' });
      await flush();
    },
  });
  eq(l, ['Anfrage app://knopf', 'Anfrage https://ok']);
  eq(host.state.allowed, [{ id: 'w1', requestId: 7, allow: false }, { id: 'w1', requestId: 8, allow: true }]);
  eq(host.state.webViews.get('w1').loads[0].intercept, true);
});

test('Image: fromData, fromFile, size, Data.fromPNG/fromJPEG, FileManager.readImage/writeImage', async () => {
  const png = fakePNG(640, 480);
  const { host, logs: l } = await run(`
    const fm = FileManager.iCloud()
    const img = fm.readImage("/icloud/bild.png")
    console.log(img.size.width, img.size.height, Image.fromData(Data.fromString("kein Bild")), Image.fromFile("/icloud/fehlt.png"))
    const jpg = Data.fromJPEG(img)
    console.log(jpg.getBytes().slice(0, 2).join(","), Image.fromData(jpg).size.width, Data.fromPNG(img).length)
    fm.writeImage("/icloud/kopie.jpg", img); fm.writeImage("/icloud/kopie.png", img)
    try { new Image() } catch (e) { console.log(e.name) }
  `, { files: { '/icloud/bild.png': png } });
  eq(l, ['640 480 null null', '255,216 640 33', 'TypeError']);
  eq(Array.from(host.state.files.get('/icloud/kopie.jpg').slice(0, 2)), [0xff, 0xd8]);
  eq(Array.from(host.state.files.get('/icloud/kopie.png')), Array.from(png));
});

test('Request.loadImage und addImageToMultipart', async () => {
  const { host, logs: l } = await run(`
    const img = await new Request("https://bild").loadImage()
    console.log(img.size.width)
    const r = new Request("https://hoch"); r.method = "POST"
    r.addImageToMultipart(img, "foto"); await r.load()
    try { await new Request("https://text").loadImage() } catch (e) { console.log(e.code) }
  `, { responses: { 'https://bild': { body: fakeJPEG(12, 34) }, 'POST https://hoch': { body: 'ok' }, 'https://text': { body: 'hallo' } } });
  eq(l, ['12', 'invalid_image']);
  const body = String.fromCharCode(...base64Decode(host.state.requests[1].body).slice(0, 200));
  ok(body.includes('name="foto"; filename="foto.jpg"') && body.includes('image/jpeg'), body);
});

test('Pasteboard: Text und Bild', async () => {
  const { host, logs: l } = await run(`
    console.log(Pasteboard.pasteString())
    Pasteboard.copyString("neu"); console.log(Pasteboard.paste())
    Pasteboard.copyImage(Image.fromFile("/icloud/b.png"))
    console.log(Pasteboard.pasteImage().size.height, Pasteboard.pasteString())
  `, { clipboard: 'alt', files: { '/icloud/b.png': fakePNG(3, 4) } });
  eq(l, ['alt', 'neu', '4 null']);
  ok(host.state.clipboardImage);
});

test('DocumentPicker: open, openFile, Abbruch, export, exportString, exportImage', async () => {
  const { host, logs: l } = await run(`
    console.log((await DocumentPicker.open(["public.json"])).join(","))
    console.log(await DocumentPicker.openFile())
    try { await DocumentPicker.openFolder() } catch (e) { console.log("abgebrochen", e.code) }
    console.log(JSON.stringify(await DocumentPicker.export("/icloud/a.txt")))
    console.log(JSON.stringify(await DocumentPicker.exportString("Inhalt", "x.csv")))
    await DocumentPicker.exportImage(Image.fromFile("/icloud/b.png"))
  `, { pickedFiles: [['/a.json', '/b.json'], ['/c.txt'], []], exportedFiles: [['/ziel/a.txt']], files: { '/icloud/b.png': fakePNG(1, 1) } });
  eq(l, ['/a.json,/b.json', '/c.txt', 'abgebrochen cancelled', '["/ziel/a.txt"]', '[]']);
  const p = host.state.presented;
  eq([p[0].types, p[0].multiple, p[2].directory], [['public.json'], true, true]);
  eq([p[3].path, p[4].name, p[5].name], ['/icloud/a.txt', 'x.csv', 'Untitled.png']);
  eq(String.fromCharCode(...base64Decode(p[4].data)), 'Inhalt');
});

test('ShareSheet, QuickLook, Safari', async () => {
  const { host, logs: l } = await run(`
    const r = await ShareSheet.present(["/icloud/a.gcode", "https://x.org", "Hallo", Image.fromFile("/icloud/b.png")])
    console.log(r.completed, r.activity_type)
    await QuickLook.present("/icloud/a.gcode"); await QuickLook.present("nur Text", true)
    Safari.open("https://example.org")
    await Safari.openInApp("https://in.app", true)
  `, { files: { '/icloud/a.gcode': 'G1', '/icloud/b.png': fakePNG(1, 1) } });
  eq(l, ['true test.share']);
  const p = host.state.presented;
  eq(p[0].items.map((i) => i.type), ['file', 'url', 'text', 'image']);
  eq(p[0].items[0].value, '/icloud/a.gcode');
  eq([p[1].path, p[2].name, p[2].fullscreen], ['/icloud/a.gcode', 'Text.txt', true]);
  eq(host.state.opened, ['https://example.org']);
  eq([p[3].kind, p[3].fullscreen], ['web', true]);
});

test('Photos: fromLibrary, save, nicht unterstützte Quellen', async () => {
  const { host, logs: l } = await run(`
    const img = await Photos.fromLibrary(); console.log(img.size.width)
    await Photos.save(img)
    try { await Photos.fromCamera() } catch (e) { console.log(e.name) }
    try { await Photos.fromLibrary() } catch (e) { console.log(e.code) }
  `, { pickedFiles: [['/icloud/b.png']], files: { '/icloud/b.png': fakePNG(9, 9) } });
  eq(l, ['9', 'UnsupportedError', 'cancelled']);
  eq(host.state.presented[0].types, ['public.image']);
  eq(base64Decode(host.state.photos[0])[0], 0xff);
});

test('DatePicker, Mail, Message', async () => {
  const t = Date.UTC(2026, 11, 24, 18);
  const { host, logs: l } = await run(`
    const d = new DatePicker(); d.minimumDate = new Date(0); d.minuteInterval = 15
    console.log((await d.pickDateAndTime()).getTime(), await d.pickCountdownDuration())
    try { await d.pickDate() } catch (e) { console.log(e.code) }
    const m = new Mail(); m.toRecipients = ["a@b.c"]; m.subject = "Betreff"; m.body = "Text"
    m.addDataAttachment(Data.fromString("x"), "text/plain", "x.txt")
    console.log(await m.send())
    const s = new Message(); s.recipients = ["+49"]; s.body = "Hi"; await s.send()
  `, { datePicks: [t, 90, null] });
  eq(l, [`${t} 90`, 'cancelled', 'sent']);
  const p = host.state.presented;
  eq([p[0].mode, p[0].min, p[0].minuteInterval, p[1].mode], ['dateAndTime', 0, 15, 'countdown']);
  eq([p[3].kind, p[3].to, p[3].subject], ['mail', ['a@b.c'], 'Betreff']);
  ok(p[3].attachments[0].endsWith('/x.txt') && host.state.files.has(p[3].attachments[0]), 'Anhang fehlt');
  eq([p[4].kind, p[4].to, p[4].body], ['message', ['+49'], 'Hi']);
});

test('Phase-3-Klassen sind keine Platzhalter mehr', async () => {
  const { logs: l } = await run(`
    console.log([Alert, UITable, UITableRow, UITableCell, WebView, QuickLook, DocumentPicker, ShareSheet, Pasteboard, Safari, Photos, DatePicker, Mail, Message, Image].map((c) => typeof c).join(","))
  `);
  eq(l, ['function,function,function,function,function,object,object,object,object,object,object,function,function,function,function']);
});

// Nach dem Schließen des Fensters (onPresentWeb kehrt zurück) endet der Lauf von selbst.
const closedText = 'Fenster geschlossen – Script beendet.';

test('Fenster geschlossen: hängendes Script endet', async () => {
  const { r, logs: l } = await run('const w = new WebView(); await w.loadHTML("x"); await w.present(); await new Promise(() => {})');
  eq([r.ok, l], [true, [closedText]]);
});

test('Fenster geschlossen: Abfrageschleife endet', async () => {
  const { host, r, logs: l } = await run(`
    const w = new WebView(); await w.loadHTML("x"); w.present()
    while (true) { await new Promise((f) => Timer.schedule(400, false, f)); await w.evaluateJavaScript("1") }`);
  eq([r.ok, l], [true, [closedText]]);
  const n = host.state.webViews.get('w1').evaluated.length;
  await flush(200);
  eq(host.state.webViews.get('w1').evaluated.length, n);
});

test('Fenster geschlossen: wer noch arbeitet, darf fertig werden', async () => {
  const { logs: l } = await run(`
    const w = new WebView(); await w.loadHTML("x"); await w.present()
    const fm = FileManager.local()
    for (let i = 0; i < 4; i++) { await new Promise((f) => Timer.schedule(2000, false, f)); fm.fileExists("/a") }
    console.log("fertig")`);
  eq(l, ['fertig']);
});

test('Fenster geschlossen: ein anderes offenes Fenster hält den Lauf', async () => {
  let n = 0;
  const { logs: l } = await run(`
    const a = new WebView(), b = new WebView()
    const pa = a.present(), pb = b.present()
    await pb; console.log("b zu")
    await pa; console.log("a zu")`, {
    onPresentWeb: async (state, params, host) => { if (n++ === 0) for (let i = 0; i < 3000; i++) await Promise.resolve(); },
  });
  eq(l, ['b zu', 'a zu']);
});

test('Fenster geschlossen: normales Ende bleibt ohne Meldung', async () => {
  eq((await run('await WebView.loadHTML("x"); console.log("zu"); Script.complete()')).logs, ['zu']);
});

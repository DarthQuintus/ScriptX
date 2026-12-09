// Phase 4: Widgets, DrawContext, SFSymbol und HTML-Renderer gegen den Mock-Host.
import { test, eq, ok } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';
import { renderWidgetHTML } from '../src/render-html.js';
import { base64Encode } from '../src/encoding.js';
import { createMockHost, fakePNG } from '../../hosts/test/mock-host.js';

const logs = (host) => host.state.logs.map((l) => l.text);

async function run(source, hostOpts = {}, runOpts = {}) {
  const host = createMockHost(hostOpts);
  const bridge = createBridge(host.transport);
  const r = await runScript(source, { bridge, name: 'W', ...runOpts });
  if (!r.ok) throw new Error('Script fehlgeschlagen: ' + logs(host).join(' | '));
  return { host, r, logs: logs(host) };
}

test('ListWidget: Baum mit Text, Stack, Abstand, Datum, Hintergrund und Polsterung', async () => {
  const { r } = await run(`
    const w = new ListWidget()
    w.backgroundColor = Color.dynamic(Color.white(), Color.black())
    w.setPadding(1, 2, 3, 4)
    w.spacing = 5
    w.url = "https://example.com"
    w.refreshAfterDate = new Date(1000)
    const t = w.addText("Hallo")
    t.font = Font.boldRoundedSystemFont(20); t.textColor = new Color("#ff0000", 0.5)
    t.lineLimit = 2; t.minimumScaleFactor = 0.5; t.centerAlignText()
    t.shadowColor = Color.black(); t.shadowRadius = 4; t.shadowOffset = new Point(0, 1)
    w.addSpacer()
    w.addSpacer(8)
    const s = w.addStack()
    s.layoutVertically(); s.centerAlignContent(); s.size = new Size(50, 0); s.cornerRadius = 5
    s.borderWidth = 1; s.borderColor = Color.red(); s.setPadding(2, 2, 2, 2)
    s.addText("innen")
    const d = w.addDate(new Date(5000)); d.applyTimerStyle()
    Script.setWidget(w)
  `);
  const tree = r.widget;
  eq([tree.type, tree.version, tree.refreshAfter, tree.spacing, tree.url], ['widget', 1, 1000, 5, 'https://example.com']);
  eq(tree.padding, { top: 1, leading: 2, bottom: 3, trailing: 4 });
  eq(tree.backgroundColor, { light: { hex: 'FFFFFF', alpha: 1 }, dark: { hex: '000000', alpha: 1 } });
  eq(tree.children.map((c) => c.type), ['text', 'spacer', 'spacer', 'stack', 'date']);
  const t = tree.children[0];
  eq(t, {
    type: 'text', text: 'Hallo', textColor: { hex: 'FF0000', alpha: 0.5 },
    font: { name: 'system', size: 20, weight: 'bold', design: 'rounded' }, textOpacity: 1, lineLimit: 2,
    minimumScaleFactor: 0.5, align: 'center', url: null, shadow: { color: { hex: '000000', alpha: 1 }, radius: 4, x: 0, y: 1 },
  });
  eq([tree.children[1].length, tree.children[2].length], [null, 8]);
  const s = tree.children[3];
  eq([s.layout, s.align, s.size, s.cornerRadius, s.borderWidth, s.padding.top], ['vertical', 'center', { width: 50, height: 0 }, 5, 1, 2]);
  eq(s.children[0].text, 'innen');
  eq([tree.children[4].date, tree.children[4].style], [5000, 'timer']);
});

test('ListWidget: ohne setPadding Standard (null), Stack-Standard horizontal/oben', async () => {
  const { r } = await run(`const w = new ListWidget(); w.addStack(); Script.setWidget(w)`);
  eq(r.widget.padding, null);
  eq([r.widget.children[0].layout, r.widget.children[0].align], ['horizontal', 'top']);
});

test('ohne Script.setWidget kein Widget im Ergebnis', async () => {
  const { r } = await run(`new ListWidget().addText("x")`);
  eq(r.widget, null);
});

test('LinearGradient und Hintergrundbild', async () => {
  const png = fakePNG(4, 2);
  const { r } = await run(`
    const g = new LinearGradient()
    g.colors = [new Color("#000000"), new Color("#ffffff")]
    g.locations = [0, 1]
    const w = new ListWidget()
    w.backgroundGradient = g
    w.backgroundImage = Image.fromFile("/icloud/b.png")
    Script.setWidget(w)
  `, { files: { '/icloud/b.png': png } });
  eq(r.widget.backgroundGradient, {
    colors: [{ hex: '000000', alpha: 1 }, { hex: 'FFFFFF', alpha: 1 }], locations: [0, 1],
    startPoint: { x: 0.5, y: 0 }, endPoint: { x: 0.5, y: 1 },
  });
  eq(r.widget.backgroundImage, { data: base64Encode(png), width: 4, height: 2 });
});

test('WidgetImage: Größe, Ecken, Tönung, Modus, Ausrichtung', async () => {
  const { r } = await run(`
    const w = new ListWidget()
    const i = w.addImage(Image.fromFile("/icloud/a.png"))
    i.imageSize = new Size(22, 22); i.cornerRadius = 5; i.tintColor = Color.blue()
    i.applyFillingContentMode(); i.rightAlignImage(); i.imageOpacity = 0.5
    Script.setWidget(w)
  `, { files: { '/icloud/a.png': fakePNG(8, 8) } });
  const i = r.widget.children[0];
  eq([i.imageSize, i.cornerRadius, i.tintColor, i.contentMode, i.align, i.imageOpacity, i.resizable],
    [{ width: 22, height: 22 }, 5, { hex: '0000FF', alpha: 1 }, 'fill', 'right', 0.5, true]);
  eq([i.image.width, i.image.height], [8, 8]);
});

test('present…(): Vorschau über widget.present mit Familie und Baum', async () => {
  const { host, logs: l } = await run(`
    const w = new ListWidget(); w.addText("x")
    await w.presentSmall(); await w.presentMedium(); await w.presentLarge(); await w.presentExtraLarge()
    await w.presentAccessoryCircular(); await w.presentAccessoryRectangular(); await w.presentAccessoryInline()
    console.log("fertig")
  `);
  eq(l, ['fertig']);
  eq(host.state.widgets.map((x) => x.family), ['small', 'medium', 'large', 'extraLarge', 'accessoryCircular', 'accessoryRectangular', 'accessoryInline']);
  eq(host.state.widgets[0].tree.children[0].text, 'x');
});

test('present…() ohne Fenster → UnsupportedError', async () => {
  const { logs: l } = await run(`try { await new ListWidget().presentMedium() } catch (e) { console.log(e.name, e.feature) }`, { capabilities: ['fs', 'images'] });
  eq(l, ['UnsupportedError widget.present']);
});

test('DrawContext: Befehle, Pfad, Bild, Text; getImage in Pixeln mit Bildschirm-Maßstab', async () => {
  const { host, logs: l } = await run(`
    const ctx = new DrawContext()
    ctx.size = new Size(100, 50)
    ctx.opaque = false
    ctx.setFillColor(new Color("#ff0000"))
    ctx.fillRect(new Rect(0, 0, 10, 10))
    ctx.fillEllipse(new Rect(1, 2, 3, 4))
    ctx.setStrokeColor(Color.blue()); ctx.setLineWidth(2)
    ctx.strokeRect(new Rect(5, 5, 5, 5))
    const p = new Path()
    p.move(new Point(0, 0)); p.addLine(new Point(10, 0)); p.addQuadCurve(new Point(10, 10), new Point(15, 5))
    p.addRoundedRect(new Rect(0, 0, 4, 10), 1.5, 1.5); p.closeSubpath()
    ctx.addPath(p); ctx.fillPath()
    ctx.fillPath() // Pfad ist verbraucht → kein Befehl
    ctx.drawImageInRect(Image.fromFile("/icloud/a.png"), new Rect(0, 0, 100, 50))
    ctx.setFont(Font.boldSystemFont(12)); ctx.setTextColor(Color.white()); ctx.setTextAlignedCenter()
    ctx.drawTextInRect("Hi", new Rect(0, 0, 100, 20))
    ctx.drawText("P", new Point(3, 4))
    const img = ctx.getImage()
    console.log(img.size.width, img.size.height, Data.fromPNG(img).getBytes().length > 0)
  `, { files: { '/icloud/a.png': fakePNG(4, 4) } });
  eq(l, ['100 50 true']);
  const d = host.state.drawings[0];
  eq([d.width, d.height, d.scale, d.opaque], [100, 50, 2, false]);
  eq(d.ops.map((o) => o.op), ['fill', 'fill', 'stroke', 'fill', 'image', 'text', 'text']);
  eq(d.ops[0], { op: 'fill', path: [['R', 0, 0, 10, 10]], color: { hex: 'FF0000', alpha: 1 } });
  eq(d.ops[2], { op: 'stroke', path: [['R', 5, 5, 5, 5]], color: { hex: '0000FF', alpha: 1 }, lineWidth: 2 });
  eq(d.ops[3].path, [['M', 0, 0], ['L', 10, 0], ['Q', 15, 5, 10, 10], ['RR', 0, 0, 4, 10, 1.5, 1.5], ['Z']]);
  eq(d.ops[5], { op: 'text', text: 'Hi', font: { name: 'system', size: 12, weight: 'bold', design: 'default' }, color: { hex: 'FFFFFF', alpha: 1 }, align: 'center', rect: { x: 0, y: 0, width: 100, height: 20 }, point: null });
  eq(d.ops[6].point, { x: 3, y: 4 });
});

test('DrawContext: respectScreenScale = false zeichnet 1:1, Bild lässt sich weiterverwenden', async () => {
  const { host, logs: l } = await run(`
    const a = new DrawContext(); a.size = new Size(30, 20); a.respectScreenScale = false
    const img = a.getImage()
    const b = new DrawContext(); b.size = new Size(10, 10)
    b.drawImageAtPoint(img, new Point(1, 1))
    const w = new ListWidget(); w.addImage(b.getImage()); Script.setWidget(w)
    console.log(img.size.width, img.size.height)
  `);
  eq(l, ['30 20']);
  eq(host.state.drawings[0].scale, 1);
  eq(host.state.drawings[1].ops[0].rect, { x: 1, y: 1, width: 30, height: 20 });
});

test('SFSymbol: Bild mit Symbol-Angabe, Schrift und Gewicht; unbekannt → null', async () => {
  const { r, logs: l } = await run(`
    const s = SFSymbol.named("star.fill"); s.applyFont(Font.systemFont(20)); s.applyBoldWeight()
    const img = s.image
    console.log(img.size.width > 0, SFSymbol.named("gibt.es.nicht").image)
    const w = new ListWidget(); w.addImage(img); Script.setWidget(w)
  `, { missingSymbols: ['gibt.es.nicht'] });
  eq(l, ['true null']);
  eq(r.widget.children[0].image.symbol, { name: 'star.fill', size: 20, weight: 'bold' });
  eq(r.widget.children[0].image.scale, 2);
});

test('Widget-Klassen sind keine Platzhalter mehr', async () => {
  const { logs: l } = await run(`console.log([ListWidget, WidgetStack, WidgetText, WidgetDate, WidgetImage, WidgetSpacer, DrawContext, LinearGradient, Path, SFSymbol].map((c) => typeof c).join())`);
  eq(l, [Array(10).fill('function').join()]);
});

test('HTML-Renderer: Größe, Polsterung, Farben hell/dunkel, Text, Abstände, Bild', async () => {
  const { r } = await run(`
    const w = new ListWidget()
    w.backgroundColor = Color.dynamic(new Color("#ffffff"), new Color("#1c1c1e"))
    w.setPadding(10, 12, 10, 12)
    const t = w.addText("<Hallo>"); t.textColor = Color.dynamic(Color.black(), Color.white()); t.lineLimit = 1
    w.addSpacer()
    const s = w.addStack(); s.addText("a"); s.addSpacer(4); s.addImage(Image.fromFile("/icloud/a.png")).imageSize = new Size(10, 10)
    Script.setWidget(w)
  `, { files: { '/icloud/a.png': fakePNG(2, 2) } });
  const light = renderWidgetHTML(r.widget, { family: 'small', document: false });
  const dark = renderWidgetHTML(r.widget, { family: 'small', dark: true });
  ok(light.includes('width: 170px; height: 170px'), 'Größe small');
  ok(light.includes('padding: 10px 12px 10px 12px'), 'Polsterung');
  ok(light.includes('background-color: rgba(255, 255, 255, 1)'), 'Hintergrund hell');
  ok(dark.includes('background-color: rgba(28, 28, 30, 1)'), 'Hintergrund dunkel');
  ok(dark.startsWith('<!DOCTYPE html>'), 'ganze Seite');
  ok(light.includes('&lt;Hallo&gt;'), 'Text maskiert');
  ok(light.includes('-webkit-line-clamp: 1'), 'Zeilenbegrenzung');
  ok(light.includes('flex: 1 1 0; min-height: 8px'), 'flexibler Abstand');
  ok(light.includes('flex: 0 0 4px; width: 4px'), 'fester Abstand im Stack');
  ok(light.includes('<img src="data:image/png;base64,'), 'Bild');
});

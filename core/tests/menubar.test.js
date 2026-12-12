// Menüleiste (Abrundung 8): ScriptX.setMenuBar und Ersatz aus dem Widget.
import { test, eq, ok, throws } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';
import { normalizeMenuBar, menuBarFromWidget } from '../src/menubar.js';
import { createMockHost } from '../../hosts/test/mock-host.js';

const setup = () => createBridge(createMockHost().transport);

test('Menüleiste: ScriptX.setMenuBar mit Text, Symbol, Untermenü und Aktion', async () => {
  const r = await runScript(`
    ScriptX.setMenuBar({ title: "21°", symbol: "sun.max", refreshAfter: new Date(60000),
      items: ["Berlin", "-", { title: "Neu", action: "neu", symbol: "plus" },
              { title: "Mehr", items: [{ title: "Web", url: "https://example.com", checked: true }] }] })
    console.log(config.runsInMenuBar, args.menuBarAction)`, { bridge: setup(), config: { runsInMenuBar: true }, args: { menuBarAction: 'neu' } });
  ok(r.ok, r.error && r.error.message);
  eq(r.menuBar, {
    title: '21°', symbol: 'sun.max',
    items: [{ title: 'Berlin' }, { separator: true }, { title: 'Neu', symbol: 'plus', action: 'neu' },
      { title: 'Mehr', items: [{ title: 'Web', url: 'https://example.com', checked: true }] }],
    refreshAfter: 60000,
  });
});

test('Menüleiste: nur Text; falsche Angaben werfen', () => {
  eq(normalizeMenuBar('42 kcal'), { title: '42 kcal', symbol: null, items: [], refreshAfter: null });
  eq(normalizeMenuBar(null), null);
  throws(() => normalizeMenuBar({ items: 'x' }));
  throws(() => normalizeMenuBar({ refreshAfter: 'morgen' }));
  let deep = { title: 'x' };
  for (let i = 0; i < 6; i++) deep = { title: 'x', items: [deep] };
  throws(() => normalizeMenuBar({ items: [deep] }));
});

test('Menüleiste: ohne setMenuBar wird das Widget zum Eintrag', async () => {
  const src = `
    const w = new ListWidget()
    w.addText("1.234 kcal")
    const s = w.addStack(); s.addText("Ziel 2.000"); s.addText("  ")
    w.addDate(new Date(5000)).url = "https://example.com"
    w.refreshAfterDate = new Date(90000)
    Script.setWidget(w)`;
  const inBar = await runScript(src, { bridge: setup(), config: { runsInMenuBar: true } });
  ok(inBar.ok, inBar.error && inBar.error.message);
  eq(inBar.menuBar, { title: '1.234 kcal', symbol: null,
    items: [{ title: 'Ziel 2.000' }, { title: '', date: 5000, style: 'date', url: 'https://example.com' }], refreshAfter: 90000 });
  const normal = await runScript(src, { bridge: setup() });
  eq(normal.menuBar, null);
  eq(menuBarFromWidget(null), null);
});

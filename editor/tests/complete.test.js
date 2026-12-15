// Autovervollständigung: Vorschläge, und ob die API-Liste zum Kern passt. Läuft mit den Kern-Tests.
import { test, eq, ok, readText } from '../../core/tests/harness.js';
import { createBridge } from '../../core/src/bridge.js';
import { runScript } from '../../core/src/runtime.js';
import { createMockHost } from '../../hosts/test/mock-host.js';
import { SCRIPTABLE_APIS } from '../../core/src/stubs.js';
import { API_TYPES, completionsAt, typeAt } from '../src/complete.js';

/** Vorschläge an der Stelle ‸. */
function labels(src, explicit = false) {
  const pos = src.indexOf('‸');
  const r = completionsAt(src.replace('‸', ''), pos, explicit);
  return r ? r.options.map((o) => o.label) : null;
}
const has = (src, ...names) => {
  const l = labels(src) || [];
  for (const n of names) ok(l.includes(n), `${src}: „${n}“ fehlt in ${l.slice(0, 12)}`);
};
const hasNot = (src, ...names) => {
  const l = labels(src) || [];
  for (const n of names) ok(!l.includes(n), `${src}: „${n}“ gehört nicht dazu`);
};
const type = (src) => typeAt(src, src.length);

test('Vorschläge: Klassen, new, statisch und am Objekt', () => {
  has('Li‸', 'ListWidget', 'importModule', 'config');
  has('new Li‸', 'ListWidget', 'Request');
  hasNot('new Li‸', 'Device', 'Keychain', 'FileManager', 'importModule');
  has('Alert.‸'); // keine statischen Mitglieder
  has('FileManager.‸', 'iCloud', 'local');
  hasNot('FileManager.‸', 'readString');
  has('Device.is‸', 'isPad');
  has('config.‸', 'runsInWidget');
  has('const w = new ListWidget()\nw.‸', 'addText', 'presentSmall');
  hasNot('const w = new ListWidget()\nw.‸', 'loadJSON');
  eq(labels('1.‸'), null);
  eq(labels('‸'), null);
  ok(labels('‸', true).length > 30);
});

test('Vorschläge: Rückgabetypen, await, Ketten, Schleifen, eigene Funktionen', () => {
  eq(type('let fm = FileManager.iCloud()\nfm'), 'FileManager');
  eq(type('const w = new ListWidget()\nconst s = w.addStack()\nconst t = s.addText("a (b")\nt'), 'WidgetText');
  eq(type('const img = await new Request("x").loadImage()\nimg'), 'Image');
  eq(type('const d = (await new Request("x").load())\nd'), 'Data');
  eq(type('Font.boldSystemFont(12)'), 'Font');
  eq(type('for (const n of await Notification.allPending()) {\n n'), 'Notification');
  eq(type('FileManager.local().listContents(p)[0]'), 'string');
  eq(type('async function make(x) {\n const w = new ListWidget()\n if (x) { w.addText("") }\n return w\n}\nconst v = await make(1)\nv'), 'ListWidget');
  eq(type('let a = new Alert()\na = new Request("x")\na'), 'Request');
  eq(type('const r = new Request(url)\n  .loadString()\nr'), 'string');
  eq(type('const l = [new Color("#fff"), Color.red()]\nl[0]'), 'Color');
  eq(type('unbekannt'), null);
  eq(type('let a = b\nlet b = a\na'), null);
  has('"abc".‸', 'split');
  has('Math.‸', 'round');
  has('function f(w) {\n w.add‸', 'addText', 'addRow'); // Typ unbekannt → alles
});

test('Vorschläge: Einfügeform und Beschreibung', () => {
  const src = 'new Alert().';
  const o = Object.fromEntries(completionsAt(src, src.length).options.map((x) => [x.label, x]));
  eq([o.addAction.call, o.presentAlert.call, o.title.call], ['params', 'empty', null]);
  eq(o.presentAlert.detail, '() → Promise<number>');
});

test('API-Liste der Autovervollständigung passt zum Kern', async () => {
  const host = createMockHost();
  const target = {};
  const r = await runScript('', { bridge: createBridge(host.transport), name: 'T', target });
  ok(r.ok, 'Lauf fehlgeschlagen');
  const problems = [];
  // Interne Felder von Font – in Scriptable gibt es sie nicht.
  const internal = new Set(['Font#size', 'Font#weight', 'Font#design', 'Font#italic', 'Font#textStyle']);
  const visible = (n) => /^[a-z]/.test(n);
  const skip = new Set(['constructor', 'toJSON', 'prototype', 'length', 'name']);
  for (const [name, t] of API_TYPES) {
    if (t.kind === 'hidden') continue;
    if (!(name in target)) { if (!['console', 'module', 'args', 'config'].includes(name)) problems.push(`${name}: nicht im Kern`); continue; }
    const value = target[name];
    const own = new Set(t.members.filter((m) => m.static).map((m) => m.name));
    const core = new Set(Object.getOwnPropertyNames(value).filter((n) => visible(n) && (t.kind === 'object' || !skip.has(n))));
    for (const n of core) if (!own.has(n)) problems.push(`${name}.${n} fehlt in der Liste`);
    for (const n of own) if (!core.has(n)) problems.push(`${name}.${n} gibt es im Kern nicht`);
    if (t.kind === 'object') continue;
    // Mitglieder am Objekt: Prototyp-Kette und Felder nach dem Anlegen
    const inst = new Set(t.members.filter((m) => !m.static).map((m) => m.name));
    const found = new Set();
    let sample = null;
    try { sample = new value(''); } catch { /* ohne Konstruktor */ }
    if (sample) Object.getOwnPropertyNames(sample).forEach((n) => found.add(n));
    for (let p = value.prototype; p && p !== Object.prototype; p = Object.getPrototypeOf(p)) Object.getOwnPropertyNames(p).forEach((n) => found.add(n));
    for (const n of found) if (visible(n) && !(skip.has(n) && !inst.has(n)) && !inst.has(n) && !internal.has(`${name}#${n}`)) problems.push(`${name}#${n} fehlt in der Liste`);
    for (const n of inst) if (!found.has(n)) problems.push(`${name}#${n} gibt es im Kern nicht`);
  }
  for (const n of Object.keys(target)) {
    if (typeof target[n] === 'function' && /^[A-Z]/.test(n) && !API_TYPES.has(n) && SCRIPTABLE_APIS[n] !== null) problems.push(`${n} fehlt in der Liste`);
  }
  eq(problems, []);
});

test('TypeScript-Typen: types/scriptable.d.ts ist aktuell (sonst tools/build-types.sh)', async () => {
  const { buildDts, JSCONFIG } = await import('../src/dts.js');
  const dts = buildDts();
  eq((await readText('types/scriptable.d.ts')).trim(), dts.trim());
  eq((await readText('types/jsconfig.json')).trim(), JSCONFIG.trim());
  ok(dts.includes('declare class ListWidget {'));
  ok(dts.includes('  static fromFile(filePath?: string): Image;'));
  ok(dts.includes('  setMenuBar(menu?: any): void;'));
  ok(dts.includes('declare function importModule(name?: string): any;'));
  ok(/declare function btoa\(.*\): string;/.test(dts) && /declare function atob\(.*\): string;/.test(dts));
});

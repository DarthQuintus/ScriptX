// Scripts in der Menüleiste (nur ScriptX, Abrundung 8): Das Script setzt Text und Menü mit ScriptX.setMenuBar(…)
// oder – ohne Zusatz für den Mac – ein Widget; dann wird aus dessen Texten der Menüleisten-Eintrag (erster Text oben, der Rest im Menü).
// Format des Ergebnisses: docs/host-api.md, Abschnitt „Menüleiste“.
import { msg } from './messages.js';

const MAX_ITEMS = 200;
const MAX_DEPTH = 4;

const asText = (v) => (v === undefined || v === null ? '' : String(v));

function menuDate(value, where) {
  if (value === undefined || value === null) return null;
  const ms = value instanceof Date ? value.getTime() : typeof value === 'number' ? value : NaN;
  if (Number.isNaN(ms)) throw new TypeError(msg('{0}: refreshAfter muss ein Datum sein.', where));
  return ms;
}

function menuItem(item, depth, count) {
  if (++count.n > MAX_ITEMS) throw new TypeError(msg('ScriptX.setMenuBar: höchstens {0} Einträge.', MAX_ITEMS));
  if (item === '-' || item === null) return { separator: true };
  if (typeof item !== 'object') return { title: asText(item) };
  if (item.separator) return { separator: true };
  const out = { title: asText(item.title) };
  if (item.symbol) out.symbol = String(item.symbol);
  if (item.action !== undefined && item.action !== null) out.action = String(item.action);
  if (item.url) out.url = String(item.url);
  if (item.checked) out.checked = true;
  if (item.disabled) out.disabled = true;
  if (Array.isArray(item.items)) {
    if (depth >= MAX_DEPTH) throw new TypeError(msg('ScriptX.setMenuBar: Untermenüs höchstens {0} Ebenen tief.', MAX_DEPTH));
    out.items = item.items.map((i) => menuItem(i, depth + 1, count));
  }
  return out;
}

/** Prüft und vereinfacht, was das Script an ScriptX.setMenuBar übergibt (Text oder {title, symbol, items, refreshAfter}). */
export function normalizeMenuBar(value) {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'object') return { title: asText(value), symbol: null, items: [], refreshAfter: null };
  if (value.items !== undefined && !Array.isArray(value.items)) throw new TypeError(msg('ScriptX.setMenuBar: items muss ein Array sein.'));
  const count = { n: 0 };
  return {
    title: asText(value.title),
    symbol: value.symbol ? String(value.symbol) : null,
    items: (value.items || []).map((i) => menuItem(i, 1, count)),
    refreshAfter: menuDate(value.refreshAfter, 'ScriptX.setMenuBar'),
  };
}

function widgetTexts(node, out) {
  if (!node || typeof node !== 'object') return out;
  if (node.type === 'text' && asText(node.text).trim()) out.push({ text: asText(node.text).trim(), url: node.url || null });
  if (node.type === 'date' && typeof node.date === 'number') out.push({ date: node.date, style: node.style, url: node.url || null });
  for (const c of node.children || []) widgetTexts(c, out);
  return out;
}

/** Menüleisten-Eintrag aus einem Widget-Baum (docs/widget-tree.md): erster Text oben, alle weiteren als Menüeinträge. */
export function menuBarFromWidget(tree) {
  if (!tree || tree.type !== 'widget') return null;
  const texts = widgetTexts(tree, []);
  const entry = (t) => (t.text !== undefined ? { title: t.text } : { title: '', date: t.date, style: t.style || 'date' });
  const items = texts.slice(1).map((t) => ({ ...entry(t), ...(t.url ? { url: t.url } : {}) }));
  const first = texts[0];
  return {
    title: first ? (first.text ?? '') : '',
    ...(first && first.date !== undefined ? { date: first.date, style: first.style || 'date' } : {}),
    symbol: null,
    items,
    refreshAfter: tree.refreshAfter ?? null,
  };
}

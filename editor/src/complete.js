// Autovervollständigung der Scriptable-API – reines JS ohne CodeMirror, damit die Tests in jsc laufen.
// Typen werden nur so weit erraten, wie es ohne echten Parser geht: new X(), feste Rückgabetypen, Zuweisungen, for…of,
// Rückgabe eigener Funktionen. Unbekanntes Objekt → alle Mitglieder aller Klassen.
import { API_TEXT, GLOBAL_FUNCTIONS } from './scriptable-api.js';

function parseApi(text) {
  const types = new Map();
  let cur = null;
  for (const line of text.split('\n')) {
    if (!line.trim()) continue;
    let m = /^(class|object|hidden) (\w+)(\(([^)]*)\))?$/.exec(line);
    if (m) {
      cur = { name: m[2], kind: m[1], params: m[3] ? m[4] : null, members: [] };
      types.set(cur.name, cur);
      continue;
    }
    m = /^ {2}(static )?(\w+)(\(([^)]*)\))?(?:: (.+))?$/.exec(line);
    if (!m || !cur) throw new Error('API-Zeile nicht lesbar: ' + line);
    cur.members.push({ name: m[2], static: !!m[1] || cur.kind === 'object', params: m[3] ? m[4] : null, type: m[5] || null });
  }
  return types;
}

export const API_TYPES = parseApi(API_TEXT);

const JS_STATIC = ['Math', 'JSON', 'Object', 'Array', 'Number', 'String', 'Date', 'Promise', 'Reflect', 'Symbol'];
const JS_PROTOTYPES = { string: String.prototype, number: Number.prototype, Date: Date.prototype, array: Array.prototype };
const MAX_DEPTH = 8;
const unwrap = (t) => {
  if (!t || t === 'void') return null;
  const m = /^Promise<(.+)>$/.exec(t);
  return m ? unwrap(m[1]) : t;
};
const elementOf = (t) => (t && t.endsWith('[]') ? t.slice(0, -2) : null);

function reflected(obj) {
  return Object.getOwnPropertyNames(obj)
    .filter((n) => /^[a-zA-Z]\w*$/.test(n) && n !== 'constructor' && n !== 'arguments' && n !== 'caller')
    .map((name) => {
      const d = Object.getOwnPropertyDescriptor(obj, name);
      return { name, params: d && typeof d.value === 'function' ? '…' : null, type: null };
    });
}

/** Mitglieder eines Typs; `static:X` für die Klasse selbst. */
export function membersOf(type) {
  if (!type) return [];
  if (type.startsWith('static:')) {
    const name = type.slice(7);
    const api = API_TYPES.get(name);
    if (api) return api.members.filter((m) => m.static);
    return JS_STATIC.includes(name) ? reflected(globalThis[name]) : [];
  }
  const proto = JS_PROTOTYPES[type.endsWith('[]') ? 'array' : type];
  if (proto) return reflected(proto);
  const api = API_TYPES.get(type);
  return api ? api.members.filter((m) => !m.static) : [];
}

const OPEN = { ')': '(', ']': '[', '}': '{' };
const CLOSE = { '(': ')', '[': ']', '{': '}' };

/** Position der öffnenden Klammer zu der schließenden an `end` (rückwärts, Zeichenketten werden übersprungen), sonst -1. */
function matchBack(s, end) {
  const stack = [];
  for (let i = end; i >= 0; i--) {
    const c = s[i];
    if (c === '"' || c === "'" || c === '`') {
      const j = s.lastIndexOf(c, i - 1);
      if (j < 0) return -1;
      i = j;
    } else if (OPEN[c]) stack.push(OPEN[c]);
    else if (CLOSE[c]) {
      if (stack.pop() !== c) return -1;
      if (!stack.length) return i;
    }
  }
  return -1;
}

/** Ende eines Ausdrucks ab `start`: bis ; , schließender Klammer oder Zeilenende auf oberster Ebene. */
function expressionEnd(s, start) {
  let depth = 0;
  for (let i = start; i < s.length; i++) {
    const c = s[i];
    if (c === '"' || c === "'" || c === '`') {
      let j = i + 1;
      while (j < s.length && s[j] !== c) j += s[j] === '\\' ? 2 : 1;
      i = j;
    } else if (c === '/' && s[i + 1] === '/') {
      if (!depth) return i;
      while (i < s.length && s[i] !== '\n') i++;
    } else if (CLOSE[c]) depth++;
    else if (OPEN[c]) { if (--depth < 0) return i; }
    else if (!depth && (c === ';' || c === ',')) return i;
    else if (!depth && c === '\n' && s.slice(start, i).trim() && !/^\s*\??\./.test(s.slice(i, i + 200))) return i;
  }
  return s.length;
}

/** Typ des Ausdrucks, der in `doc` an Position `end` endet; null = unbekannt. */
export function typeAt(doc, end, depth = 0) {
  if (depth > MAX_DEPTH) return null;
  const s = doc;
  let i = end;
  const steps = []; // von rechts nach links: {name, call, index}
  for (;;) {
    while (i > 0 && /\s/.test(s[i - 1])) i--;
    let call = false, index = 0;
    for (;;) {
      const c = s[i - 1];
      if (c === ')' && !call) {
        const open = matchBack(s, i - 1);
        if (open < 0) return null;
        const before = /([\w$]+)\s*$/.exec(s.slice(Math.max(0, open - 60), open));
        if (!before || /^(return|await|if|while|for|of|in|typeof)$/.test(before[1])) {
          // Klammer-Ausdruck: (await x()).…
          return applySteps(typeAt(s, i - 1, depth + 1), index, steps);
        }
        call = true;
        i = open;
        while (i > 0 && /\s/.test(s[i - 1])) i--;
      } else if (c === ']' && !call) {
        const open = matchBack(s, i - 1);
        if (open < 0) return null;
        const prev = s.slice(0, open).trimEnd();
        if (!/[\w$)\]]$/.test(prev) || /\b(return|of|in|await)$/.test(prev)) {
          const first = typeAt(s, i - 1, depth + 1); // Array-Literal: Typ des letzten Elements
          return applySteps((first && !first.startsWith('static:') ? first : 'object') + '[]', index, steps);
        }
        index++;
        i = open;
      } else break;
    }
    const c = s[i - 1];
    if (c === '"' || c === "'" || c === '`') return applySteps('string', index, steps);
    const m = /[\w$]+$/.exec(s.slice(Math.max(0, i - 80), i));
    if (!m) return null;
    i -= m[0].length;
    if (/^\d/.test(m[0])) return applySteps('number', index, steps);
    const before = s.slice(Math.max(0, i - 40), i);
    const dot = /\??\.\s*$/.exec(before);
    if (dot && !/\.\.\.\s*$/.test(before)) {
      steps.push({ name: m[0], call, index });
      i -= dot[0].length;
      continue;
    }
    let type;
    if (/\bnew\s+$/.test(before)) type = m[0];
    else if (API_TYPES.has(m[0]) && API_TYPES.get(m[0]).kind !== 'hidden' && !call) type = 'static:' + m[0];
    else if (JS_STATIC.includes(m[0])) type = call ? null : 'static:' + m[0];
    else type = call ? typeOfFunction(s, m[0], depth + 1) : typeOfVariable(s, m[0], i, depth + 1);
    return applySteps(type, index, steps);
  }
}

function applySteps(type, index, steps) {
  let t = unwrap(type);
  for (let k = 0; k < index; k++) t = elementOf(t);
  for (const st of steps.slice().reverse()) {
    const m = membersOf(t).find((x) => x.name === st.name);
    t = m && (m.params !== null) === st.call ? unwrap(m.type) : null;
    for (let k = 0; k < st.index; k++) t = elementOf(t);
  }
  return t;
}

const esc = (n) => n.replace(/\$/g, '\\$');

/** Letzte Zuweisung vor `pos`, sonst die erste danach. */
function typeOfVariable(doc, name, pos, depth) {
  const re = new RegExp(`(^|[^.\\w$])${esc(name)}\\s*=(?![=>])|\\b(?:const|let|var)\\s+${esc(name)}\\s+of\\b`, 'gm');
  const hits = [];
  for (let m; (m = re.exec(doc));) hits.push({ at: m.index, end: re.lastIndex, loop: m[0].endsWith('of') });
  const before = hits.filter((h) => h.end <= pos).reverse();
  for (const h of [...before, ...hits.filter((x) => x.end > pos)]) {
    const end = expressionEnd(doc, h.end);
    if (pos > h.end && pos <= end) continue; // die Zuweisung, in der gerade getippt wird
    const t = typeAt(doc, end, depth);
    if (t) return h.loop ? elementOf(t) : t;
  }
  return null;
}

/** Rückgabetyp einer eigenen Funktion: letztes „return …“ im Rumpf. */
function typeOfFunction(doc, name, depth) {
  const m = new RegExp(`\\bfunction\\s+${esc(name)}\\s*\\(`).exec(doc);
  if (!m) return null;
  let i = doc.indexOf('{', m.index), level = 0, end = -1;
  if (i < 0) return null;
  const start = i;
  for (; i < doc.length; i++) {
    if (doc[i] === '{') level++;
    else if (doc[i] === '}' && --level === 0) { end = i; break; }
  }
  if (end < 0) return null;
  const at = doc.slice(start, end).lastIndexOf('return ');
  if (at < 0) return null;
  const from = start + at + 7;
  return typeAt(doc, expressionEnd(doc, from), depth);
}

let allMembers = null;
/** Mitglieder aller Klassen – für Objekte, deren Typ unbekannt ist. */
function anyMembers() {
  if (allMembers) return allMembers;
  const map = new Map();
  for (const t of API_TYPES.values()) {
    if (t.kind === 'object') continue;
    for (const m of t.members) {
      if (m.static) continue;
      const e = map.get(m.name);
      if (e) e.from.push(t.name);
      else map.set(m.name, { ...m, from: [t.name] });
    }
  }
  return (allMembers = [...map.values()]);
}

function memberOption(m) {
  const info = m.from ? m.from.slice(0, 3).join(', ') + (m.from.length > 3 ? ' …' : '') : m.type || '';
  return {
    label: m.name,
    type: m.params !== null ? 'method' : 'property',
    detail: (m.params !== null ? `(${m.params})` : '') + (info ? (m.params !== null ? ' → ' : '') + info : ''),
    call: m.params === null ? null : m.params === '' ? 'empty' : 'params',
  };
}

/**
 * Vorschläge an Position `pos` in `doc`.
 * @returns {{from: number, options: {label, type, detail, call: 'params'|'empty'|null, boost?: number}[]} | null}
 *   call: 'params' → mit () und Cursor dazwischen einfügen, 'empty' → mit () dahinter.
 */
export function completionsAt(doc, pos, explicit = false) {
  const head = doc.slice(Math.max(0, pos - 100), pos);
  const word = /[\w$]*$/.exec(head)[0];
  const from = pos - word.length;
  if (/^\d/.test(word)) return null;
  const before = head.slice(0, head.length - word.length);
  const dot = /\??\.\s*$/.exec(before);
  if (dot) {
    if (/(\.\.|(^|[^\w$])\d+)\.$/.test(before)) return null; // Spread oder Zahl
    const type = typeAt(doc, from - dot[0].length);
    const known = membersOf(type);
    if (type) return known.length ? { from, options: known.map(memberOption) } : null;
    return { from, options: anyMembers().map(memberOption) };
  }
  if (!word && !explicit) return null;
  const afterNew = /\bnew\s+$/.test(before);
  const options = [];
  for (const t of API_TYPES.values()) {
    if (t.kind === 'hidden' || (afterNew && t.params === null)) continue;
    options.push({
      label: t.name,
      type: t.kind === 'class' ? 'class' : 'namespace',
      detail: afterNew && t.params ? `(${t.params})` : '',
      call: !afterNew ? null : t.params ? 'params' : 'empty',
      boost: 1,
    });
  }
  if (!afterNew) {
    for (const f of GLOBAL_FUNCTIONS) options.push({ label: f.name, type: 'function', detail: `(${f.params})`, call: 'params', boost: 1 });
    for (const n of JS_STATIC) options.push({ label: n, type: 'namespace', detail: '', call: null });
  }
  return { from, options };
}

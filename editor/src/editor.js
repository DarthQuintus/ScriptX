// Editor-Seite von ScriptX (CodeMirror 6, MIT). tools/build-editor.sh bündelt sie mit template.html zu editor/dist/editor.html.
// Der Host bedient window.ScriptXEditor und bekommt Nachrichten: {type: 'ready'} und {type: 'change', path, text}.
import { EditorState, Annotation, Transaction } from '@codemirror/state';
import { EditorView, keymap, lineNumbers, highlightActiveLine, highlightActiveLineGutter, drawSelection, dropCursor, highlightSpecialChars, rectangularSelection } from '@codemirror/view';
import { defaultKeymap, history, historyKeymap, indentWithTab } from '@codemirror/commands';
import { syntaxHighlighting, HighlightStyle, bracketMatching, indentOnInput, indentUnit, foldGutter, foldKeymap, syntaxTree } from '@codemirror/language';
import { javascript, javascriptLanguage } from '@codemirror/lang-javascript';
import { search, searchKeymap, highlightSelectionMatches } from '@codemirror/search';
import { autocompletion, closeBrackets, closeBracketsKeymap, completionKeymap, startCompletion } from '@codemirror/autocomplete';
import { lintGutter, setDiagnostics } from '@codemirror/lint';
import { tags as t } from '@lezer/highlight';
import { completionsAt } from './complete.js';

function post(message) {
  const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.scriptx;
  if (handler) handler.postMessage(message);
  else (window.parent || window).postMessage({ scriptx: message }, '*'); // z. B. Linux-Hülle
}

// ---------- Autovervollständigung ----------

/** Fügt name() ein – mit dem Cursor zwischen den Klammern, wenn es Parameter gibt. Steht schon eine Klammer da, nur den Namen. */
function applyCall(option) {
  return (view, completion, from, to) => {
    const bare = view.state.sliceDoc(to, to + 1) === '(';
    const text = option.label + (bare ? '' : '()');
    const anchor = from + text.length - (!bare && option.call === 'params' ? 1 : 0);
    view.dispatch({ changes: { from, to, insert: text }, selection: { anchor }, userEvent: 'input.complete' });
  };
}

function scriptableCompletions(context) {
  for (let n = syntaxTree(context.state).resolveInner(context.pos, -1); n; n = n.parent) {
    if (n.name === 'Interpolation') break;
    if (['String', 'TemplateString', 'LineComment', 'BlockComment', 'RegExp'].includes(n.name)) return null;
  }
  const r = completionsAt(context.state.doc.toString(), context.pos, context.explicit);
  if (!r) return null;
  return {
    from: r.from,
    options: r.options.map(({ call, ...o }) => (call ? { ...o, apply: applyCall({ label: o.label, call }) } : o)),
    validFor: /^[\w$]*$/,
  };
}

// ---------- Aussehen (Farben in template.html, hell und dunkel) ----------

const highlight = HighlightStyle.define([
  { tag: t.comment, color: 'var(--comment)' },
  { tag: [t.keyword, t.operatorKeyword, t.modifier], color: 'var(--keyword)' },
  { tag: [t.string, t.special(t.string), t.regexp], color: 'var(--string)' },
  { tag: [t.number, t.bool, t.null, t.atom], color: 'var(--number)' },
  { tag: [t.function(t.variableName), t.function(t.propertyName)], color: 'var(--function)' },
  { tag: [t.definition(t.variableName), t.className], color: 'var(--definition)' },
  { tag: t.propertyName, color: 'var(--property)' },
  { tag: t.invalid, color: 'var(--error)' },
]);

const phrases = EditorState.phrases.of({
  Find: 'Suchen', Replace: 'Ersetzen', next: 'weiter', previous: 'zurück', all: 'alle', 'match case': 'Groß/klein',
  regexp: 'Regex', 'by word': 'ganze Wörter', replace: 'ersetzen', 'replace all': 'alle ersetzen', close: 'schließen',
  'current match': 'aktueller Treffer', 'replaced $ matches': '$ Treffer ersetzt', 'replaced match on line $': 'Treffer in Zeile $ ersetzt',
  'on line': 'in Zeile', 'Go to line': 'Gehe zu Zeile', go: 'los', Completions: 'Vorschläge', 'Folded lines': 'Eingeklappte Zeilen',
  'Unfolded lines': 'Ausgeklappte Zeilen', 'folded code': 'eingeklappt', unfold: 'ausklappen', 'Fold line': 'einklappen', 'Unfold line': 'ausklappen',
});

// ---------- Dokumente ----------

/** Änderung kommt vom Host (Datei neu geladen) – nicht zurückmelden. */
const fromHost = Annotation.define();
const host = document.getElementById('editor');
const states = new Map(); // Pfad → {state, scroll} der gerade nicht gezeigten Scripts (mit Rückgängig-Verlauf)
let current = null;
let view = null;

function indentOf(text) {
  if (/^\t/m.test(text)) return '\t';
  const m = /^( {2,8})\S/m.exec(text);
  return m && m[1].length % 4 === 0 && !/^ {2}\S/m.test(text) ? '    ' : '  ';
}

function createState(text) {
  return EditorState.create({
    doc: text,
    extensions: [
      lineNumbers(), highlightActiveLineGutter(), highlightSpecialChars(), history(), foldGutter(), drawSelection(), dropCursor(),
      EditorState.allowMultipleSelections.of(true), EditorState.tabSize.of(4), indentUnit.of(indentOf(text)), indentOnInput(),
      syntaxHighlighting(highlight), bracketMatching(), closeBrackets(), rectangularSelection(), highlightActiveLine(),
      highlightSelectionMatches(), search({ top: true }), lintGutter(), phrases,
      autocompletion({ icons: true }),
      javascript(), javascriptLanguage.data.of({ autocomplete: scriptableCompletions }),
      EditorView.contentAttributes.of({ spellcheck: 'false', autocorrect: 'off', autocapitalize: 'off' }),
      keymap.of([
        { key: 'Alt-Escape', run: startCompletion }, // Strg-Leertaste ist auf dem Mac oft der Tastaturwechsel
        ...closeBracketsKeymap, ...defaultKeymap, ...searchKeymap, ...historyKeymap, ...foldKeymap, ...completionKeymap, indentWithTab,
      ]),
      EditorView.updateListener.of((u) => {
        if (!u.docChanged || u.transactions.some((tr) => tr.annotation(fromHost))) return;
        post({ type: 'change', path: current, text: u.state.doc.toString() });
      }),
    ],
  });
}

function keep() {
  if (view && current !== null) states.set(current, { state: view.state, scroll: view.scrollSnapshot() });
}

/** Tauscht nur den geänderten Teil aus, damit Cursor und Verlauf erhalten bleiben. */
function setText(text) {
  const old = view.state.doc.toString();
  const next = text.replace(/\r\n?/g, '\n');
  if (old === next) return;
  let a = 0;
  const max = Math.min(old.length, next.length);
  while (a < max && old[a] === next[a]) a++;
  let b = 0;
  while (b < max - a && old[old.length - 1 - b] === next[next.length - 1 - b]) b++;
  view.dispatch({
    changes: { from: a, to: old.length - b, insert: next.slice(a, next.length - b) },
    annotations: [fromHost.of(true), Transaction.userEvent.of('input.reload')],
  });
}

window.ScriptXEditor = {
  /** Zeigt ein Script; war es schon offen, mit Verlauf und Cursor. */
  open(path, text) {
    if (current !== path) {
      keep();
      const kept = states.get(path);
      states.delete(path);
      current = path;
      const state = kept ? kept.state : createState(text);
      if (!view) view = new EditorView({ state, parent: host });
      else view.setState(state);
      if (kept) view.dispatch({ effects: kept.scroll });
      else view.scrollDOM.scrollTop = 0;
    }
    setText(text);
  },

  /** Vergisst ein Script (gelöscht oder umbenannt). */
  close(path) {
    states.delete(path);
    if (current === path) current = null;
  },

  /** Markiert eine Fehlerzeile des gezeigten Scripts; line = null entfernt die Markierung. */
  showError(path, line, message) {
    if (!view || current !== path) return;
    const doc = view.state.doc;
    const list = [];
    if (typeof line === 'number' && line >= 1 && line <= doc.lines) {
      const l = doc.line(line);
      list.push({ from: l.from + (l.text.length - l.text.trimStart().length), to: l.to, severity: 'error', message: String(message || 'Fehler') });
    }
    view.dispatch(setDiagnostics(view.state, list));
  },

  /** Springt in eine Zeile des gezeigten Scripts. */
  goToLine(line) {
    if (!view) return;
    const l = view.state.doc.line(Math.min(Math.max(1, line), view.state.doc.lines));
    view.dispatch({ selection: { anchor: l.from }, effects: EditorView.scrollIntoView(l.from, { y: 'center' }) });
    view.focus();
  },

  focus() { if (view) view.focus(); },
  /** Für Tests: Text des gezeigten Scripts. */
  text() { return view ? view.state.doc.toString() : null; },
};

post({ type: 'ready' });

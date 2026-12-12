// TypeScript-Typen (scriptable.d.ts) für VS Code und andere Editoren, erzeugt aus derselben API-Liste wie die Autovervollständigung.
// tools/build-types.sh schreibt das Ergebnis nach types/scriptable.d.ts; ein Test prüft, dass die Datei aktuell ist.
// Parameter haben in der Liste nur Namen: Bekannte Namen bekommen einen Typ, alle anderen `any`; alle sind optional.
import { API_TYPES } from './complete.js';
import { GLOBAL_FUNCTIONS } from './scriptable-api.js';

const PARAM_TYPES = {
  string: ['url', 'title', 'name', 'text', 'key', 'path', 'filePath', 'hex', 'message', 'html', 'javascript', 'baseURL',
    'fileName', 'subject', 'body', 'placeholder', 'identifier', 'symbolName', 'format', 'locale', 'feature', 'provider', 'prompt',
    'string', 'parameter', 'filename', 'containerIdentifier', 'tag', 'pattern', 'base64String'],
  number: ['x', 'y', 'width', 'height', 'size', 'alpha', 'interval', 'length', 'top', 'leading', 'bottom', 'trailing', 'index',
    'radius', 'cornerRadius', 'seconds', 'timeInterval', 'occurrenceCount', 'latitude', 'longitude', 'quality'],
  boolean: ['allowMultiple', 'animated', 'fullscreen', 'isOn', 'destructive', 'showsCheckmark'],
  Date: ['date', 'startDate', 'endDate', 'other'],
  Color: ['color', 'lightColor', 'darkColor'],
  Image: ['image'],
  Font: ['font'],
  Data: ['data'],
  Rect: ['rect'],
  Point: ['point', 'fromPoint', 'toPoint'],
};
// Ausnahmen je Methode, wo der Name allein in die Irre führt.
const PARAM_OVERRIDES = { addPath: { path: 'Path' } };
const PARAM_TYPE = new Map(Object.entries(PARAM_TYPES).flatMap(([t, names]) => names.map((n) => [n, t])));

function tsType(t) {
  if (!t) return 'void';
  const p = /^Promise<(.+)>$/.exec(t);
  if (p) return `Promise<${tsType(p[1])}>`;
  if (t.endsWith('[]')) return `${tsType(t.slice(0, -2))}[]`;
  if (t === 'object') return 'any';
  if (t === 'function') return '(...args: any[]) => any';
  return t;
}

function tsParams(params, method = '') {
  if (!params || !params.trim()) return '';
  const own = PARAM_OVERRIDES[method] || {};
  return params.split(',').map((p) => p.trim()).filter(Boolean)
    .map((p) => `${p}?: ${own[p] || PARAM_TYPE.get(p) || 'any'}`).join(', ');
}

function member(m, isStatic) {
  const prefix = isStatic ? 'static ' : '';
  if (m.params === null) return `  ${prefix}${m.name}: ${tsType(m.type) === 'void' ? 'any' : tsType(m.type)};`;
  return `  ${prefix}${m.name}(${tsParams(m.params, m.name)}): ${m.type ? tsType(m.type) : 'void'};`;
}

/** Text der Datei scriptable.d.ts. */
export function buildDts() {
  const out = [
    '// Typen der Scriptable-API für VS Code & Co. – erzeugt von ScriptX (editor/src/dts.js), nicht von Hand ändern.',
    '// Im Scripts-Ordner zusammen mit jsconfig.json ablegen; ScriptX: Einstellungen › Ordner › „Typen für VS Code …“.',
    '// Parameter sind alle optional und meist ohne genauen Typ; Rückgabetypen stimmen.',
    '',
  ];
  for (const t of API_TYPES.values()) {
    if (t.kind === 'object') {
      out.push(`declare const ${t.name}: {`);
      for (const m of t.members) out.push(member(m, false));
      out.push('};', '');
    } else if (t.kind === 'hidden') {
      out.push(`interface ${t.name} {`);
      for (const m of t.members) out.push(member(m, false));
      out.push('}', '');
    } else {
      out.push(`declare class ${t.name} {`);
      out.push(t.params === null ? '  private constructor();' : `  constructor(${tsParams(t.params)});`);
      for (const m of t.members) out.push(member(m, m.static));
      out.push('}', '');
    }
  }
  for (const f of GLOBAL_FUNCTIONS) out.push(`declare function ${f.name}(${tsParams(f.params)}): ${f.returns ? tsType(f.returns) : 'any'};`);
  return out.join('\n') + '\n';
}

/** jsconfig.json für den Scripts-Ordner: nur ECMAScript, keine Browser- oder Node-Typen. */
export const JSCONFIG = JSON.stringify({
  compilerOptions: { target: 'es2022', lib: ['es2022'], checkJs: false, allowJs: true, noEmit: true },
  include: ['*.js', '**/*.js', 'scriptable.d.ts'],
}, null, 2) + '\n';

// Script-Wrapper: führt ein Scriptable-Script aus wie Scriptable selbst –
// als async-Funktion (top-level await), mit den Globals console, args, config, module, importModule
// und Platzhaltern für noch fehlende Scriptable-Klassen.
import { createModuleLoader, scriptLineOf } from './modules.js';
import { createStubs } from './stubs.js';
import { basename, dirname } from './paths.js';

const AsyncFunction = (async () => {}).constructor;

export const DEFAULT_CONFIG = Object.freeze({
  runsInApp: true,
  runsInWidget: false,
  runsInAccessoryWidget: false,
  runsInActionExtension: false,
  runsInNotification: false,
  runsFromHomeScreen: false,
  runsWithSiri: false,
  widgetFamily: null,
});

export const DEFAULT_ARGS = Object.freeze({
  plainTexts: [],
  urls: [],
  fileURLs: [],
  images: [],
  queryParameters: {},
  shortcutParameter: null,
  widgetParameter: null,
  notification: null,
});

export function formatValue(v) {
  if (typeof v === 'string') return v;
  if (v instanceof Error) return `${v.name}: ${v.message}`;
  if (v === undefined || typeof v === 'function' || typeof v === 'symbol') return String(v);
  try {
    const s = JSON.stringify(v, null, 2);
    return s === undefined ? String(v) : s;
  } catch {
    return String(v);
  }
}

/** Fehlermeldung mit Datei und Zeile, soweit bekannt. */
export function describeError(e, scriptName) {
  if (!(e instanceof Error)) return formatValue(e);
  const where = e.scriptxModule ? basename(e.scriptxModule) : scriptName;
  const line = typeof e.scriptLine === 'number' ? `:${e.scriptLine}` : '';
  return `${where}${line}: ${e.name}: ${e.message}`;
}

export function createConsole(bridge) {
  const write = (level) => (...values) => {
    bridge.callSync('log.write', { level, text: values.map(formatValue).join(' ') });
  };
  return { log: write('log'), warn: write('warn'), error: write('error') };
}

/**
 * Führt ein Script aus. Jedes echte Script läuft in einem eigenen JSContext;
 * die Globals werden deshalb direkt auf das globale Objekt gesetzt (wie in Scriptable).
 * @returns {Promise<{ok: boolean, exports?: any, error?: Error}>}
 */
export async function runScript(source, { bridge, name = 'Script', dir = null, args = {}, config = {}, globals = {}, target = globalThis } = {}) {
  if (!bridge) throw new TypeError('runScript braucht eine Bridge');
  const console = createConsole(bridge);
  const module = { exports: {}, filename: name };
  const scope = { console, args: { ...DEFAULT_ARGS, ...args }, config: { ...DEFAULT_CONFIG, ...config }, module };
  if (bridge.supports('fs')) {
    const searchRoot = bridge.callSync('fs.roots').icloud;
    scope.importModule = createModuleLoader(bridge, { searchRoot }).importModuleFrom(dir || searchRoot);
  }
  Object.assign(target, createStubs(globals), scope, globals);
  try {
    const fn = new AsyncFunction(source);
    await fn.call(undefined);
    return { ok: true, exports: module.exports };
  } catch (error) {
    if (error && typeof error === 'object' && error.scriptLine === undefined && !error.scriptxModule) {
      error.scriptLine = scriptLineOf(error);
    }
    console.error(describeError(error, name));
    return { ok: false, error };
  }
}

/** Liest ein Script über den Host und führt es aus; importModule sucht relativ zu seinem Ordner. */
export async function runFile(path, { bridge, ...opts } = {}) {
  const name = basename(path).replace(/\.js$/, '');
  let source;
  try {
    source = bridge.callSync('fs.read', { path }).data;
  } catch (error) {
    createConsole(bridge).error(describeError(error, name));
    return { ok: false, error };
  }
  return runScript(source, { ...opts, bridge, name, dir: dirname(path) });
}

// Script-Wrapper: führt ein Scriptable-Script aus wie Scriptable selbst –
// als async-Funktion (top-level await), mit den Globals console, args, config, module, importModule, btoa, atob
// und Platzhaltern für noch fehlende Scriptable-Klassen.
import { createModuleLoader, scriptLineOf } from './modules.js';
import { createStubs } from './stubs.js';
import { createApi } from './api.js';
import { createRun } from './run.js';
import { basename, dirname } from './paths.js';
import { widgetTree } from './widget.js';
import { menuBarFromWidget } from './menubar.js';
import { binaryToBase64, base64ToBinary } from './encoding.js';
import { msg, setMessageLanguage } from './messages.js';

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
  runsInMenuBar: false, // nur ScriptX: Lauf für die Menüleiste (ScriptX.setMenuBar)
  runsForTools: false, // nur ScriptX: von einer KI-App gestartet, die ein Werkzeug des Scripts (AITools) braucht
  runsOnSchedule: false, // nur ScriptX: Lauf nach Zeitplan oder Auslöser (args.trigger)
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
  widgetAction: null,
  menuBarAction: null, // nur ScriptX: Kennung des gewählten Menüleisten-Eintrags
  trigger: null, // nur ScriptX: "interval" | "daily" | "launch" | "wake" bei Läufen nach Zeitplan
  siriShortcutArguments: {},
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
  return { log: write('log'), warn: write('warn'), error: write('error'), logError: write('error') };
}

/**
 * Führt ein Script aus. Jedes echte Script läuft in einem eigenen JSContext;
 * die Globals werden deshalb direkt auf das globale Objekt gesetzt (wie in Scriptable).
 * Der Lauf endet, wenn der Code durch ist und nichts mehr aussteht, bei Script.complete() oder beim Abbrechen
 * (onRun bekommt das Lauf-Objekt; run.cancel() bricht ab).
 * @returns {Promise<{ok: boolean, exports?: any, error?: Error, shortcutOutput?: any, widget?: object|null}>}  widget = Baum aus Script.setWidget
 */
export async function runScript(source, { bridge, name = 'Script', dir = null, args = {}, config = {}, globals = {}, target = globalThis, onRun = null } = {}) {
  if (!bridge) throw new TypeError('runScript braucht eine Bridge');
  try { setMessageLanguage(bridge.info().languages); } catch { /* Host ohne info: Deutsch */ }
  const console = createConsole(bridge);
  const run = createRun(bridge);
  if (onRun) onRun(run);
  const module = { exports: {}, filename: name };
  const fullArgs = { ...DEFAULT_ARGS, ...args };
  fullArgs.all = [...fullArgs.plainTexts, ...fullArgs.urls, ...fullArgs.fileURLs, ...fullArgs.images];
  fullArgs.length = fullArgs.all.length;
  const fullConfig = { ...DEFAULT_CONFIG, ...config };
  if (fullConfig.runsInWidget && String(fullConfig.widgetFamily).startsWith('accessory')) fullConfig.runsInAccessoryWidget = true;
  const scope = { console, log: console.log, logWarning: console.warn, logError: console.error, args: fullArgs, config: fullConfig, module, btoa: binaryToBase64, atob: base64ToBinary };
  if (bridge.supports('fs')) {
    const searchRoot = bridge.callSync('fs.roots').icloud;
    scope.importModule = createModuleLoader(run.bridge, { searchRoot }).importModuleFrom(dir || searchRoot);
  }
  const api = createApi({ bridge: run.bridge, run, name, args: fullArgs });
  fullArgs.notification = api.Notification.current();
  Object.assign(target, createStubs({ ...api, ...globals }), api, scope, globals);

  let fn;
  try {
    fn = new AsyncFunction(source);
  } catch (error) {
    run.mainFailed(error);
  }
  if (fn) {
    Promise.resolve()
      .then(() => fn.call(undefined))
      .then(() => run.mainFinished(), (error) => run.mainFailed(error));
  }
  const end = await run.ended;
  const out = { ok: end.ok, exports: module.exports, ...run.output, widget: widgetTree(run.output.widget) };
  if (run.cancelled) out.cancelled = true;
  out.menuBar = run.output.menuBar ?? (fullConfig.runsInMenuBar ? menuBarFromWidget(out.widget) : null);
  if (!end.ok) {
    const error = end.error;
    out.error = error;
    if (run.cancelled) {
      console.warn(msg('Script wurde abgebrochen.'));
    } else {
      if (error && typeof error === 'object' && error.scriptLine === undefined && !error.scriptxModule) {
        error.scriptLine = scriptLineOf(error);
      }
      // Zeile mitgeben, wenn der Fehler im Script selbst entstand (nicht in einem Modul): Die Konsole springt dorthin.
      const line = error && typeof error === 'object' && !error.scriptxModule && typeof error.scriptLine === 'number' ? error.scriptLine : undefined;
      const text = describeError(error, name);
      bridge.callSync('log.write', line === undefined ? { level: 'error', text } : { level: 'error', text, line });
    }
  }
  return out;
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

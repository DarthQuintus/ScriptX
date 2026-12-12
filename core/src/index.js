import { createBridge } from './bridge.js';
import { listScripts } from './scripts.js';
import { runFile, runScript, formatValue } from './runtime.js';

export { HOST_API_VERSION, HOST_CALLS, HOST_EVENTS, CAPABILITIES } from './host-api.js';
export { HostError, UnsupportedError } from './errors.js';
export { createBridge } from './bridge.js';
export { runScript, runFile, createConsole, formatValue, describeError, DEFAULT_ARGS, DEFAULT_CONFIG } from './runtime.js';
export { createModuleLoader } from './modules.js';
export { listScripts, parseHeader, ICON_COLORS } from './scripts.js';
export { createStubs, NotImplementedError, SCRIPTABLE_APIS } from './stubs.js';
export { dirname, basename, joinPath, normalize } from './paths.js';
export { createApi } from './api.js';
export { createRun } from './run.js';
export { Color } from './color.js';
export { WIDGET_FAMILIES, WIDGET_TREE_VERSION, WIDGET_DEFAULT_PADDING } from './widget.js';
export { renderWidgetHTML } from './render-html.js';
export { Font } from './font.js';
export { Point, Size, Rect } from './geometry.js';
export { Data } from './data.js';
export { XMLParser } from './xmlparser.js';
export { formatDatePattern, parseDatePattern } from './dateformat.js';
export { utf8Encode, utf8Decode, base64Encode, base64Decode } from './encoding.js';

/**
 * Einstieg für native Hosts: alles geht als JSON-String hin und zurück,
 * damit Swift (und später Linux) keine JS-Objekte auswerten muss.
 */
export function boot(transport) {
  const bridge = createBridge(transport);
  const resultJSON = (r) =>
    JSON.stringify(
      r.ok
        ? { ok: true, shortcutOutput: r.shortcutOutput === undefined ? null : formatValue(r.shortcutOutput), widget: r.widget ?? null, ...(r.menuBar ? { menuBar: r.menuBar } : {}) }
        : { ok: false, cancelled: !!r.cancelled, error: { name: r.error?.name ?? 'Error', message: r.error?.message ?? String(r.error), line: r.error?.scriptLine ?? null } },
    );
  let current = null;
  const track = (opts) => ({
    ...JSON.parse(opts),
    bridge,
    onRun: (r) => { current = r; },
  });
  return {
    bridge,
    /** Bricht den laufenden Script-Lauf ab; "true", wenn einer lief. */
    stopJSON: () => JSON.stringify(current ? current.cancel() : false),
    infoJSON: () => JSON.stringify(bridge.info()),
    listScriptsJSON: () => JSON.stringify(listScripts(bridge)),
    runFileJSON: (path, optsJSON = '{}') => runFile(path, track(optsJSON)).then(resultJSON),
    runScriptJSON: (source, optsJSON = '{}') => runScript(source, track(optsJSON)).then(resultJSON),
  };
}

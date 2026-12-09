import { createBridge } from './bridge.js';
import { listScripts } from './scripts.js';
import { runFile, runScript } from './runtime.js';

export { HOST_API_VERSION, HOST_CALLS, HOST_EVENTS, CAPABILITIES } from './host-api.js';
export { HostError, UnsupportedError } from './errors.js';
export { createBridge } from './bridge.js';
export { runScript, runFile, createConsole, formatValue, describeError, DEFAULT_ARGS, DEFAULT_CONFIG } from './runtime.js';
export { createModuleLoader } from './modules.js';
export { listScripts, parseHeader, ICON_COLORS } from './scripts.js';
export { createStubs, NotImplementedError, SCRIPTABLE_APIS } from './stubs.js';
export { dirname, basename, joinPath, normalize } from './paths.js';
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
        ? { ok: true }
        : { ok: false, error: { name: r.error?.name ?? 'Error', message: r.error?.message ?? String(r.error), line: r.error?.scriptLine ?? null } },
    );
  return {
    bridge,
    infoJSON: () => JSON.stringify(bridge.info()),
    listScriptsJSON: () => JSON.stringify(listScripts(bridge)),
    runFileJSON: (path, optsJSON = '{}') => runFile(path, { ...JSON.parse(optsJSON), bridge }).then(resultJSON),
    runScriptJSON: (source, optsJSON = '{}') => runScript(source, { ...JSON.parse(optsJSON), bridge }).then(resultJSON),
  };
}

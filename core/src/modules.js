// importModule wie in Scriptable: synchron, CommonJS-artig (module.exports), Ergebnis pro Lauf zwischengespeichert.
// Suche: erst relativ zum importierenden Script, dann im Scripts-Ordner (iCloud-Wurzel);
// je Basis werden "name", "name.js" und "name/index.js" probiert.
import { HostError } from './errors.js';
import { dirname, joinPath } from './paths.js';
import { msg } from './messages.js';

// new Function setzt 2 Zeilen vor den Quelltext; damit Fehlermeldungen zur Datei passen, rechnen wir sie heraus.
export const WRAPPER_LINE_OFFSET = 2;

/**
 * Zeile im Script-Quelltext, falls der Fehler dort entstand – sonst undefined.
 * JSC-Stack: Script-Code hat Frames ohne Ort ("f@", "anonymous@"), Kern-Code mit Ort ("x@core.js:3:1").
 * Native Frames werden übersprungen; beim Kompilieren (Function/AsyncFunction) gehört die Zeile zum Quelltext.
 */
export function scriptLineOf(e) {
  if (!e || typeof e !== 'object' || typeof e.line !== 'number') return undefined;
  for (const frame of String(e.stack || '').split('\n')) {
    const at = frame.indexOf('@');
    const where = at >= 0 ? frame.slice(at + 1).trim() : '';
    if (where === '[native code]') {
      if (/^(Async)?Function@/.test(frame)) return e.line - WRAPPER_LINE_OFFSET;
      continue;
    }
    return where === '' ? e.line - WRAPPER_LINE_OFFSET : undefined;
  }
  return undefined;
}

export function createModuleLoader(bridge, { searchRoot }) {
  const cache = new Map();

  function isFile(path) {
    const s = bridge.callSync('fs.stat', { path });
    return s.exists && !s.isDirectory;
  }

  function resolve(name, fromDir) {
    const bases = name.startsWith('/') ? [name] : [joinPath(fromDir, name)];
    if (!name.startsWith('/') && searchRoot && searchRoot !== fromDir) bases.push(joinPath(searchRoot, name));
    for (const base of bases) {
      for (const candidate of [base, `${base}.js`, `${base}/index.js`]) {
        if (isFile(candidate)) return candidate;
      }
    }
    throw new HostError('not_found', msg('Modul nicht gefunden: {0}', name), 'importModule');
  }

  function load(path) {
    const cached = cache.get(path);
    if (cached) return cached.exports;
    const module = { exports: {}, filename: path };
    cache.set(path, module); // vor dem Ausführen: Kreis-Importe bekommen das bisherige exports (wie Node)
    try {
      const source = bridge.callSync('fs.read', { path }).data;
      const fn = new Function('module', 'exports', 'importModule', source);
      fn.call(undefined, module, module.exports, importModuleFrom(dirname(path)));
    } catch (e) {
      cache.delete(path);
      if (e && typeof e === 'object' && !e.scriptxModule) {
        e.scriptxModule = path;
        if (e.scriptLine === undefined) e.scriptLine = scriptLineOf(e);
      }
      throw e;
    }
    return module.exports;
  }

  function importModuleFrom(dir) {
    return function importModule(name) {
      return load(resolve(String(name), dir));
    };
  }

  return { importModuleFrom, resolve };
}

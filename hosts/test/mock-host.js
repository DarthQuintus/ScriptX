// Mock-Host für Tests: setzt die komplette Host-Schnittstelle v1 im Speicher um.
// Dateien, Schlüsselbund, Zwischenablage usw. liegen in `state` und lassen sich in Tests prüfen.
import { HOST_API_VERSION, HOST_CALLS, CAPABILITIES } from '../../core/src/host-api.js';
import { utf8Encode, utf8Decode, base64Encode, base64Decode } from '../../core/src/encoding.js';

const ROOTS = { icloud: '/icloud', local: '/local', cache: '/cache', temp: '/tmp' };
const T0 = Date.UTC(2026, 0, 1);

class WireError extends Error {
  constructor(code, message, extra = {}) {
    super(message);
    this.code = code;
    Object.assign(this, extra);
  }
}

const notFound = (what) => new WireError('not_found', `Nicht gefunden: ${what}`);

function norm(p) {
  if (typeof p !== 'string' || !p.startsWith('/')) throw new WireError('invalid_params', `Pfad muss absolut sein: ${p}`);
  const s = p.replace(/\/+/g, '/').replace(/\/$/, '');
  return s || '/';
}
const parent = (p) => p.slice(0, p.lastIndexOf('/')) || '/';

/**
 * @param {object} [opts]
 * @param {string[]} [opts.capabilities]   gemeldete Fähigkeiten (Standard: alle)
 * @param {Record<string,string|Uint8Array>} [opts.files]  Startdateien; Ordner werden angelegt
 * @param {Record<string,string>} [opts.secrets]
 * @param {Record<string,{status?,headers?,body?}>} [opts.responses]  Schlüssel "GET url" oder "url"
 * @param {{index:number,texts?:string[]}[]} [opts.alertAnswers]
 * @param {(js:string)=>any} [opts.evaluate]
 */
export function createMockHost(opts = {}) {
  const platform = opts.platform ?? 'test';
  const capabilities = opts.capabilities ?? [...CAPABILITIES];
  const responses = opts.responses ?? {};
  const alertAnswers = [...(opts.alertAnswers ?? [])];
  const pickedFiles = [...(opts.pickedFiles ?? [])];
  const listeners = [];

  const state = {
    files: new Map(), // Pfad → Uint8Array
    dirs: new Set(['/', ...Object.values(ROOTS)]),
    secrets: new Map(Object.entries(opts.secrets ?? {})),
    clipboard: opts.clipboard ?? '',
    logs: [],
    calls: [],
    presented: [],
    webViews: new Map(),
    opened: [],
    notifications: [],
    photos: [],
    widgets: [],
    requests: [],
    notDownloaded: new Set(opts.notDownloaded ?? []),
    clock: 0, // virtuelle Zeit für sys.sleep
    sleepers: [],
  };

  function mkdirp(p) {
    const parts = p.split('/').filter(Boolean);
    let cur = '';
    for (const part of parts) {
      cur += '/' + part;
      if (state.files.has(cur)) throw new WireError('host_error', `Datei im Weg: ${cur}`);
      state.dirs.add(cur);
    }
  }

  function writeFile(path, bytes, createParents = false) {
    const p = norm(path);
    if (state.dirs.has(p)) throw new WireError('host_error', `Ist ein Ordner: ${p}`);
    if (createParents) mkdirp(parent(p));
    else if (!state.dirs.has(parent(p))) throw notFound(parent(p));
    state.files.set(p, bytes);
  }

  function subtree(p) {
    const pre = p === '/' ? '/' : p + '/';
    return {
      files: [...state.files.keys()].filter((k) => k === p || k.startsWith(pre)),
      dirs: [...state.dirs].filter((k) => k === p || k.startsWith(pre)),
    };
  }

  function copyTree(from, to) {
    const f = norm(from), t = norm(to);
    if (!state.files.has(f) && !state.dirs.has(f)) throw notFound(f);
    if (!state.dirs.has(parent(t))) throw notFound(parent(t));
    if (state.files.has(t) || state.dirs.has(t)) throw new WireError('host_error', `Ziel existiert schon: ${t}`);
    const { files, dirs } = subtree(f);
    for (const d of dirs) state.dirs.add(t + d.slice(f.length));
    for (const k of files) state.files.set(t + k.slice(f.length), state.files.get(k).slice());
  }

  function removeTree(path) {
    const p = norm(path);
    if (!state.files.has(p) && !state.dirs.has(p)) throw notFound(p);
    if (Object.values(ROOTS).includes(p) || p === '/') throw new WireError('invalid_params', `Wurzel kann nicht gelöscht werden: ${p}`);
    const { files, dirs } = subtree(p);
    for (const k of files) state.files.delete(k);
    for (const d of dirs) state.dirs.delete(d);
  }

  for (const [p, content] of Object.entries(opts.files ?? {})) {
    writeFile(p, typeof content === 'string' ? utf8Encode(content) : content, true);
  }

  const record = (kind) => async (params) => {
    state.presented.push({ kind, ...params });
    return null;
  };

  let seq = 0;
  let autoScheduled = false;

  function advance(ms) {
    const target = state.clock + ms;
    for (;;) {
      state.sleepers.sort((a, b) => a.due - b.due || a.seq - b.seq);
      const next = state.sleepers[0];
      if (!next || next.due > target) break;
      state.sleepers.shift();
      state.clock = Math.max(state.clock, next.due);
      next.resolve(null);
    }
    state.clock = target;
  }

  // Automatisch: nach einer Runde Microtasks den frühesten Schläfer wecken (eine Runde reicht,
  // damit gleichzeitig gestartete Timer alle eingereiht sind).
  function scheduleAutoAdvance() {
    if (autoScheduled) return;
    autoScheduled = true;
    let p = Promise.resolve();
    for (let i = 0; i < 20; i++) p = p.then(() => {});
    p.then(() => {
      autoScheduled = false;
      state.sleepers.sort((a, b) => a.due - b.due || a.seq - b.seq);
      const next = state.sleepers.shift();
      if (!next) return;
      state.clock = Math.max(state.clock, next.due);
      next.resolve(null);
      if (state.sleepers.length) scheduleAutoAdvance();
    });
  }

  const handlers = {
    'host.info': () => ({
      apiVersion: opts.apiVersion ?? HOST_API_VERSION,
      platform,
      hostVersion: 'mock',
      capabilities: [...capabilities],
      locale: opts.locale ?? 'de-DE',
      languages: opts.languages ?? ['de-DE', 'en-US'],
      darkMode: !!opts.darkMode,
      device: opts.device ?? {
        name: 'Test-Mac', model: 'Mac', systemName: 'macOS', systemVersion: '26.0', kind: 'mac',
        screen: { width: 1512, height: 982, scale: 2 },
      },
    }),
    'log.write': ({ level, text }) => {
      state.logs.push({ level, text });
      return null;
    },

    'fs.roots': () => ({ ...ROOTS }),
    'fs.read': ({ path, encoding = 'utf8' }) => {
      const bytes = state.files.get(norm(path));
      if (!bytes) throw notFound(path);
      return { data: encoding === 'base64' ? base64Encode(bytes) : utf8Decode(bytes) };
    },
    'fs.write': ({ path, data, encoding = 'utf8' }) => {
      writeFile(path, encoding === 'base64' ? base64Decode(data) : utf8Encode(String(data)));
      return null;
    },
    'fs.list': ({ path }) => {
      const p = norm(path);
      if (!state.dirs.has(p)) throw notFound(p);
      const pre = p === '/' ? '/' : p + '/';
      const names = new Set();
      for (const k of [...state.files.keys(), ...state.dirs]) {
        if (k !== p && k.startsWith(pre) && !k.slice(pre.length).includes('/')) names.add(k.slice(pre.length));
      }
      return { names: [...names].sort() };
    },
    'fs.stat': ({ path }) => {
      const p = norm(path);
      if (state.dirs.has(p)) return { exists: true, isDirectory: true, size: 0, created: T0, modified: T0, downloaded: true };
      const b = state.files.get(p);
      if (b) return { exists: true, isDirectory: false, size: b.length, created: T0, modified: T0, downloaded: !state.notDownloaded.has(p) };
      return { exists: false, isDirectory: false, size: 0, created: null, modified: null, downloaded: false };
    },
    'fs.mkdir': ({ path, recursive = false }) => {
      const p = norm(path);
      if (recursive) mkdirp(p);
      else {
        if (!state.dirs.has(parent(p))) throw notFound(parent(p));
        if (state.files.has(p) || state.dirs.has(p)) throw new WireError('host_error', `Existiert schon: ${p}`);
        state.dirs.add(p);
      }
      return null;
    },
    'fs.remove': ({ path }) => {
      removeTree(path);
      return null;
    },
    'fs.move': ({ from, to }) => {
      copyTree(from, to);
      removeTree(from);
      return null;
    },
    'fs.copy': ({ from, to }) => {
      copyTree(from, to);
      return null;
    },
    'fs.download': async ({ path }) => {
      const p = norm(path);
      if (!state.files.has(p) && !state.dirs.has(p)) throw notFound(p);
      state.notDownloaded.delete(p);
      return null;
    },

    'net.request': async (params) => {
      const { url, method = 'GET' } = params;
      state.requests.push(params);
      let r = responses[`${method} ${url}`] ?? responses[url];
      if (typeof r === 'function') r = r(params);
      if (!r) throw new WireError('network', `Keine Antwort hinterlegt für ${method} ${url}`);
      const body = r.body ?? '';
      return {
        status: r.status ?? 200,
        headers: r.headers ?? {},
        body: base64Encode(typeof body === 'string' ? utf8Encode(body) : body),
        url,
      };
    },

    'ui.alert': async (params) => {
      state.presented.push({ kind: 'alert', ...params });
      const a = alertAnswers.shift() ?? { index: -1 };
      return { index: a.index, texts: a.texts ?? [] };
    },
    'ui.table': record('table'),
    'ui.quicklook': record('quicklook'),
    'ui.share': record('share'),
    'ui.pickFile': async (params) => {
      state.presented.push({ kind: 'pickFile', ...params });
      return { paths: pickedFiles.shift() ?? [] };
    },
    'ui.exportFile': async (params) => {
      state.presented.push({ kind: 'exportFile', ...params });
      return { path: null };
    },

    'web.open': async (params) => {
      state.webViews.set(params.id, { ...params, evaluated: [] });
      return null;
    },
    'web.evaluate': async ({ id, js }) => {
      const w = state.webViews.get(id);
      if (!w) throw notFound(`WebView ${id}`);
      w.evaluated.push(js);
      return { result: opts.evaluate ? opts.evaluate(js) : null };
    },
    'web.close': async ({ id }) => {
      if (!state.webViews.delete(id)) throw notFound(`WebView ${id}`);
      return null;
    },

    'secret.get': ({ key }) => {
      if (!state.secrets.has(key)) throw notFound(`Schlüssel ${key}`);
      return { value: state.secrets.get(key) };
    },
    'secret.set': ({ key, value }) => {
      state.secrets.set(key, String(value));
      return null;
    },
    'secret.remove': ({ key }) => {
      state.secrets.delete(key);
      return null;
    },
    'secret.contains': ({ key }) => ({ exists: state.secrets.has(key) }),

    'sys.clipboardRead': () => ({ text: state.clipboard }),
    'sys.clipboardWrite': ({ text }) => {
      state.clipboard = String(text);
      return null;
    },
    'sys.openURL': async ({ url }) => {
      state.opened.push(url);
      return { opened: true };
    },
    // Standard: sys.sleep wartet nicht wirklich, sondern löst in Zeit-Reihenfolge auf (virtuelle Uhr).
    // Mit opts.manualClock wartet es, bis der Test host.advance(ms) aufruft.
    'sys.sleep': async ({ ms = 0 }) => {
      return new Promise((resolve) => {
        state.sleepers.push({ due: state.clock + Number(ms), resolve, seq: seq++ });
        if (!opts.manualClock) scheduleAutoAdvance();
      });
    },
    'sys.notify': async (params) => {
      state.notifications.push(params);
      return { id: `n${state.notifications.length}` };
    },
    'sys.photoSave': async ({ data }) => {
      state.photos.push(data);
      return null;
    },

    'widget.publish': (params) => {
      state.widgets.push(params);
      return null;
    },
  };

  function dispatch(raw) {
    const { name, params = {} } = JSON.parse(raw);
    state.calls.push({ name, params });
    const spec = HOST_CALLS[name];
    if (!spec || !handlers[name]) throw new WireError('unknown_call', `Unbekannter Host-Aufruf: ${name}`);
    if (spec.cap && !capabilities.includes(spec.cap)) {
      throw new WireError('unsupported', `${name} nicht unterstützt`, { feature: name, platform });
    }
    return handlers[name](params);
  }

  const toWire = (e) => ({
    ok: false,
    error: { code: e.code ?? 'host_error', message: e.message, feature: e.feature, platform: e.platform },
  });
  const deliver = (s) => listeners.forEach((l) => l(s));

  const transport = {
    callSync(raw) {
      try {
        const r = dispatch(raw);
        if (r && typeof r.then === 'function') throw new WireError('wrong_mode', 'Asynchroner Aufruf über callSync');
        return JSON.stringify({ ok: true, result: r ?? null });
      } catch (e) {
        return JSON.stringify(toWire(e));
      }
    },
    post(raw) {
      const { id } = JSON.parse(raw);
      Promise.resolve()
        .then(() => dispatch(raw))
        .then((r) => ({ id, ok: true, result: r ?? null }), (e) => ({ id, ...toWire(e) }))
        .then((m) => deliver(JSON.stringify(m)));
    },
    onMessage(fn) {
      listeners.push(fn);
    },
  };

  return {
    transport,
    state,
    handlers,
    /** Virtuelle Uhr vorstellen (mit opts.manualClock). */
    advance,
    emit(event, data) {
      deliver(JSON.stringify({ event, data }));
    },
  };
}

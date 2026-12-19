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

/** Kleinstes „PNG“, das img.info lesen kann (Signatur + IHDR mit Breite/Höhe). Für Tests. */
export function fakePNG(width, height) {
  const b = new Uint8Array(33);
  b.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]);
  const dv = new DataView(b.buffer);
  dv.setUint32(16, width);
  dv.setUint32(20, height);
  return b;
}

/** Kleinstes „JPEG“ (SOI + SOF0 mit Höhe/Breite). Für Tests. */
export function fakeJPEG(width, height) {
  const b = new Uint8Array([0xff, 0xd8, 0xff, 0xc0, 0, 11, 8, height >> 8, height & 255, width >> 8, width & 255, 1, 0, 0, 0xff, 0xd9]);
  return b;
}

function readImageInfo(b) {
  if (b.length >= 24 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) {
    const dv = new DataView(b.buffer, b.byteOffset, b.byteLength);
    return { width: dv.getUint32(16), height: dv.getUint32(20), format: 'png' };
  }
  if (b.length >= 4 && b[0] === 0xff && b[1] === 0xd8) {
    for (let i = 2; i + 8 < b.length; i++) {
      if (b[i] === 0xff && b[i + 1] >= 0xc0 && b[i + 1] <= 0xc3) {
        return { width: (b[i + 7] << 8) | b[i + 8], height: (b[i + 5] << 8) | b[i + 6], format: 'jpeg' };
      }
    }
  }
  return null;
}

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
 * @param {(js:string, useCallback:boolean)=>any} [opts.evaluate]
 * @param {string[][]} [opts.pickedFiles]   Antworten für ui.pickFile (je Aufruf eine Liste)
 * @param {string[][]} [opts.exportedFiles] Antworten für ui.exportFile
 * @param {(number|null)[]} [opts.datePicks] Antworten für ui.datePicker
 * @param {(state, params) => Promise|void} [opts.onTable]  wird bei ui.table aufgerufen; Tabelle schließt, wenn das Promise erfüllt ist
 * @param {(state, params) => Promise|void} [opts.onPresentWeb]  dito für web.present
 * @param {(url:string)=>object|Error} [opts.callback]  Antwort-Parameter (oder Fehler) für sys.callbackURL
 * @param {(params, emit:(text:string)=>void, cancelled:Promise) => Promise<object>|object|Error} [opts.ai]  Antwort (oder Fehler) für ai.ask; `emit.tool(name, args)` ruft ein Werkzeug des Scripts auf
 * @param {Record<string,{tools:object[], call:(tool:string, args:object, report:(p:object)=>void)=>object, resources?:object[], templates?:object[], read?:(uri:string)=>object[], prompts?:object[], get?:(prompt:string, args:object)=>object}>} [opts.mcpServers]  eingetragene MCP-Server (mcp.*)
 * @param {string[]} [opts.missingSymbols]  SF-Symbol-Namen, die img.symbol nicht kennt
 */
export function createMockHost(opts = {}) {
  const platform = opts.platform ?? 'test';
  const capabilities = opts.capabilities ?? [...CAPABILITIES];
  const responses = opts.responses ?? {};
  const alertAnswers = [...(opts.alertAnswers ?? [])];
  const pickedFiles = [...(opts.pickedFiles ?? [])];
  const exportedFiles = [...(opts.exportedFiles ?? [])];
  const datePicks = [...(opts.datePicks ?? [])];
  const listeners = [];

  const state = {
    files: new Map(), // Pfad → Uint8Array
    dirs: new Set(['/', ...Object.values(ROOTS)]),
    secrets: new Map(Object.entries(opts.secrets ?? {})),
    clipboard: opts.clipboard ?? '',
    clipboardImage: null,
    tables: new Map(), // id → aktuelle Zeilen
    allowed: [], // Antworten auf web.request
    logs: [],
    calls: [],
    presented: [],
    webViews: new Map(),
    opened: [],
    notifications: [],
    photos: [],
    widgets: [], // widget.present
    drawings: [], // img.draw
    aiRequests: [], // ai.ask
    aiToolCalls: new Map(), // offene ai.tool-Aufrufe: call → resolve
    aiCancel: new Map(), // id → Abbruch auslösen
    toolServers: new Map(), // id → {name, tools, resources, prompts, closed} (tools.open)
    toolCalls: new Map(), // Kennung des Aufrufs → Antwort abwarten (mock.callTool)
    toolProgress: [], // gemeldeter Fortschritt (tools.progress)
    toolWaiters: new Map(), // id → tools.wait beenden
    requests: [],
    notDownloaded: new Set(opts.notDownloaded ?? []),
    calendars: opts.calendars ?? [
      { id: 'k1', type: 'event', title: 'Privat', color: '#FF0000', isSubscribed: false, allowsContentModifications: true, availabilities: ['busy', 'free'] },
      { id: 'k2', type: 'event', title: 'Feiertage', color: '#00FF00', isSubscribed: true, allowsContentModifications: false, availabilities: [] },
      { id: 'r1', type: 'reminder', title: 'Einkaufen', color: '#0000FF', isSubscribed: false, allowsContentModifications: true, availabilities: [] },
    ],
    events: opts.events ?? [],
    reminders: opts.reminders ?? [],
    contacts: opts.contacts ?? [],
    contactGroups: opts.contactGroups ?? [],
    contactChanges: [],
    spoken: [],
    tags: new Map(), // Pfad → Tags
    xattrs: new Map(), // Pfad → Map(Name → Wert)
    clock: 0, // virtuelle Zeit für sys.sleep
    sleepers: [],
  };

  function mcpServer(name) {
    const server = opts.mcpServers?.[name];
    if (!server) throw new WireError('not_found', `MCP-Server nicht eingetragen: ${name}`);
    return server;
  }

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

  const saveTo = (list, item) => {
    const old = list.find((x) => x.id === item.id && item.id);
    if (old) return Object.assign(old, item);
    const added = { ...item, id: `e${seq++}` };
    list.push(added);
    return added;
  };

  const handlers = {
    'host.info': () => ({
      apiVersion: opts.apiVersion ?? HOST_API_VERSION,
      platform,
      hostVersion: 'mock',
      capabilities: [...capabilities],
      locale: opts.locale ?? 'de-DE',
      languages: opts.languages ?? ['de-DE', 'en-US'],
      darkMode: !!opts.darkMode,
      firstWeekday: opts.firstWeekday ?? 2,
      device: opts.device ?? {
        name: 'Test-Mac', model: 'Mac', systemName: 'macOS', systemVersion: '26.0', kind: 'mac',
        screen: { width: 1512, height: 982, scale: 2 },
      },
    }),
    'log.write': ({ level, text, line }) => {
      state.logs.push(line === undefined ? { level, text } : { level, text, line });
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
    'fs.bookmarks': () => ({ bookmarks: opts.bookmarks ?? [] }),
    'fs.tags': ({ path, set }) => {
      if (!state.files.has(norm(path))) throw notFound(path);
      if (set) state.tags.set(path, set);
      return { tags: state.tags.get(path) ?? [] };
    },
    'fs.xattr': ({ path, action, name, value }) => {
      if (!state.files.has(norm(path))) throw notFound(path);
      if (!state.xattrs.has(path)) state.xattrs.set(path, new Map());
      const m = state.xattrs.get(path);
      if (action === 'set') m.set(name, value);
      if (action === 'remove') m.delete(name);
      return { names: [...m.keys()], value: m.get(name) ?? null };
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
    'ui.table': async (params) => {
      state.presented.push({ kind: 'table', ...params });
      state.tables.set(params.id, params);
      if (opts.onTable) await opts.onTable(state, params, mock);
      state.tables.delete(params.id);
      return null;
    },
    'ui.tableUpdate': (params) => {
      if (!state.tables.has(params.id)) throw notFound(`Tabelle ${params.id}`);
      state.tables.set(params.id, { ...state.tables.get(params.id), ...params });
      return null;
    },
    'ui.quicklook': record('quicklook'),
    'ui.share': async (params) => {
      state.presented.push({ kind: 'share', ...params });
      return { completed: true, activityType: 'test.share' };
    },
    'ui.pickFile': async (params) => {
      state.presented.push({ kind: 'pickFile', ...params });
      return { paths: pickedFiles.shift() ?? [] };
    },
    'ui.exportFile': async (params) => {
      state.presented.push({ kind: 'exportFile', ...params });
      return { paths: exportedFiles.shift() ?? [] };
    },
    'ui.datePicker': async (params) => {
      state.presented.push({ kind: 'datePicker', ...params });
      return { value: datePicks.length ? datePicks.shift() : null };
    },
    'ui.compose': async (params) => {
      state.presented.push({ kind: 'compose', ...params });
      return { result: 'sent' };
    },

    'web.load': async (params) => {
      const w = state.webViews.get(params.id) ?? { id: params.id, evaluated: [], loads: [] };
      w.loads.push(params);
      w.intercept = !!params.intercept;
      state.webViews.set(params.id, w);
      return null;
    },
    'web.evaluate': async ({ id, js, useCallback }) => {
      const w = state.webViews.get(id) ?? { id, evaluated: [], loads: [] };
      state.webViews.set(id, w);
      w.evaluated.push(js);
      return { result: opts.evaluate ? opts.evaluate(js, !!useCallback) : null };
    },
    'web.present': async (params) => {
      state.presented.push({ kind: 'web', ...params });
      if (opts.onPresentWeb) await opts.onPresentWeb(state, params, mock);
      return null;
    },
    'web.allowRequest': (params) => {
      state.allowed.push(params);
      return null;
    },

    'img.info': ({ data }) => {
      const info = readImageInfo(base64Decode(data));
      if (!info) throw new WireError('invalid_params', 'Kein lesbares Bild');
      return info;
    },
    'img.encode': ({ data, format }) => {
      const info = readImageInfo(base64Decode(data));
      if (!info) throw new WireError('invalid_params', 'Kein lesbares Bild');
      return { data: base64Encode(format === 'jpeg' ? fakeJPEG(info.width, info.height) : fakePNG(info.width, info.height)) };
    },
    // Zeichnet nicht wirklich: merkt sich die Befehle und liefert ein „PNG“ in Pixelgröße.
    'img.draw': (params) => {
      const { width, height, scale = 1, ops } = params;
      if (!(width > 0 && height > 0) || !Array.isArray(ops)) throw new WireError('invalid_params', 'width, height, ops nötig');
      for (const o of ops) {
        if (o.op === 'image' && !readImageInfo(base64Decode(o.image.data))) throw new WireError('invalid_params', 'Bild in img.draw nicht lesbar');
      }
      state.drawings.push(params);
      return { data: base64Encode(fakePNG(Math.round(width * scale), Math.round(height * scale))) };
    },
    'img.symbol': ({ name, size = 17, scale = 1 }) => {
      if ((opts.missingSymbols ?? []).includes(name)) throw notFound(`Symbol ${name}`);
      const px = Math.round(size * 1.2 * scale);
      return { data: base64Encode(fakePNG(px, px)), width: px, height: px };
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

    'sys.clipboardRead': ({ type = 'text' } = {}) => (type === 'image' ? { image: state.clipboardImage } : { text: state.clipboard }),
    'sys.clipboardWrite': ({ text, image }) => {
      if (image !== undefined) {
        state.clipboardImage = image;
        state.clipboard = null;
      } else {
        state.clipboard = String(text);
        state.clipboardImage = null;
      }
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
      state.notifications = state.notifications.filter((n) => n.id !== params.id);
      state.notifications.push(params);
      return { id: params.id };
    },
    // Mit Auslöser = geplant, ohne = zugestellt (zugestellt um T0)
    'sys.notifications': async ({ state: which }) => ({
      notifications: state.notifications
        .filter((n) => (which === 'pending') === !!n.trigger)
        .map((n) => ({ ...n, deliveryDate: n.trigger ? null : T0, nextTriggerDate: n.trigger?.date ?? null })),
    }),
    'sys.notifyRemove': async ({ state: which, ids }) => {
      state.notifications = state.notifications.filter((n) => (which === 'pending') !== !!n.trigger || (ids && !ids.includes(n.id)));
      return null;
    },
    'sys.callbackURL': async ({ url }) => {
      state.opened.push(url);
      const answer = opts.callback ? opts.callback(url) : {};
      if (answer instanceof Error) throw new WireError(answer.code ?? 'host_error', answer.message);
      return { parameters: answer };
    },
    'sys.photoSave': async ({ data }) => {
      state.photos.push(data);
      return null;
    },

    'sys.photosLatest': async ({ kind, count }) => ({ images: ((opts.photos ?? {})[kind] ?? []).slice(0, count) }),
    'sys.photosRemove': async ({ kind, count }) => {
      state.photosRemoved = { kind, count };
      return null;
    },
    'sys.location': async ({ accuracy }) => {
      state.accuracy = accuracy;
      return { latitude: 52.5, longitude: 13.4, altitude: 34, horizontalAccuracy: 10, verticalAccuracy: 5 };
    },
    'sys.geocode': async ({ latitude, longitude, locale }) => ({ placemarks: [{ locality: 'Berlin', location: { latitude, longitude }, locale }] }),
    'sys.speak': async ({ text }) => {
      state.spoken.push(text);
      return null;
    },
    'sys.dictate': async ({ locale }) => ({ text: opts.dictation === undefined ? `Diktat ${locale}` : opts.dictation }),

    'cal.calendars': async ({ type }) => {
      const list = state.calendars.filter((c) => c.type === type);
      return { calendars: list, defaultId: list[0]?.id ?? null };
    },
    'cal.saveCalendar': ({ id, type, title, color }) => {
      let c = state.calendars.find((x) => x.id === id);
      if (!c) state.calendars.push(c = { id: `n${seq++}`, type, isSubscribed: false, allowsContentModifications: true, availabilities: [] });
      Object.assign(c, { title, color: color ? `#${color.replace('#', '')}` : c.color ?? '#8E8E93' });
      return c;
    },
    'cal.removeCalendar': ({ id }) => {
      state.calendars = state.calendars.filter((c) => c.id !== id);
      return null;
    },
    'cal.events': async ({ start, end, calendarIds }) => ({
      calendars: state.calendars.filter((c) => c.type === 'event'),
      events: state.events.filter((e) => e.start < end && e.end > start && (!calendarIds || calendarIds.includes(e.calendarId))),
    }),
    'cal.saveEvent': (e) => saveTo(state.events, e),
    'cal.removeEvent': ({ id }) => {
      state.events = state.events.filter((e) => e.id !== id);
      return null;
    },
    'cal.reminders': async ({ status, calendarIds }) => ({
      calendars: state.calendars.filter((c) => c.type === 'reminder'),
      reminders: state.reminders.filter((r) => (status === 'all' || !!r.isCompleted === (status === 'completed')) && (!calendarIds || calendarIds.includes(r.calendarId))),
    }),
    'cal.saveReminder': (r) => ({ ...saveTo(state.reminders, r), creationDate: T0, completionDate: r.isCompleted ? T0 : null }),
    'cal.removeReminder': ({ id }) => {
      state.reminders = state.reminders.filter((r) => r.id !== id);
      return null;
    },

    'contacts.containers': async () => ({ containers: [{ id: 'c1', name: 'iCloud' }, { id: 'c2', name: 'Arbeit' }], defaultId: 'c1' }),
    'contacts.groups': async ({ containerIds }) => ({ groups: state.contactGroups.filter((g) => !containerIds || containerIds.includes(g.containerId)) }),
    'contacts.list': async ({ containerIds, groupIds }) => ({
      contacts: state.contacts.filter((c) => (!containerIds || containerIds.includes(c.containerId)) && (!groupIds || groupIds.some((g) => (c.groups ?? []).includes(g)))),
    }),
    'contacts.persist': async ({ changes }) => {
      if (opts.contactsFail) throw new WireError('host_error', 'Speichern fehlgeschlagen');
      state.contactChanges.push(...changes);
      const ids = {};
      for (const c of changes) if (c.type === 'addContact') ids[c.contact.id] = `neu-${seq++}`;
      return { ids };
    },

    'ai.providers': async () => ({ providers: [{ id: 'claude', name: 'Claude', available: true, plan: 'pro', reason: null, preferred: true, models: [] }] }),
    'ai.ask': async (params) => {
      state.aiRequests.push(params);
      const cancelled = new Promise((_, reject) => state.aiCancel.set(params.id, () => reject(new WireError('cancelled', 'Abgebrochen'))));
      cancelled.catch(() => {});
      const emit = (text) => deliver(JSON.stringify({ event: 'ai.delta', data: { id: params.id, text } }));
      // Werkzeug des Scripts aufrufen wie die KI; liefert {text, isError}
      emit.tool = (tool, args = {}) => {
        const call = `aicall${seq++}`;
        const answer = new Promise((resolve) => state.aiToolCalls.set(call, resolve));
        deliver(JSON.stringify({ event: 'ai.tool', data: { id: params.id, call, tool, arguments: args } }));
        return answer;
      };
      const answer = opts.ai ? await Promise.race([opts.ai(params, emit, cancelled), cancelled]) : { text: 'Antwort' };
      if (answer instanceof Error) throw new WireError(answer.code ?? 'host_error', answer.message);
      return { session: 's1', model: 'test', limits: null, provider: params.provider ?? 'claude', ...answer };
    },
    'ai.cancel': ({ id }) => {
      state.aiCancel.get(id)?.();
      return null;
    },
    'ai.toolResult': ({ call, text, isError }) => {
      state.aiToolCalls.get(call)?.({ text, isError });
      state.aiToolCalls.delete(call);
      return null;
    },

    'tools.open': ({ id, name, tools, resources, prompts }) => {
      state.toolServers.set(id, { name, tools, resources, prompts, closed: false });
      return null;
    },
    'tools.update': ({ id, tools, resources, prompts }) => {
      const server = state.toolServers.get(id);
      if (!server || server.closed) throw new WireError('invalid_params', `Unbekannte Werkzeuge: ${id}`);
      Object.assign(server, { tools, resources, prompts });
      return null;
    },
    'tools.close': ({ id }) => {
      const server = state.toolServers.get(id);
      if (server) server.closed = true;
      state.toolWaiters.get(id)?.();
      return null;
    },
    'tools.result': ({ call, content, isError, structuredContent, contents, messages }) => {
      state.toolCalls.get(call)?.({ content, isError, ...(structuredContent && { structuredContent }), ...(contents && { contents }), ...(messages && { messages }) });
      state.toolCalls.delete(call);
      return null;
    },
    'tools.progress': (p) => {
      state.toolProgress.push(p);
      return null;
    },
    'tools.wait': async ({ id }) => new Promise((resolve) => {
      if (state.toolServers.get(id)?.closed) resolve(null);
      else state.toolWaiters.set(id, () => resolve(null));
    }),

    'mcp.servers': async () => ({ servers: Object.keys(opts.mcpServers ?? {}) }),
    'mcp.listTools': async ({ server }) => ({ tools: mcpServer(server).tools }),
    'mcp.callTool': async ({ server, tool, arguments: args, progress }) => {
      const report = (p) => { if (progress) deliver(JSON.stringify({ event: 'mcp.progress', data: { total: null, message: null, ...p, id: progress } })); };
      return { content: [], isError: false, ...mcpServer(server).call(tool, args, report) };
    },
    'mcp.listResources': async ({ server }) => ({ resources: mcpServer(server).resources ?? [] }),
    'mcp.listResourceTemplates': async ({ server }) => ({ templates: mcpServer(server).templates ?? [] }),
    'mcp.readResource': async ({ server, uri }) => ({ contents: mcpServer(server).read(uri) }),
    'mcp.listPrompts': async ({ server }) => ({ prompts: mcpServer(server).prompts ?? [] }),
    'mcp.getPrompt': async ({ server, prompt, arguments: args }) => mcpServer(server).get(prompt, args),
    'mcp.close': () => null,

    'widget.present': async (params) => {
      state.presented.push({ kind: 'widget', ...params });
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

  const mock = {
    transport,
    state,
    handlers,
    /** Virtuelle Uhr vorstellen (mit opts.manualClock). */
    advance,
    emit(event, data) {
      deliver(JSON.stringify({ event, data }));
    },
    /** Aufruf abbrechen wie eine KI-App. */
    cancelTool(id, call) {
      deliver(JSON.stringify({ event: 'tools.cancel', data: { id, call } }));
    },
    /** Werkzeug aufrufen (kind: auch Ressource lesen, Prompt holen) wie eine KI-App; liefert {content, isError, …}. */
    callTool(id, tool, args = {}, kind = 'tool') {
      const call = `call${seq++}`;
      const answer = new Promise((resolve) => state.toolCalls.set(call, resolve));
      deliver(JSON.stringify({ event: 'tools.call', data: { id, call, kind, tool, arguments: args } }));
      answer.call = call; // für mock.cancelTool
      return answer;
    },
  };
  return mock;
}

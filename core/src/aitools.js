// AITools – Werkzeuge eines laufenden Scripts für KI-Apps (Claude-App, Claude Code, Codex) über MCP; nur in ScriptX.
// Der Host stellt sie über `scriptx mcp` bereit, solange das Script läuft. Die KI ruft ein Werkzeug auf → Ereignis
// tools.call → das Script rechnet → tools.result. Was ein Werkzeug darf, entscheidet allein das Script.
// Dazu Ressourcen (Inhalte zum Anhängen) und Prompts (fertige Anfragen); sie laufen über dieselben Aufrufe, `kind` sagt, was gemeint ist.
// Unterwegs: tools.progress (Fortschritt) und das Ereignis tools.cancel (die KI-App will die Antwort nicht mehr).
import { Data } from './data.js';
import { Image } from './image.js';
import { aiImage, checkAITool, checkToolName } from './ai.js';
import { logCallbackError } from './errors.js';
import { msg } from './messages.js';

/** Rückgabe eines Werkzeugs als MCP-Inhalt: Text, Bild (Image/Data) oder alles andere als JSON. */
function toolContent(value) {
  if (value === undefined || value === null) return [];
  if (typeof value === 'string') return [{ type: 'text', text: value }];
  if (value instanceof Image || value instanceof Data) {
    const image = aiImage(value);
    return [{ type: 'image', mimeType: image.mediaType, data: image.data }];
  }
  if (typeof value !== 'object') return [{ type: 'text', text: String(value) }];
  return [{ type: 'text', text: JSON.stringify(value, null, 2) }];
}

/** JSON-Schema für das Ergebnis (`returns`); MCP verlangt ein Objekt. */
function checkReturns(tool, name) {
  const schema = tool.returns ?? null;
  if (schema === null) return null;
  if (typeof schema !== 'object' || schema.type !== 'object') {
    throw new TypeError(msg('{0}: returns von „{1}“ muss ein JSON-Schema mit type "object" sein.', 'AITools.add', name));
  }
  return JSON.parse(JSON.stringify(schema));
}

/** Ergebnis eines Werkzeugs mit `returns`: einfaches Objekt mit allen Pflichtfeldern – sonst lehnt die KI-App es ab. */
function structuredResult(value, tool) {
  const plain = value !== null && typeof value === 'object' && !(value instanceof Image) && !(value instanceof Data);
  const data = plain ? JSON.parse(JSON.stringify(value)) : null;
  if (data === null || typeof data !== 'object' || Array.isArray(data)) {
    throw new TypeError(msg('„{0}“ muss ein Objekt zurückgeben (siehe returns).', tool.name));
  }
  const missing = (Array.isArray(tool.returns.required) ? tool.returns.required : []).filter((key) => !(key in data));
  if (missing.length) throw new TypeError(msg('Im Ergebnis von „{0}“ fehlt: {1}', tool.name, missing.join(', ')));
  return data;
}

/** Art einer Datei an ihren ersten Bytes; null = unbekannt. */
function sniffMimeType(data) {
  const starts = (...bytes) => bytes.every((b, i) => data._bytes[i] === b);
  if (starts(0x89, 0x50, 0x4e, 0x47)) return 'image/png';
  if (starts(0xff, 0xd8, 0xff)) return 'image/jpeg';
  if (starts(0x25, 0x50, 0x44, 0x46)) return 'application/pdf';
  return null;
}

/** Inhalt einer Ressource: {mimeType, text} oder {mimeType, blob (Base64)}. */
function resourceContent(value, mimeType) {
  if (value instanceof Image) {
    const image = aiImage(value);
    return { mimeType: image.mediaType, blob: image.data };
  }
  if (value instanceof Data) {
    const type = mimeType ?? sniffMimeType(value) ?? 'application/octet-stream';
    const text = /^text\/|[/+]json$/.test(type) ? value.toRawString() : null;
    // Kein gültiges UTF-8: unverändert als Bytes weitergeben.
    return text !== null && !text.includes('\ufffd') ? { mimeType: type, text } : { mimeType: type, blob: value.toBase64String() };
  }
  if (value !== null && typeof value === 'object') return { mimeType: mimeType ?? 'application/json', text: JSON.stringify(value, null, 2) };
  return { mimeType: mimeType ?? 'text/plain', text: String(value ?? '') };
}

/** Ergebnis eines Prompts: Text (oder Bild) als Nachricht des Nutzers oder eine Liste von {role, content}. */
function promptMessages(value, name) {
  const wrong = () => new TypeError(msg('„{0}“ muss Text oder eine Liste von { role: "user" | "assistant", content } liefern.', name));
  const single = typeof value === 'string' || value instanceof Image || value instanceof Data;
  const list = single ? [{ role: 'user', content: value }] : value;
  if (!Array.isArray(list) || !list.length) throw wrong();
  return list.map((m) => {
    const content = m && (m.role === 'user' || m.role === 'assistant') ? toolContent(m.content)[0] : null;
    if (!content) throw wrong();
    return { role: m.role, content };
  });
}

/** Gemeinsame Angaben von Ressourcen und Prompts: Name, Titel, Beschreibung. */
function checkOffer(item, where) {
  if (!item || typeof item !== 'object') throw new TypeError(msg('{0}: Angaben müssen ein Objekt sein.', where));
  return {
    name: checkToolName(item.name, where),
    title: item.title === undefined || item.title === null ? null : String(item.title),
    description: String(item.description ?? ''),
  };
}

function checkPromptArguments(list, name) {
  if (list === undefined || list === null) return [];
  const where = 'AITools.addPrompt';
  if (!Array.isArray(list)) throw new TypeError(msg('{0}: arguments von „{1}“ muss eine Liste von { name, description, required } sein.', where, name));
  const seen = new Set();
  return list.map((a) => {
    const arg = checkToolName(a?.name, where);
    if (seen.has(arg)) throw new TypeError(msg('{0}: Argument „{1}“ kommt doppelt vor.', where, arg));
    seen.add(arg);
    return { name: arg, description: String(a.description ?? ''), required: a.required === true };
  });
}

export function createAIToolsClass(bridge, nextId, scriptName) {
  const served = new Map(); // id → AITools
  const running = new Map(); // Kennung des Aufrufs → Abbrechen
  let listening = false;

  function listen() {
    if (listening) return;
    listening = true;
    bridge.on('tools.call', (d) => {
      if (!d) return;
      const box = served.get(d.id);
      if (box) box._handle(d);
      else answerCall(d.call, [{ type: 'text', text: msg('Die Werkzeuge sind nicht mehr bereit.') }], true);
    });
    bridge.on('tools.cancel', (d) => { if (d) running.get(d.call)?.(); });
  }

  /** Zweiter Parameter von run(args, call): Abbruch erkennen und Fortschritt melden. */
  function callContext(call, toolName) {
    const handlers = [];
    let cancelled = false;
    let last = -1;
    const runHandler = (fn) => {
      try { fn(); } catch (e) { logCallbackError(bridge, `AITools ${toolName}`, e); }
    };
    running.set(call, () => {
      if (cancelled) return;
      cancelled = true;
      handlers.forEach(runHandler);
    });
    return {
      get isCancelled() { return cancelled; },
      onCancel(fn) {
        if (typeof fn !== 'function') throw new TypeError(msg('onCancel braucht eine Funktion.'));
        if (cancelled) runHandler(fn); else handlers.push(fn);
      },
      /** Anteil 0–1, dazu ein kurzer Text; Rückschritte und Meldungen nach dem Ende werden übergangen. */
      progress(value, message = null) {
        const v = Math.min(1, Math.max(0, Number(value)));
        if (!(v > last) || cancelled || !running.has(call)) return;
        last = v;
        bridge.callSync('tools.progress', { call, progress: v, message: message === null ? null : String(message) });
      },
    };
  }

  /** extra: structuredContent (Werkzeug), contents (Ressource) oder messages (Prompt) */
  function answerCall(call, content, isError, extra = {}) {
    try { bridge.callSync('tools.result', { call, content, isError, structuredContent: null, ...extra }); } catch { /* Lauf schon beendet */ }
  }

  /** Werkzeuge, Ressourcen und Prompts, die KI-Apps nutzen dürfen, solange das Script läuft. */
  return class AITools {
    constructor(name = null) {
      this.name = name ? String(name) : scriptName; // so sieht die KI-App die Werkzeuge
      this._tools = new Map();
      this._resources = new Map();
      this._prompts = new Map();
      this._id = null;
    }

    get isOpen() { return this._id !== null; }

    /** Namen der Werkzeuge */
    get tools() { return [...this._tools.keys()]; }

    /** Namen der Ressourcen */
    get resources() { return [...this._resources.keys()]; }

    /** Namen der Prompts */
    get prompts() { return [...this._prompts.keys()]; }

    /** {name, description, parameters (JSON-Schema), returns (JSON-Schema), readOnly, destructive, run: async (args, call) => Text | Image | Data | Objekt}
     *  readOnly/destructive sind Hinweise für die KI-App (fragt sie vorher nach?); call: isCancelled, onCancel(fn), progress(0–1, Text);
     *  mit returns ist das Ergebnis immer ein Objekt, das die KI-App auch als Daten bekommt */
    add(tool) {
      const t = checkAITool(tool, 'AITools.add');
      t.returns = checkReturns(tool, t.name);
      this._tools.set(t.name, t);
      this._update();
      return this;
    }

    remove(name) {
      if (this._tools.delete(String(name))) this._update();
    }

    /** Inhalt zum Anhängen: {name, title, description, mimeType, read: async (call) => Text | Image | Data | Objekt}; gelesen wird erst auf Anfrage. */
    addResource(resource) {
      const r = checkOffer(resource, 'AITools.addResource');
      if (typeof resource.read !== 'function') throw new TypeError(msg('{0}: „{1}“ braucht eine Funktion {2}.', 'AITools.addResource', r.name, 'read'));
      r.mimeType = resource.mimeType ? String(resource.mimeType) : null;
      r.read = resource.read;
      this._resources.set(r.name, r);
      this._update();
      return this;
    }

    removeResource(name) {
      if (this._resources.delete(String(name))) this._update();
    }

    /** Fertige Anfrage, die der Nutzer auswählt: {name, title, description, arguments: [{name, description, required}],
     *  run: async (args, call) => Text | [{role: "user" | "assistant", content}]}; die Werte in args sind immer Text */
    addPrompt(prompt) {
      const p = checkOffer(prompt, 'AITools.addPrompt');
      if (typeof prompt.run !== 'function') throw new TypeError(msg('{0}: „{1}“ braucht eine Funktion {2}.', 'AITools.addPrompt', p.name, 'run'));
      p.arguments = checkPromptArguments(prompt.arguments, p.name);
      p.run = prompt.run;
      this._prompts.set(p.name, p);
      this._update();
      return this;
    }

    removePrompt(name) {
      if (this._prompts.delete(String(name))) this._update();
    }

    /** Stellt alles Hinzugefügte bereit; das Script läuft dann weiter, bis close(), Script.complete() oder Abbrechen. */
    open() {
      if (this._id) return;
      listen();
      const id = nextId('tools');
      bridge.callSync('tools.open', { id, name: String(this.name ?? ''), ...this._list() });
      this._id = id;
      served.set(id, this);
      // Hält den Lauf offen, bis der Host die Werkzeuge schließt.
      bridge.call('tools.wait', { id }).then(() => this._closed(id), () => this._closed(id));
    }

    close() {
      if (!this._id) return;
      const id = this._id;
      this._closed(id);
      try { bridge.callSync('tools.close', { id }); } catch { /* Lauf schon beendet */ }
    }

    _closed(id) {
      served.delete(id);
      if (this._id === id) this._id = null;
    }

    _list() {
      return {
        tools: [...this._tools.values()].map((t) => ({ name: t.name, description: t.description, parameters: t.parameters, returns: t.returns, readOnly: t.readOnly, destructive: t.destructive })),
        resources: [...this._resources.values()].map((r) => ({ name: r.name, title: r.title, description: r.description, mimeType: r.mimeType })),
        prompts: [...this._prompts.values()].map((p) => ({ name: p.name, title: p.title, description: p.description, arguments: p.arguments })),
      };
    }

    _update() {
      if (this._id) bridge.callSync('tools.update', { id: this._id, ...this._list() });
    }

    async _handle(d) {
      const kind = d.kind ?? 'tool';
      const item = { tool: this._tools, resource: this._resources, prompt: this._prompts }[kind]?.get(d.tool);
      let content = [];
      let extra = {};
      let isError = false;
      try {
        if (!item) throw new Error(kind === 'tool' ? msg('Unbekanntes Werkzeug: {0}', d.tool) : msg('„{0}“ gibt es nicht (mehr).', d.tool));
        const context = callContext(d.call, item.name);
        if (kind === 'resource') {
          extra = { contents: [resourceContent(await item.read(context), item.mimeType)] };
        } else {
          const value = await item.run(d.arguments ?? {}, context);
          if (kind === 'prompt') extra = { messages: promptMessages(value, item.name) };
          else if (item.returns) extra = { structuredContent: structuredResult(value, item) };
          if (kind === 'tool') content = toolContent(extra.structuredContent ?? value);
        }
      } catch (e) {
        isError = true;
        extra = {};
        content = [{ type: 'text', text: e && e.message ? e.message : String(e) }];
        if (item) logCallbackError(bridge, `AITools ${item.name}`, e);
      }
      running.delete(d.call);
      answerCall(d.call, content, isError, extra);
    }
  };
}

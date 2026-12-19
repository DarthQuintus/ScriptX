// AITools – Werkzeuge eines laufenden Scripts für KI-Apps (Claude-App, Claude Code, Codex) über MCP; nur in ScriptX.
// Der Host stellt sie über `scriptx mcp` bereit, solange das Script läuft. Die KI ruft ein Werkzeug auf → Ereignis
// tools.call → das Script rechnet → tools.result. Was ein Werkzeug darf, entscheidet allein das Script.
// Unterwegs: tools.progress (Fortschritt) und das Ereignis tools.cancel (die KI-App will die Antwort nicht mehr).
import { Data } from './data.js';
import { Image } from './image.js';
import { aiImage, checkAITool } from './ai.js';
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

  function answerCall(call, content, isError, structuredContent = null) {
    try { bridge.callSync('tools.result', { call, content, isError, structuredContent }); } catch { /* Lauf schon beendet */ }
  }

  /** Werkzeuge, die KI-Apps aufrufen dürfen, solange das Script läuft. */
  return class AITools {
    constructor(name = null) {
      this.name = name ? String(name) : scriptName; // so sieht die KI-App die Werkzeuge
      this._tools = new Map();
      this._id = null;
    }

    get isOpen() { return this._id !== null; }

    /** Namen der Werkzeuge */
    get tools() { return [...this._tools.keys()]; }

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

    /** Stellt die Werkzeuge bereit; das Script läuft dann weiter, bis close(), Script.complete() oder Abbrechen. */
    open() {
      if (this._id) return;
      listen();
      const id = nextId('tools');
      bridge.callSync('tools.open', { id, name: String(this.name ?? ''), tools: this._list() });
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
      return [...this._tools.values()].map((t) => ({ name: t.name, description: t.description, parameters: t.parameters, returns: t.returns, readOnly: t.readOnly, destructive: t.destructive }));
    }

    _update() {
      if (this._id) bridge.callSync('tools.update', { id: this._id, tools: this._list() });
    }

    async _handle(d) {
      const tool = this._tools.get(d.tool);
      let content;
      let data = null;
      let isError = false;
      try {
        if (!tool) throw new Error(msg('Unbekanntes Werkzeug: {0}', d.tool));
        const value = await tool.run(d.arguments ?? {}, callContext(d.call, tool.name));
        if (tool.returns) data = structuredResult(value, tool);
        content = toolContent(data ?? value);
      } catch (e) {
        isError = true;
        content = [{ type: 'text', text: e && e.message ? e.message : String(e) }];
        if (tool) logCallbackError(bridge, `AITools ${tool.name}`, e);
      }
      running.delete(d.call);
      answerCall(d.call, content, isError, data);
    }
  };
}

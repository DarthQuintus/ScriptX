// AITools – Werkzeuge eines laufenden Scripts für KI-Apps (Claude-App, Claude Code, Codex) über MCP; nur in ScriptX.
// Der Host stellt sie über `scriptx mcp` bereit, solange das Script läuft. Die KI ruft ein Werkzeug auf → Ereignis
// tools.call → das Script rechnet → tools.result. Was ein Werkzeug darf, entscheidet allein das Script.
import { Data } from './data.js';
import { Image } from './image.js';
import { aiImage } from './ai.js';
import { logCallbackError } from './errors.js';
import { msg } from './messages.js';

const TOOL_NAME_PATTERN = /^[A-Za-z0-9_-]{1,64}$/;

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

function checkTool(tool) {
  if (!tool || typeof tool !== 'object') throw new TypeError(msg('AITools.add: Werkzeug muss ein Objekt sein.'));
  const name = String(tool.name ?? '');
  if (!TOOL_NAME_PATTERN.test(name)) throw new TypeError(msg('AITools.add: Ungültiger Name „{0}“ (nur Buchstaben, Ziffern, _ und -, höchstens 64 Zeichen).', name));
  if (typeof tool.run !== 'function') throw new TypeError(msg('AITools.add: „{0}“ braucht eine Funktion run.', name));
  const parameters = tool.parameters ?? { type: 'object', properties: {} };
  if (typeof parameters !== 'object' || parameters.type !== 'object') {
    throw new TypeError(msg('AITools.add: parameters von „{0}“ muss ein JSON-Schema mit type "object" sein.', name));
  }
  return { name, description: String(tool.description ?? ''), parameters: JSON.parse(JSON.stringify(parameters)), run: tool.run };
}

export function createAIToolsClass(bridge, nextId, scriptName) {
  const served = new Map(); // id → AITools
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
  }

  function answerCall(call, content, isError) {
    try { bridge.callSync('tools.result', { call, content, isError }); } catch { /* Lauf schon beendet */ }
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

    /** {name, description, parameters (JSON-Schema), run: async (args) => Text | Image | Data | Objekt} */
    add(tool) {
      const t = checkTool(tool);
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
      return [...this._tools.values()].map((t) => ({ name: t.name, description: t.description, parameters: t.parameters }));
    }

    _update() {
      if (this._id) bridge.callSync('tools.update', { id: this._id, tools: this._list() });
    }

    async _handle(d) {
      const tool = this._tools.get(d.tool);
      let content;
      let isError = false;
      try {
        if (!tool) throw new Error(msg('Unbekanntes Werkzeug: {0}', d.tool));
        content = toolContent(await tool.run(d.arguments ?? {}));
      } catch (e) {
        isError = true;
        content = [{ type: 'text', text: e && e.message ? e.message : String(e) }];
        if (tool) logCallbackError(bridge, `AITools ${tool.name}`, e);
      }
      answerCall(d.call, content, isError);
    }
  };
}

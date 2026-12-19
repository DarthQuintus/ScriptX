// AI – KI-Anfragen über das Abo des Nutzers (nur in ScriptX, in Scriptable gibt es die Klasse nicht).
// Der Host startet das Programm des Anbieters (Mac: Claude Code, Codex; Ollama über den lokalen Dienst; Apple KI im System) und meldet laufenden Text als Ereignis ai.delta.
// Werkzeuge (ai.tools) bekommt nur ein Anbieter, der sie kann (Apple KI); jeder Aufruf kommt als Ereignis ai.tool und läuft im Script.
import { Data } from './data.js';
import { Image, imageBytes } from './image.js';
import { base64Encode } from './encoding.js';
import { logCallbackError } from './errors.js';
import { msg } from './messages.js';
import { normalizeMenuBar } from './menubar.js';

/** Bild für den Host: JPEG oder PNG als Base64. Data muss schon ein Bild enthalten. */
export function aiImage(value) {
  const image = value instanceof Data ? Image.fromData(value) : value;
  if (!(image instanceof Image)) throw new TypeError(msg('AI: Bilder müssen Image oder Data (PNG/JPEG) sein.'));
  const format = image._format === 'jpeg' ? 'jpeg' : 'png';
  const bytes = image._format === format ? image._bytes : imageBytes(image, format);
  return { mediaType: `image/${format}`, data: base64Encode(bytes) };
}

const TOOL_NAME_PATTERN = /^[A-Za-z0-9_-]{1,64}$/;

/** Name eines Werkzeugs (auch einer Ressource oder eines Prompts); `where` steht vor der Fehlermeldung. */
export function checkToolName(value, where) {
  const name = String(value ?? '');
  if (!TOOL_NAME_PATTERN.test(name)) throw new TypeError(msg('{0}: Ungültiger Name „{1}“ (nur Buchstaben, Ziffern, _ und -, höchstens 64 Zeichen).', where, name));
  return name;
}

/** Prüft ein Werkzeug {name, description, parameters (JSON-Schema), run}; `where` steht vor der Fehlermeldung. */
export function checkAITool(tool, where) {
  const hint = (t, key, place) => {
    const v = t[key] ?? null;
    if (v !== null && typeof v !== 'boolean') throw new TypeError(msg('{0}: {1} muss true oder false sein.', place, key));
    return v;
  };
  if (!tool || typeof tool !== 'object') throw new TypeError(msg('{0}: Werkzeug muss ein Objekt sein.', where));
  const name = checkToolName(tool.name, where);
  if (typeof tool.run !== 'function') throw new TypeError(msg('{0}: „{1}“ braucht eine Funktion run.', where, name));
  const parameters = tool.parameters ?? { type: 'object', properties: {} };
  if (typeof parameters !== 'object' || parameters.type !== 'object') {
    throw new TypeError(msg('{0}: parameters von „{1}“ muss ein JSON-Schema mit type "object" sein.', where, name));
  }
  return {
    name, description: String(tool.description ?? ''), parameters: JSON.parse(JSON.stringify(parameters)), run: tool.run,
    readOnly: hint(tool, 'readOnly', where), destructive: hint(tool, 'destructive', where),
  };
}

function checkAITools(list) {
  if (list === null || list === undefined) return [];
  if (!Array.isArray(list)) throw new TypeError(msg('AI.tools muss eine Liste von Werkzeugen sein.'));
  const tools = list.map((t) => checkAITool(t, 'AI.tools'));
  const seen = new Set();
  for (const t of tools) {
    if (seen.has(t.name)) throw new TypeError(msg('AI.tools: Werkzeugname „{0}“ kommt doppelt vor.', t.name));
    seen.add(t.name);
  }
  return tools;
}

/** Rückgabe eines Werkzeugs als Text für die KI: Text bleibt, alles andere wird JSON. */
function aiToolText(value) {
  if (value === undefined || value === null) return '';
  if (typeof value === 'string') return value;
  if (value instanceof Image || value instanceof Data) throw new TypeError(msg('AI: Werkzeuge können der KI nur Text oder JSON zurückgeben.'));
  if (typeof value !== 'object') return String(value);
  return JSON.stringify(value);
}

export function createAIClass(bridge, nextId) {
  const active = new Map(); // id der laufenden Anfrage → Gespräch
  let listening = false;

  function listen() {
    if (listening) return;
    listening = true;
    bridge.on('ai.delta', (d) => {
      const ai = d && active.get(d.id);
      if (!ai) return;
      ai._text += d.text;
      if (typeof ai.onText !== 'function') return;
      try {
        ai.onText(d.text, ai._text);
      } catch (e) {
        logCallbackError(bridge, 'AI.onText', e);
      }
    });
    // Die KI ruft ein Werkzeug des Scripts auf (nur Anbieter, die das können, z. B. Apple KI)
    bridge.on('ai.tool', async (d) => {
      if (!d) return;
      const ai = active.get(d.id);
      const tool = ai && ai._tools.find((t) => t.name === d.tool);
      let text;
      let isError = false;
      try {
        if (!tool) throw new Error(msg('Unbekanntes Werkzeug: {0}', d.tool));
        text = aiToolText(await tool.run(d.arguments ?? {}));
      } catch (e) {
        isError = true;
        text = e && e.message ? e.message : String(e);
        if (tool) logCallbackError(bridge, `AI.tools ${tool.name}`, e);
      }
      try { bridge.callSync('ai.toolResult', { call: d.call, text, isError }); } catch { /* Lauf schon beendet */ }
    });
  }

  /** Ein Gespräch: Jedes weitere ask() ist eine Rückfrage mit dem bisherigen Verlauf. */
  return class AI {
    constructor(provider = null) {
      // null = der in ScriptX gewählte Anbieter; nach der ersten Antwort steht hier, wer geantwortet hat.
      this.provider = provider ? String(provider) : null;
      this._chosen = this.provider === null;
      this.instructions = null; // Regeln für das ganze Gespräch
      this.model = null; // z. B. "sonnet", "opus"; null = Voreinstellung des Abos
      this.onText = null; // (neuerText, gesamterText) während der Antwort
      this.limits = null; // Abo-Verbrauch nach der letzten Antwort
      this.tools = []; // [{name, description, parameters (JSON-Schema), run}] – nur Anbieter mit tools: true (Apple KI)
      this._tools = [];
      this._session = null;
      this._request = null;
      this._text = '';
    }

    get isBusy() { return this._request !== null; }

    async ask(prompt, images = []) {
      if (this._request) throw new Error(msg('AI: Es läuft schon eine Anfrage.'));
      const text = String(prompt ?? '');
      if (!text.trim()) throw new TypeError(msg('AI: Die Anfrage ist leer.'));
      const list = (Array.isArray(images) ? images : [images]).map(aiImage);
      const tools = checkAITools(this.tools);
      const id = nextId('ai');
      listen();
      this._request = id;
      this._text = '';
      this._tools = tools;
      active.set(id, this);
      try {
        const r = await bridge.call('ai.ask', {
          id, provider: this.provider, prompt: text, images: list,
          instructions: this.instructions === null ? null : String(this.instructions),
          model: this.model === null ? null : String(this.model),
          session: this._session,
          tools: tools.map((t) => ({ name: t.name, description: t.description, parameters: t.parameters })),
        });
        this._session = r.session ?? null;
        this.limits = r.limits ?? null;
        // Rückfragen bleiben beim selben Anbieter, auch wenn inzwischen ein anderer gewählt ist
        if (r.provider) this.provider = r.provider;
        return r.text;
      } finally {
        active.delete(id);
        this._request = null;
      }
    }

    /** Bricht die laufende Anfrage ab; ask() schlägt dann mit code "cancelled" fehl. */
    cancel() {
      if (this._request) bridge.callSync('ai.cancel', { id: this._request });
    }

    /** Vergisst den Verlauf: Das nächste ask() beginnt ein neues Gespräch. */
    reset() {
      this._session = null;
      if (this._chosen) this.provider = null;
    }

    /** Anbieter mit Zustand: [{id, name, available, plan, reason, preferred, models, tools}]; preferred = in ScriptX gewählt, tools = kann Werkzeuge aufrufen */
    static async providers() {
      return (await bridge.call('ai.providers')).providers;
    }
  };
}

/** Globales ScriptX-Objekt: Daran erkennt ein Script, dass es in ScriptX läuft (typeof ScriptX !== "undefined"). */
export function createScriptXInfo(bridge, run = null) {
  const info = bridge.info();
  return Object.freeze({
    version: info.hostVersion ?? null,
    platform: info.platform,
    supports: (feature) => bridge.supports(String(feature)),
    /** Text und Menü für die Menüleiste (wirkt, wenn das Script dort läuft: config.runsInMenuBar). */
    setMenuBar: (menu) => { if (run) run.output.menuBar = normalizeMenuBar(menu); },
  });
}

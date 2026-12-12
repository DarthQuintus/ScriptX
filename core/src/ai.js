// AI – KI-Anfragen über das Abo des Nutzers (nur in ScriptX, in Scriptable gibt es die Klasse nicht).
// Der Host startet das Programm des Anbieters (Mac: Claude Code, Codex; Ollama über den lokalen Dienst) und meldet laufenden Text als Ereignis ai.delta.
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
      const id = nextId('ai');
      listen();
      this._request = id;
      this._text = '';
      active.set(id, this);
      try {
        const r = await bridge.call('ai.ask', {
          id, provider: this.provider, prompt: text, images: list,
          instructions: this.instructions === null ? null : String(this.instructions),
          model: this.model === null ? null : String(this.model),
          session: this._session,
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

    /** Anbieter mit Zustand: [{id, name, available, plan, reason, preferred}]; preferred = in ScriptX gewählt */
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

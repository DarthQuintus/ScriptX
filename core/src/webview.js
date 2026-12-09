// WebView wie in Scriptable, über web.* im Host. Jede WebView hat eine id; der Host legt sie beim ersten Aufruf an.
// shouldAllowRequest: Der Host meldet Navigationen als Ereignis web.request, der Kern antwortet mit web.allowRequest.
import { logCallbackError } from './errors.js';

function filePathOf(fileURL) {
  const s = String(fileURL);
  if (!s.startsWith('file://')) return s;
  return decodeURIComponent(s.replace(/^file:\/\/(localhost)?/, ''));
}

export function createWebViewClass(bridge, nextId) {
  const views = new Map();
  let listening = false;

  function listen() {
    if (listening) return;
    listening = true;
    bridge.on('web.request', (d) => {
      const wv = d && views.get(d.id);
      let allow = true;
      if (wv && typeof wv.shouldAllowRequest === 'function') {
        try {
          const req = { url: d.url, method: d.method || 'GET', headers: d.headers || {}, body: null, navigationType: d.navigationType || 'other' };
          allow = wv.shouldAllowRequest(req) !== false;
        } catch (e) {
          logCallbackError(bridge, 'WebView.shouldAllowRequest', e);
        }
      }
      try {
        bridge.callSync('web.allowRequest', { id: d.id, requestId: d.requestId, allow });
      } catch { /* Lauf beendet – der Host entscheidet selbst */ }
    });
  }

  class WebView {
    constructor() {
      this.shouldAllowRequest = null;
      this._id = nextId('w');
      this._loading = null;
      views.set(this._id, this);
      listen();
    }

    _intercept() { return typeof this.shouldAllowRequest === 'function'; }

    _load(params) {
      const p = bridge.call('web.load', { id: this._id, intercept: this._intercept(), ...params }).then(() => undefined);
      this._loading = p.catch(() => undefined);
      return p;
    }

    loadURL(url) { return this._load({ url: String(url) }); }
    loadHTML(html, baseURL) {
      return this._load({ html: String(html ?? ''), baseURL: baseURL === undefined || baseURL === null ? null : String(baseURL) });
    }
    loadFile(fileURL) { return this._load({ file: filePathOf(fileURL) }); }
    loadRequest(request) {
      const r = request || {};
      return this._load({ url: String(r.url), method: r.method || 'GET', headers: r.headers || {} });
    }

    async evaluateJavaScript(javaScript, useCallback = false) {
      const r = await bridge.call('web.evaluate', { id: this._id, js: String(javaScript), useCallback: !!useCallback });
      return r ? r.result : null;
    }

    getHTML() { return this.evaluateJavaScript('document.documentElement.outerHTML', false); }

    waitForLoad() { return this._loading || Promise.resolve(); }

    async present(fullscreen = false) {
      await bridge.call('web.present', { id: this._id, fullscreen: !!fullscreen, intercept: this._intercept() });
    }

    static async loadHTML(html, baseURL, preferredSize, fullscreen = false) {
      const wv = new WebView();
      await wv.loadHTML(html, baseURL);
      return wv.present(fullscreen);
    }

    static async loadFile(fileURL, preferredSize, fullscreen = false) {
      const wv = new WebView();
      await wv.loadFile(fileURL);
      return wv.present(fullscreen);
    }

    static async loadURL(url, preferredSize, fullscreen = false) {
      const wv = new WebView();
      await wv.loadURL(url);
      return wv.present(fullscreen);
    }
  }
  return WebView;
}

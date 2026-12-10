// CallbackURL (x-callback-url) wie in Scriptable. Der Host hängt x-success/x-error/x-cancel an und wartet auf den Rücksprung.

export function createCallbackURLClass(bridge) {
  return class CallbackURL {
    constructor(baseURL) {
      this._base = String(baseURL);
      this._params = [];
    }

    addParameter(name, value) {
      this._params.push([String(name), String(value)]);
    }

    getURL() {
      if (!this._params.length) return this._base;
      const query = this._params.map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`).join('&');
      return this._base + (this._base.includes('?') ? '&' : '?') + query;
    }

    /** Erfüllt sich mit den Antwort-Parametern, sobald die andere App zurückspringt. */
    async open() {
      const r = await bridge.call('sys.callbackURL', { url: this.getURL() });
      return r.parameters;
    }
  };
}

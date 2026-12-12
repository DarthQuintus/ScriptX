// Bridge: einzige Stelle, an der der Kern mit dem Host spricht (Format siehe docs/host-api.md).
import { HOST_API_VERSION, HOST_CALLS } from './host-api.js';
import { HostError, UnsupportedError, fromWire } from './errors.js';
import { msg } from './messages.js';

/**
 * @param {{callSync(req: string): string, post(req: string): void, onMessage(fn: (msg: string) => void): void}} transport
 */
export function createBridge(transport) {
  let nextId = 1;
  let info = null;
  const pending = new Map();
  const listeners = new Map();

  transport.onMessage((raw) => {
    const msg = JSON.parse(raw);
    if (msg.event) {
      for (const fn of listeners.get(msg.event) || []) fn(msg.data);
      return;
    }
    const p = pending.get(msg.id);
    if (!p) return;
    pending.delete(msg.id);
    if (msg.ok) p.resolve(msg.result);
    else p.reject(fromWire(msg.error, p.name));
  });

  function spec(name, mode) {
    const s = HOST_CALLS[name];
    if (!s) throw new HostError('unknown_call', msg('Unbekannter Host-Aufruf: {0}', name), name);
    if (s.mode !== mode) {
      throw new HostError('wrong_mode', s.mode === 'sync' ? msg('{0} ist synchron (callSync).', name) : msg('{0} ist asynchron (call).', name), name);
    }
    if (s.cap) {
      const i = getInfo();
      if (!i.capabilities.includes(s.cap)) throw new UnsupportedError(name, i.platform);
    }
    return s;
  }

  function send(name, params) {
    const res = JSON.parse(transport.callSync(JSON.stringify({ v: HOST_API_VERSION, name, params })));
    if (!res.ok) throw fromWire(res.error, name);
    return res.result;
  }

  function getInfo() {
    if (info) return info;
    const i = send('host.info', {});
    if (i.apiVersion !== HOST_API_VERSION) {
      throw new HostError('version_mismatch', msg('Host spricht Schnittstelle v{0}, Kern erwartet v{1}.', i.apiVersion, HOST_API_VERSION), 'host.info');
    }
    info = i;
    return info;
  }

  function callSync(name, params = {}) {
    if (name === 'host.info') return getInfo();
    spec(name, 'sync');
    return send(name, params);
  }

  function call(name, params = {}) {
    try {
      spec(name, 'async');
    } catch (e) {
      return Promise.reject(e);
    }
    const id = nextId++;
    return new Promise((resolve, reject) => {
      pending.set(id, { resolve, reject, name });
      transport.post(JSON.stringify({ v: HOST_API_VERSION, id, name, params }));
    });
  }

  function on(event, fn) {
    if (!listeners.has(event)) listeners.set(event, []);
    listeners.get(event).push(fn);
    return () => {
      const list = listeners.get(event);
      const i = list.indexOf(fn);
      if (i >= 0) list.splice(i, 1);
    };
  }

  function supports(cap) {
    return getInfo().capabilities.includes(cap);
  }

  return { call, callSync, on, info: getInfo, supports };
}

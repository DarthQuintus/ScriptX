// Fehlerklassen des Kerns. Hosts senden {code, message}; daraus werden hier echte Error-Objekte.
import { msg } from './messages.js';

export class HostError extends Error {
  constructor(code, message, call = null) {
    super(message);
    this.name = 'HostError';
    this.code = code;
    this.call = call;
  }
}

export class UnsupportedError extends HostError {
  constructor(feature, platform) {
    super('unsupported', msg('{0} wird auf {1} nicht unterstützt.', feature, platform), feature);
    this.name = 'UnsupportedError';
    this.feature = feature;
    this.platform = platform;
  }
}

export function fromWire(error, call) {
  const e = error || {};
  if (e.code === 'unsupported') return new UnsupportedError(e.feature || call, e.platform || msg('dieser Plattform'));
  return new HostError(e.code || 'host_error', e.message || msg('Unbekannter Host-Fehler'), call);
}

/** Fehler aus einem Rückruf des Scripts (onSelect, onTap, shouldAllowRequest …) in der Konsole melden statt verschlucken. */
export function logCallbackError(bridge, where, e) {
  const text = `${where}: ${e && e.name ? `${e.name}: ${e.message}` : String(e)}`;
  try { bridge.callSync('log.write', { level: 'error', text }); } catch { /* Lauf schon beendet */ }
}

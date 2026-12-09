// Fehlerklassen des Kerns. Hosts senden {code, message}; daraus werden hier echte Error-Objekte.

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
    super('unsupported', `${feature} wird auf ${platform} nicht unterstützt.`, feature);
    this.name = 'UnsupportedError';
    this.feature = feature;
    this.platform = platform;
  }
}

export function fromWire(error, call) {
  const e = error || {};
  if (e.code === 'unsupported') return new UnsupportedError(e.feature || call, e.platform || 'dieser Plattform');
  return new HostError(e.code || 'host_error', e.message || 'Unbekannter Host-Fehler', call);
}

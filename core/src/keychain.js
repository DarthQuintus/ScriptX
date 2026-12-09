// Keychain wie in Scriptable (synchron). Achtung: Der Schlüsselbund wird zwischen Geräten nicht abgeglichen.
import { HostError } from './errors.js';

export function createKeychain(bridge) {
  return {
    contains(key) { return bridge.callSync('secret.contains', { key: String(key) }).exists; },
    set(key, value) { bridge.callSync('secret.set', { key: String(key), value: String(value) }); },
    get(key) {
      try {
        return bridge.callSync('secret.get', { key: String(key) }).value;
      } catch (e) {
        if (e && e.code === 'not_found') throw new HostError('not_found', `Kein Eintrag im Schlüsselbund für „${key}“.`, 'Keychain.get');
        throw e;
      }
    },
    remove(key) { bridge.callSync('secret.remove', { key: String(key) }); },
  };
}

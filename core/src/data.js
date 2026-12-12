// Data wie in Scriptable: Bytes, intern als Uint8Array.
import { utf8Encode, utf8Decode, base64Encode, base64Decode } from './encoding.js';
import { NotImplementedError } from './stubs.js';
import { msg } from './messages.js';

export class Data {
  constructor(bytes) {
    this._bytes = bytes instanceof Uint8Array ? bytes : Uint8Array.from(bytes || []);
  }

  toRawString() { return utf8Decode(this._bytes); }
  toBase64String() { return base64Encode(this._bytes); }
  getBytes() { return Array.from(this._bytes); }
  get length() { return this._bytes.length; }

  static fromString(string) { return new Data(utf8Encode(String(string))); }
  static fromBase64String(base64String) {
    try {
      return new Data(base64Decode(base64String));
    } catch {
      return null; // Scriptable liefert bei ungültigem Base64 null
    }
  }
  static fromBytes(bytes) { return new Data(Uint8Array.from(bytes, (b) => b & 0xff)); }
  static fromJPEG() { throw new NotImplementedError(msg('{0} (braucht Image)', 'Data.fromJPEG'), 3); }
  static fromPNG() { throw new NotImplementedError(msg('{0} (braucht Image)', 'Data.fromPNG'), 3); }
}

/** Data.fromFile braucht den Host; wird in api.js mit der Bridge verbunden. */
export function attachDataFile(bridge) {
  Data.fromFile = (filePath) => {
    try {
      return new Data(base64Decode(bridge.callSync('fs.read', { path: String(filePath), encoding: 'base64' }).data));
    } catch (e) {
      if (e && e.code === 'not_found') return null;
      throw e;
    }
  };
}

// UTF-8 und Base64 ohne TextEncoder/atob: JSContext (Mac) und libjavascriptcoregtk (Linux) haben beides nicht.
import { msg } from './messages.js';

export function utf8Encode(str) {
  const out = [];
  for (let i = 0; i < str.length; i++) {
    let c = str.codePointAt(i);
    if (c > 0xffff) i++;
    else if (c >= 0xd800 && c <= 0xdfff) c = 0xfffd; // einzelnes Surrogat → Ersatzzeichen (wie TextEncoder)
    if (c < 0x80) out.push(c);
    else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
    else if (c < 0x10000) out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    else out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
  }
  return Uint8Array.from(out);
}

export function utf8Decode(bytes) {
  const cps = [];
  const n = bytes.length;
  let i = 0;
  while (i < n) {
    const x = bytes[i];
    if (x < 0x80) { cps.push(x); i++; continue; }
    let need, cp, min;
    if ((x & 0xe0) === 0xc0) { need = 1; cp = x & 0x1f; min = 0x80; }
    else if ((x & 0xf0) === 0xe0) { need = 2; cp = x & 0x0f; min = 0x800; }
    else if ((x & 0xf8) === 0xf0) { need = 3; cp = x & 0x07; min = 0x10000; }
    else { cps.push(0xfffd); i++; continue; }
    let j = 1;
    for (; j <= need; j++) {
      const y = bytes[i + j];
      if (y === undefined || (y & 0xc0) !== 0x80) break;
      cp = (cp << 6) | (y & 0x3f);
    }
    if (j <= need) { cps.push(0xfffd); i += j; continue; }
    if (cp < min || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff)) cp = 0xfffd;
    cps.push(cp);
    i += need + 1;
  }
  let s = '';
  for (let k = 0; k < cps.length; k += 4096) s += String.fromCodePoint(...cps.slice(k, k + 4096));
  return s;
}

const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
const LOOKUP = {};
for (let i = 0; i < 64; i++) LOOKUP[ALPHABET[i]] = i;
LOOKUP['-'] = 62; // URL-sichere Variante
LOOKUP['_'] = 63;

export function base64Encode(bytes) {
  const A = ALPHABET;
  const parts = [];
  let i = 0;
  for (; i + 2 < bytes.length; i += 3) {
    const n = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
    parts.push(A[(n >> 18) & 63] + A[(n >> 12) & 63] + A[(n >> 6) & 63] + A[n & 63]);
  }
  const rest = bytes.length - i;
  if (rest === 1) {
    const n = bytes[i] << 16;
    parts.push(A[(n >> 18) & 63] + A[(n >> 12) & 63] + '==');
  } else if (rest === 2) {
    const n = (bytes[i] << 16) | (bytes[i + 1] << 8);
    parts.push(A[(n >> 18) & 63] + A[(n >> 12) & 63] + A[(n >> 6) & 63] + '=');
  }
  return parts.join('');
}

export function base64Decode(str) {
  const clean = String(str).replace(/[\s=]/g, '');
  if (/[^A-Za-z0-9+/\-_]/.test(clean) || clean.length % 4 === 1) throw new TypeError(msg('Ungültiges Base64'));
  const out = new Uint8Array(Math.floor((clean.length * 3) / 4));
  let o = 0, buf = 0, bits = 0;
  for (let i = 0; i < clean.length; i++) {
    buf = ((buf << 6) | LOOKUP[clean[i]]) & 0x3fff;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out[o++] = (buf >> bits) & 0xff;
    }
  }
  return out;
}

function invalidCharacter(text) {
  const e = new Error(text);
  e.name = 'InvalidCharacterError'; // wie die DOMException im Browser
  return e;
}

/** Globales btoa() wie im Browser: jedes Zeichen ist ein Byte, Zeichen über U+00FF sind ein Fehler. */
export function binaryToBase64(value) {
  const str = String(value);
  const bytes = new Uint8Array(str.length);
  for (let i = 0; i < str.length; i++) {
    const c = str.charCodeAt(i);
    if (c > 0xff) throw invalidCharacter(msg('btoa: Der Text enthält Zeichen außerhalb von Latin-1. Für beliebigen Text Data.fromString(text).toBase64String() verwenden.'));
    bytes[i] = c;
  }
  return base64Encode(bytes);
}

/** Globales atob() wie im Browser: strenger als base64Decode (keine URL-sichere Variante, Auffüllung muss stimmen). */
export function base64ToBinary(value) {
  let str = String(value).replace(/[\t\n\f\r ]/g, '');
  if (str.length % 4 === 0) str = str.replace(/={1,2}$/, '');
  if (/[^A-Za-z0-9+/]/.test(str) || str.length % 4 === 1) throw invalidCharacter(msg('atob: Ungültiges Base64'));
  const bytes = base64Decode(str);
  const parts = [];
  for (let i = 0; i < bytes.length; i += 4096) parts.push(String.fromCharCode(...bytes.subarray(i, i + 4096)));
  return parts.join('');
}

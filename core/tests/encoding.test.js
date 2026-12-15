import { test, eq, ok, throws } from './harness.js';
import { utf8Encode, utf8Decode, base64Encode, base64Decode, binaryToBase64, base64ToBinary } from '../src/encoding.js';

const bytes = (b) => Array.from(b);

test('UTF-8: ASCII, Umlaute, Emoji hin und zurück', () => {
  for (const s of ['', 'abc', 'Grüße aus Köln', '🎉 ok', '日本語', '\u0000\u007f\u0080߿ࠀ￿']) {
    eq(utf8Decode(utf8Encode(s)), s, s);
  }
  eq(bytes(utf8Encode('ü')), [0xc3, 0xbc]);
  eq(bytes(utf8Encode('🎉')), [0xf0, 0x9f, 0x8e, 0x89]);
});

test('UTF-8: einzelnes Surrogat → Ersatzzeichen', () => {
  eq(bytes(utf8Encode('\ud800')), [0xef, 0xbf, 0xbd]);
});

test('UTF-8: ungültige Bytes → Ersatzzeichen', () => {
  eq(utf8Decode(Uint8Array.from([0x61, 0xff, 0x62])), 'a�b');
  eq(utf8Decode(Uint8Array.from([0xc3])), '�'); // abgeschnitten
  eq(utf8Decode(Uint8Array.from([0xe2, 0x28, 0xa1])), '�(�');
  eq(utf8Decode(Uint8Array.from([0xc0, 0x80])), '�'); // überlange Kodierung
});

test('Base64: Testvektoren aus RFC 4648', () => {
  const v = { '': '', f: 'Zg==', fo: 'Zm8=', foo: 'Zm9v', foob: 'Zm9vYg==', fooba: 'Zm9vYmE=', foobar: 'Zm9vYmFy' };
  for (const [plain, enc] of Object.entries(v)) {
    eq(base64Encode(utf8Encode(plain)), enc, plain);
    eq(utf8Decode(base64Decode(enc)), plain, enc);
  }
});

test('Base64: alle Bytewerte, URL-sicher, Leerraum', () => {
  const all = Uint8Array.from({ length: 256 }, (_, i) => i);
  eq(bytes(base64Decode(base64Encode(all))), bytes(all));
  eq(bytes(base64Decode('-_8')), [0xfb, 0xff]);
  eq(utf8Decode(base64Decode('Zm9v\nYmFy')), 'foobar');
  throws(() => base64Decode('Zm9v*'));
});

test('btoa/atob: wie im Browser', () => {
  eq(binaryToBase64('user:pass'), 'dXNlcjpwYXNz');
  eq(binaryToBase64('ü'), '/A=='); // Latin-1, nicht UTF-8
  eq([binaryToBase64(''), binaryToBase64(12), binaryToBase64(null)], ['', 'MTI=', 'bnVsbA==']);
  eq([base64ToBinary('dXNl\ncjpwYXNz'), base64ToBinary('/A'), base64ToBinary('/A==')], ['user:pass', 'ü', 'ü']);
  const long = Array.from({ length: 20000 }, (_, i) => String.fromCharCode(i % 256)).join('');
  ok(base64ToBinary(binaryToBase64(long)) === long);
  const name = (fn) => { try { fn(); return null; } catch (e) { return e.name; } };
  eq(name(() => binaryToBase64('€')), 'InvalidCharacterError');
  for (const bad of ['Zm9v*', 'Z', 'Zg=', 'Zg===', '=', '-_8=']) eq(name(() => base64ToBinary(bad)), 'InvalidCharacterError', bad);
});

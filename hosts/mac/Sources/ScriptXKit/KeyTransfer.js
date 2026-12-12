// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: deep-gray; icon-glyph: key;

// ScriptX: Schlüssel vom iPad auf den Mac übertragen.
// Läuft in Scriptable auf iPhone oder iPad. Es sucht in deinen Scripts nach Keychain-Schlüsseln, verschlüsselt ihre Werte
// mit einem Passwort und legt sie als Datei in diesen Ordner (iCloud Drive). ScriptX auf dem Mac liest die Datei ein und löscht sie.
// Format: PBKDF2-HMAC-SHA256 (Schlüssel), HMAC-SHA256 im Zählermodus (Verschlüsselung), HMAC-SHA256 (Prüfsumme).

const SXK_FILE = 'ScriptX-Schluessel.sxkeys';
const SXK_ITERATIONS = 20000;

const SXK_DE = typeof Device === 'undefined' || String(Device.language()).startsWith('de');
const SXK_T = SXK_DE ? {
  title: 'Schlüssel an ScriptX übertragen',
  found: (n, list) => n ? `Gefunden in deinen Scripts (${n}): ${list}` : 'In deinen Scripts wurden keine Keychain-Schlüssel gefunden.',
  more: 'Weitere Schlüssel (Namen, mit Komma getrennt)',
  password: 'Passwort (mind. 6 Zeichen)',
  repeat: 'Passwort wiederholen',
  go: 'Übertragen', cancel: 'Abbrechen',
  mismatch: 'Die Passwörter stimmen nicht überein oder sind zu kurz.',
  none: 'Keiner der Schlüssel ist in Scriptable gespeichert. Es wurde nichts übertragen.',
  done: (n) => `${n} Schlüssel liegen verschlüsselt in „${SXK_FILE}“.\n\nAuf dem Mac: ScriptX › Einstellungen › Schlüsselbund › Vom iPad übertragen – dort das Passwort eingeben. Danach wird die Datei gelöscht.`,
  ok: 'OK',
} : {
  title: 'Transfer keys to ScriptX',
  found: (n, list) => n ? `Found in your scripts (${n}): ${list}` : 'No Keychain keys were found in your scripts.',
  more: 'More keys (names, separated by commas)',
  password: 'Password (at least 6 characters)',
  repeat: 'Repeat password',
  go: 'Transfer', cancel: 'Cancel',
  mismatch: 'The passwords don’t match or are too short.',
  none: 'None of these keys is stored in Scriptable. Nothing was transferred.',
  done: (n) => `${n} keys are stored encrypted in “${SXK_FILE}”.\n\nOn the Mac: ScriptX › Settings › Keychain › Transfer from iPad – enter the password there. The file is deleted afterwards.`,
  ok: 'OK',
};

// MARK: SHA-256, HMAC, PBKDF2 (ohne fremde Bibliotheken; Scriptable hat keine Kryptografie)

const SXK_K = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];
const SXK_IV = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
const SXK_W = new Array(64);

// Ein Block (16 Wörter) in den Zustand H (8 Wörter) einrechnen; liefert den neuen Zustand.
function sxkCompress(H, block) {
  const w = SXK_W;
  for (let i = 0; i < 16; i++) w[i] = block[i] | 0;
  for (let i = 16; i < 64; i++) {
    const a = w[i - 15], b = w[i - 2];
    const s0 = ((a >>> 7) | (a << 25)) ^ ((a >>> 18) | (a << 14)) ^ (a >>> 3);
    const s1 = ((b >>> 17) | (b << 15)) ^ ((b >>> 19) | (b << 13)) ^ (b >>> 10);
    w[i] = (w[i - 16] + s0 + w[i - 7] + s1) | 0;
  }
  let a = H[0], b = H[1], c = H[2], d = H[3], e = H[4], f = H[5], g = H[6], h = H[7];
  for (let i = 0; i < 64; i++) {
    const S1 = ((e >>> 6) | (e << 26)) ^ ((e >>> 11) | (e << 21)) ^ ((e >>> 25) | (e << 7));
    const t1 = (h + S1 + ((e & f) ^ (~e & g)) + SXK_K[i] + w[i]) | 0;
    const S0 = ((a >>> 2) | (a << 30)) ^ ((a >>> 13) | (a << 19)) ^ ((a >>> 22) | (a << 10));
    const t2 = (S0 + ((a & b) ^ (a & c) ^ (b & c))) | 0;
    h = g; g = f; f = e; e = (d + t1) | 0; d = c; c = b; b = a; a = (t1 + t2) | 0;
  }
  return [(H[0] + a) | 0, (H[1] + b) | 0, (H[2] + c) | 0, (H[3] + d) | 0,
          (H[4] + e) | 0, (H[5] + f) | 0, (H[6] + g) | 0, (H[7] + h) | 0];
}

// SHA-256 über Bytes, beginnend mit Zustand `state` nach `prefixLength` schon eingerechneten Bytes; liefert 8 Wörter.
function sxkHashFrom(state, prefixLength, bytes) {
  const total = prefixLength + bytes.length;
  const padded = bytes.slice();
  padded.push(0x80);
  while ((prefixLength + padded.length) % 64 !== 56) padded.push(0);
  const bits = total * 8;
  const high = Math.floor(bits / 0x100000000), low = bits >>> 0;
  padded.push((high >>> 24) & 255, (high >>> 16) & 255, (high >>> 8) & 255, high & 255,
              (low >>> 24) & 255, (low >>> 16) & 255, (low >>> 8) & 255, low & 255);
  let H = state;
  const block = new Array(16);
  for (let i = 0; i < padded.length; i += 64) {
    for (let j = 0; j < 16; j++) {
      const k = i + j * 4;
      block[j] = (padded[k] << 24) | (padded[k + 1] << 16) | (padded[k + 2] << 8) | padded[k + 3];
    }
    H = sxkCompress(H, block);
  }
  return H;
}

function sxkWordsToBytes(words) {
  const out = [];
  for (const w of words) out.push((w >>> 24) & 255, (w >>> 16) & 255, (w >>> 8) & 255, w & 255);
  return out;
}

function sxkSha256(bytes) { return sxkWordsToBytes(sxkHashFrom(SXK_IV, 0, bytes)); }

// HMAC-SHA256 mit vorberechneten Zuständen für innen und außen.
function sxkHmacKey(key) {
  let k = key.length > 64 ? sxkSha256(key) : key.slice();
  while (k.length < 64) k.push(0);
  const block = (pad) => {
    const b = new Array(16);
    for (let j = 0; j < 16; j++) {
      b[j] = ((k[j * 4] ^ pad) << 24) | ((k[j * 4 + 1] ^ pad) << 16) | ((k[j * 4 + 2] ^ pad) << 8) | (k[j * 4 + 3] ^ pad);
    }
    return b;
  };
  return { inner: sxkCompress(SXK_IV, block(0x36)), outer: sxkCompress(SXK_IV, block(0x5c)) };
}

function sxkHmac(hk, bytes) {
  const inner = sxkHashFrom(hk.inner, 64, bytes);
  return sxkWordsToBytes(sxkHashFrom(hk.outer, 64, sxkWordsToBytes(inner)));
}

// HMAC über genau 32 Bytes (8 Wörter) – der schnelle Weg für die PBKDF2-Runden.
function sxkHmac32(hk, words) {
  const inner = sxkCompress(hk.inner, words.concat([0x80000000, 0, 0, 0, 0, 0, 0, 768]));
  return sxkCompress(hk.outer, inner.concat([0x80000000, 0, 0, 0, 0, 0, 0, 768]));
}

function sxkPbkdf2(password, salt, iterations, length) {
  const hk = sxkHmacKey(password);
  const out = [];
  for (let block = 1; out.length < length; block++) {
    let u = sxkHashFrom(hk.inner, 64, salt.concat([(block >>> 24) & 255, (block >>> 16) & 255, (block >>> 8) & 255, block & 255]));
    u = sxkHashFrom(hk.outer, 64, sxkWordsToBytes(u));
    const t = u.slice();
    for (let i = 1; i < iterations; i++) {
      u = sxkHmac32(hk, u);
      for (let j = 0; j < 8; j++) t[j] ^= u[j];
    }
    out.push(...sxkWordsToBytes(t));
  }
  return out.slice(0, length);
}

// Verschlüsselt ein Objekt {Name: Wert}. `salt` = 16 Bytes, zufällig.
function sxkEncrypt(values, password, salt, iterations = SXK_ITERATIONS) {
  const keys = sxkPbkdf2(Array.from(Data.fromString(password).getBytes()), salt, iterations, 64);
  const enc = sxkHmacKey(keys.slice(0, 32)), mac = sxkHmacKey(keys.slice(32));
  const plain = Array.from(Data.fromString(JSON.stringify(values)).getBytes());
  const cipher = [];
  for (let i = 0; i * 32 < plain.length; i++) {
    const stream = sxkHmac(enc, salt.concat([(i >>> 24) & 255, (i >>> 16) & 255, (i >>> 8) & 255, i & 255]));
    for (let j = 0; j < 32 && i * 32 + j < plain.length; j++) cipher.push(plain[i * 32 + j] ^ stream[j]);
  }
  const b64 = (bytes) => Data.fromBytes(bytes).toBase64String();
  return {
    format: 'scriptx-keys', version: 1, kdf: 'pbkdf2-sha256', iterations,
    salt: b64(salt), data: b64(cipher), mac: b64(sxkHmac(mac, salt.concat(cipher))),
  };
}

function sxkRandomSalt() {
  // UUID.string() ist in Scriptable kryptografisch zufällig (122 Bit); zwei davon ergeben 16 Bytes Salz.
  const hex = (UUID.string() + UUID.string()).replace(/-/g, '');
  const out = [];
  for (let i = 0; out.length < 16; i += 4) out.push(parseInt(hex.substr(i, 2), 16) ^ parseInt(hex.substr(i + 2, 2), 16));
  return out;
}

// MARK: Ablauf in Scriptable

function sxkKeysInScripts(fm, dir) {
  const found = new Set();
  const pattern = /Keychain\s*\.\s*(?:get|contains|set)\s*\(\s*(["'`])([^"'`\n]+)\1/g;
  for (const name of fm.listContents(dir)) {
    if (!name.endsWith('.js') || name.startsWith('.')) continue;
    let text;
    try { text = fm.readString(fm.joinPath(dir, name)); } catch (e) { continue; }
    if (typeof text !== 'string') continue;
    for (const m of text.matchAll(pattern)) found.add(m[2]);
  }
  return [...found].sort();
}

async function sxkMain() {
  const fm = FileManager.iCloud();
  const dir = fm.documentsDirectory();
  for (const name of fm.listContents(dir)) {
    if (name.endsWith('.js')) {
      try { await fm.downloadFileFromiCloud(fm.joinPath(dir, name)); } catch (e) { /* lokal reicht */ }
    }
  }
  const scanned = sxkKeysInScripts(fm, dir).filter((k) => Keychain.contains(k));

  const ask = new Alert();
  ask.title = SXK_T.title;
  ask.message = SXK_T.found(scanned.length, scanned.join(', '));
  ask.addTextField(SXK_T.more, '');
  ask.addSecureTextField(SXK_T.password, '');
  ask.addSecureTextField(SXK_T.repeat, '');
  ask.addAction(SXK_T.go);
  ask.addCancelAction(SXK_T.cancel);
  if ((await ask.present()) === -1) return;

  const password = ask.textFieldValue(1);
  if (password.length < 6 || password !== ask.textFieldValue(2)) {
    const e = new Alert(); e.message = SXK_T.mismatch; e.addAction(SXK_T.ok); await e.present();
    return;
  }
  const extra = ask.textFieldValue(0).split(',').map((s) => s.trim()).filter(Boolean);
  const values = {};
  for (const k of new Set(scanned.concat(extra))) {
    if (Keychain.contains(k)) values[k] = Keychain.get(k);
  }
  const count = Object.keys(values).length;
  const result = new Alert();
  if (count === 0) {
    result.message = SXK_T.none;
  } else {
    fm.writeString(fm.joinPath(dir, SXK_FILE), JSON.stringify(sxkEncrypt(values, password, sxkRandomSalt())));
    result.title = SXK_T.title;
    result.message = SXK_T.done(count);
  }
  result.addAction(SXK_T.ok);
  await result.present();
}

if (!globalThis.__SXK_TEST) await sxkMain();
Script.complete();

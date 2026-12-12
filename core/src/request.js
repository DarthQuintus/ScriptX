// Request wie in Scriptable, über net.request des Hosts.
import { Data } from './data.js';
import { Image, imageBytes } from './image.js';
import { utf8Encode, utf8Decode, base64Encode, base64Decode } from './encoding.js';
import { HostError } from './errors.js';
import { basename } from './paths.js';
import { msg } from './messages.js';

function reqHeader(headers, name) {
  const low = name.toLowerCase();
  for (const k of Object.keys(headers || {})) if (k.toLowerCase() === low) return headers[k];
  return undefined;
}

function reqConcat(chunks) {
  const len = chunks.reduce((n, c) => n + c.length, 0);
  const out = new Uint8Array(len);
  let o = 0;
  for (const c of chunks) { out.set(c, o); o += c.length; }
  return out;
}

export function createRequestClass(bridge) {
  class Request {
    constructor(url) {
      this.url = url === undefined ? '' : String(url);
      this.method = 'GET';
      this.headers = {};
      this.body = null;
      this.timeoutInterval = 60; // Sekunden
      this.onRedirect = null;
      this.allowInsecureRequest = false;
      this.response = null;
      this._multipart = null;
    }

    _bodyBytes() {
      if (this._multipart) return this._buildMultipart();
      const b = this.body;
      if (b === null || b === undefined) return null;
      if (b instanceof Data) return b._bytes;
      if (b instanceof Uint8Array) return b;
      return utf8Encode(typeof b === 'string' ? b : JSON.stringify(b));
    }

    async _load() {
      const body = this._bodyBytes();
      const headers = { ...this.headers };
      if (this._multipart && !reqHeader(headers, 'Content-Type')) {
        headers['Content-Type'] = `multipart/form-data; boundary=${this._multipart.boundary}`;
      }
      const res = await bridge.call('net.request', {
        url: this.url,
        method: String(this.method || 'GET').toUpperCase(),
        headers,
        body: body ? base64Encode(body) : null,
        timeout: Number(this.timeoutInterval) || 60,
        allowInsecure: !!this.allowInsecureRequest,
        followRedirects: this.onRedirect === null || this.onRedirect === undefined,
      });
      const headersOut = res.headers || {};
      const ct = reqHeader(headersOut, 'Content-Type') || '';
      const charset = /charset=([^;]+)/i.exec(ct);
      const cookies = [];
      const sc = reqHeader(headersOut, 'Set-Cookie');
      if (sc) {
        for (const c of String(sc).split(/,(?=\s*[^;,=\s]+=)/)) {
          const [pair, ...attrs] = c.trim().split(';');
          const eq = pair.indexOf('=');
          const cookie = { name: pair.slice(0, eq).trim(), value: pair.slice(eq + 1).trim() };
          for (const a of attrs) {
            const [k, v] = a.trim().split('=');
            const key = k.toLowerCase();
            if (key === 'path') cookie.path = v;
            else if (key === 'domain') cookie.domain = v;
            else if (key === 'expires') cookie.expiresDate = v;
            else if (key === 'secure') cookie.isSecure = true;
            else if (key === 'httponly') cookie.isHTTPOnly = true;
          }
          cookies.push(cookie);
        }
      }
      this.response = {
        url: res.url || this.url,
        statusCode: res.status,
        mimeType: ct ? ct.split(';')[0].trim() : null,
        textEncodingName: charset ? charset[1].trim().toLowerCase() : null,
        headers: headersOut,
        cookies,
      };
      return base64Decode(res.body || '');
    }

    async load() { return new Data(await this._load()); }
    async loadString() { return utf8Decode(await this._load()); }
    async loadJSON() {
      const text = utf8Decode(await this._load());
      try {
        return JSON.parse(text);
      } catch (e) {
        throw new HostError('invalid_json', msg('Antwort ist kein gültiges JSON: {0}', e.message), 'Request.loadJSON');
      }
    }
    async loadImage() {
      const img = Image._fromBytes(await this._load());
      if (!img) throw new HostError('invalid_image', msg('Antwort ist kein lesbares Bild.'), 'Request.loadImage');
      return img;
    }

    // Multipart
    _part(headers, bytes) {
      if (!this._multipart) this._multipart = { boundary: `ScriptX-${Math.random().toString(36).slice(2)}${Date.now()}`, parts: [] };
      this._multipart.parts.push({ headers, bytes });
    }
    addParameterToMultipart(name, value) {
      this._part(`Content-Disposition: form-data; name="${name}"`, utf8Encode(String(value)));
    }
    addFileDataToMultipart(data, mimeType, name, filename) {
      this._part(`Content-Disposition: form-data; name="${name}"; filename="${filename}"\r\nContent-Type: ${mimeType}`, data._bytes);
    }
    addFileToMultipart(filePath, name, filename) {
      const data = Data.fromFile(filePath);
      if (!data) throw new HostError('not_found', msg('Datei nicht gefunden: {0}', filePath), 'Request.addFileToMultipart');
      this.addFileDataToMultipart(data, 'application/octet-stream', name, filename || basename(String(filePath)));
    }
    addImageToMultipart(image, name, filename) {
      this.addFileDataToMultipart(new Data(imageBytes(image, 'jpeg', 0.9)), 'image/jpeg', name, filename || `${name}.jpg`);
    }
    _buildMultipart() {
      const { boundary, parts } = this._multipart;
      const chunks = [];
      for (const p of parts) {
        chunks.push(utf8Encode(`--${boundary}\r\n${p.headers}\r\n\r\n`), p.bytes, utf8Encode('\r\n'));
      }
      chunks.push(utf8Encode(`--${boundary}--\r\n`));
      return reqConcat(chunks);
    }
  }
  return Request;
}

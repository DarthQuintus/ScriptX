// Image wie in Scriptable. Im Kern nur Bytes (PNG, JPEG …) und Größe; Lesen und Umwandeln übernimmt der Host
// (img.info, img.encode). Damit hängen auch Data.fromPNG/fromJPEG, FileManager.readImage usw. an dieser Datei.
import { Data } from './data.js';
import { Size } from './geometry.js';
import { base64Encode, base64Decode } from './encoding.js';
import { msg } from './messages.js';

let imageBridge = null;

function imageInfo(bytes) {
  if (!imageBridge) return null;
  try {
    return imageBridge.callSync('img.info', { data: base64Encode(bytes) });
  } catch (e) {
    if (e && (e.code === 'invalid_params' || e.code === 'not_found')) return null;
    throw e;
  }
}

export class Image {
  constructor() {
    throw new TypeError(msg('Image hat keinen Konstruktor – Image.fromFile() oder Image.fromData() verwenden.'));
  }

  /** Intern: Image aus Bytes, deren Größe schon bekannt ist. */
  static _make(bytes, width, height, format, scale = 1) {
    const img = Object.create(Image.prototype);
    img._bytes = bytes;
    img._width = Number(width) || 0;
    img._height = Number(height) || 0;
    img._format = format || 'png';
    // Pixel je Punkt (DrawContext mit respectScreenScale, SFSymbol); size ist wie in Scriptable in Punkten.
    img._scale = Number(scale) || 1;
    img._symbol = null;
    return img;
  }

  /** Intern: Image aus beliebigen Bild-Bytes, null wenn nicht lesbar. */
  static _fromBytes(bytes) {
    if (!bytes || !bytes.length) return null;
    const info = imageInfo(bytes);
    return info ? Image._make(bytes, info.width, info.height, info.format) : null;
  }

  get size() { return new Size(this._width / this._scale, this._height / this._scale); }

  /** Für Host-Modelle (Tabellen, Teilen, Widgets). width/height in Pixeln, scale = Pixel je Punkt. */
  toJSON() {
    const o = { data: base64Encode(this._bytes), width: this._width, height: this._height };
    if (this._scale !== 1) o.scale = this._scale;
    if (this._symbol) o.symbol = { ...this._symbol };
    return o;
  }

  static fromData(data) {
    if (!(data instanceof Data)) return null;
    return Image._fromBytes(data._bytes);
  }

  static fromFile(filePath) {
    const data = Data.fromFile(String(filePath));
    return data ? Image._fromBytes(data._bytes) : null;
  }
}

/** Bytes eines Bildes im gewünschten Format (wandelt nur, wenn nötig). */
export function imageBytes(image, format, quality = 0.9) {
  if (!(image instanceof Image)) throw new TypeError(msg('Erwartet ein Image.'));
  if (image._format === format && (format === 'png' || quality >= 1)) return image._bytes;
  const r = imageBridge.callSync('img.encode', { data: base64Encode(image._bytes), format, quality });
  return base64Decode(r.data);
}

/** Verbindet Image (und die Bild-Methoden von Data) mit der Bridge des Laufs. */
export function attachImage(bridge) {
  imageBridge = bridge;
  Data.fromPNG = (image) => new Data(imageBytes(image, 'png'));
  Data.fromJPEG = (image) => new Data(imageBytes(image, 'jpeg', 0.9));
}

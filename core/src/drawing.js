// DrawContext, Path und SFSymbol wie in Scriptable.
// Der Kern sammelt Zeichenbefehle; getImage() lässt den Host sie in einem Rutsch zeichnen (img.draw) –
// ein Aufruf pro Bild statt einer pro Befehl. Koordinaten wie in Scriptable: Ursprung oben links.
import { Color } from './color.js';
import { Font } from './font.js';
import { Size, Rect } from './geometry.js';
import { Image } from './image.js';
import { base64Encode, base64Decode } from './encoding.js';
import { msg } from './messages.js';

let drawBridge = null;
let drawScale = () => 1;

const num = (v) => Number(v) || 0;
const rectArgs = (r) => [num(r && r.x), num(r && r.y), num(r && r.width), num(r && r.height)];

export class Path {
  constructor() {
    this._segs = [];
  }

  move(point) { this._segs.push(['M', num(point.x), num(point.y)]); }
  addLine(point) { this._segs.push(['L', num(point.x), num(point.y)]); }
  addCurve(point, control1, control2) {
    this._segs.push(['C', num(control1.x), num(control1.y), num(control2.x), num(control2.y), num(point.x), num(point.y)]);
  }
  addQuadCurve(point, control) { this._segs.push(['Q', num(control.x), num(control.y), num(point.x), num(point.y)]); }
  addRect(rect) { this._segs.push(['R', ...rectArgs(rect)]); }
  addRects(rects) { for (const r of rects || []) this.addRect(r); }
  addEllipse(rect) { this._segs.push(['E', ...rectArgs(rect)]); }
  addRoundedRect(rect, cornerWidth, cornerHeight) {
    this._segs.push(['RR', ...rectArgs(rect), num(cornerWidth), num(cornerHeight ?? cornerWidth)]);
  }
  addLines(points) {
    (points || []).forEach((p, i) => this._segs.push([i === 0 ? 'M' : 'L', num(p.x), num(p.y)]));
  }
  closeSubpath() { this._segs.push(['Z']); }

  toJSON() { return this._segs.map((s) => s.slice()); }
}

/** Bild für Zeichenbefehle: die Bytes (PNG/JPEG) wie gespeichert. */
function drawImageJSON(image) {
  if (!(image instanceof Image)) throw new TypeError(msg('Erwartet ein Image.'));
  return { data: base64Encode(image._bytes) };
}

export class DrawContext {
  constructor() {
    this.size = new Size(200, 200);
    this.respectScreenScale = true;
    this.opaque = true;
    this._ops = [];
    this._fill = Color.black().toJSON();
    this._stroke = Color.black().toJSON();
    this._lineWidth = 1;
    this._font = null;
    this._textColor = Color.black().toJSON();
    this._textAlign = 'left';
    this._path = null;
  }

  setFillColor(color) { this._fill = color instanceof Color ? color.toJSON() : this._fill; }
  setStrokeColor(color) { this._stroke = color instanceof Color ? color.toJSON() : this._stroke; }
  setLineWidth(width) { this._lineWidth = num(width); }
  setFont(font) { this._font = font instanceof Font ? font.toJSON() : null; }
  setFontSize(size) { this._font = { ...(this._font ?? Font.systemFont(17).toJSON()), size: num(size) }; }
  setTextColor(color) { this._textColor = color instanceof Color ? color.toJSON() : this._textColor; }
  setTextAlignedLeft() { this._textAlign = 'left'; }
  setTextAlignedCenter() { this._textAlign = 'center'; }
  setTextAlignedRight() { this._textAlign = 'right'; }

  _fillPath(path) { this._ops.push({ op: 'fill', path, color: this._fill }); }
  _strokePath(path) { this._ops.push({ op: 'stroke', path, color: this._stroke, lineWidth: this._lineWidth }); }

  fill(rect) { this._fillPath([['R', ...rectArgs(rect)]]); }
  fillRect(rect) { this.fill(rect); }
  fillEllipse(rect) { this._fillPath([['E', ...rectArgs(rect)]]); }
  stroke(rect) { this._strokePath([['R', ...rectArgs(rect)]]); }
  strokeRect(rect) { this.stroke(rect); }
  strokeEllipse(rect) { this._strokePath([['E', ...rectArgs(rect)]]); }

  /** Wie in CoreGraphics: addPath setzt den aktuellen Pfad, fillPath/strokePath verbrauchen ihn. */
  addPath(path) {
    if (!(path instanceof Path)) throw new TypeError(msg('addPath erwartet einen Path.'));
    this._path = (this._path || []).concat(path.toJSON());
  }
  fillPath() { if (this._path) this._fillPath(this._path); this._path = null; }
  strokePath() { if (this._path) this._strokePath(this._path); this._path = null; }

  drawImageInRect(image, rect) {
    this._ops.push({ op: 'image', image: drawImageJSON(image), rect: new Rect(...rectArgs(rect)).toJSON() });
  }

  drawImageAtPoint(image, point) {
    const s = image.size;
    this._ops.push({ op: 'image', image: drawImageJSON(image), rect: { x: num(point.x), y: num(point.y), width: s.width, height: s.height } });
  }

  _text(text, rect, point) {
    this._ops.push({
      op: 'text', text: String(text ?? ''), font: this._font, color: this._textColor, align: this._textAlign,
      rect: rect ? new Rect(...rectArgs(rect)).toJSON() : null,
      point: point ? { x: num(point.x), y: num(point.y) } : null,
    });
  }
  drawText(text, point) { this._text(text, null, point); }
  drawTextInRect(text, rect) { this._text(text, rect, null); }

  getImage() {
    const width = Math.max(1, num(this.size && this.size.width));
    const height = Math.max(1, num(this.size && this.size.height));
    const scale = this.respectScreenScale ? Math.max(1, num(drawScale()) || 1) : 1;
    const r = drawBridge.callSync('img.draw', { width, height, scale, opaque: !!this.opaque, ops: this._ops });
    const bytes = base64Decode(r.data);
    return Image._make(bytes, Math.round(width * scale), Math.round(height * scale), 'png', scale);
  }
}

const SYMBOL_WEIGHTS = ['ultraLight', 'thin', 'light', 'regular', 'medium', 'semibold', 'bold', 'heavy', 'black'];

export class SFSymbol {
  constructor() {
    throw new TypeError(msg('SFSymbol hat keinen Konstruktor – SFSymbol.named() verwenden.'));
  }

  static named(name) {
    const s = Object.create(SFSymbol.prototype);
    s._name = String(name);
    s._size = null;
    s._weight = null;
    return s;
  }

  applyFont(font) {
    if (font instanceof Font) {
      this._size = font.size;
      if (font.weight) this._weight = font.weight;
    }
  }

  /** Bild des Symbols; null, wenn es das Symbol nicht gibt (wie in Scriptable). */
  get image() {
    const params = { name: this._name, size: this._size ?? 17, weight: this._weight ?? 'regular', scale: Math.max(1, num(drawScale()) || 1) };
    let r;
    try {
      r = drawBridge.callSync('img.symbol', params);
    } catch (e) {
      if (e && e.code === 'not_found') return null;
      throw e;
    }
    const img = Image._make(base64Decode(r.data), r.width, r.height, 'png', params.scale);
    img._symbol = { name: this._name, size: params.size, weight: params.weight };
    return img;
  }
}

for (const w of SYMBOL_WEIGHTS) {
  SFSymbol.prototype[`apply${w[0].toUpperCase()}${w.slice(1)}Weight`] = function () { this._weight = w; };
}

/** Verbindet DrawContext und SFSymbol mit der Bridge des Laufs; scale liefert Device.screenScale. */
export function attachDrawing(bridge, scale) {
  drawBridge = bridge;
  drawScale = typeof scale === 'function' ? scale : () => 1;
}

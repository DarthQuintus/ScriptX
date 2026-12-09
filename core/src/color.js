// Color wie in Scriptable: Hex-Farben mit Alpha, benannte Farben und Color.dynamic(hell, dunkel).
// Für dynamische Farben fragt die Klasse den Erscheinungsmodus über einen Provider ab (siehe api.js).

let colorIsDark = () => false;

/** Setzt die Abfrage „Dunkelmodus aktiv?“ für Color.dynamic (pro Lauf, aus host.info). */
export function setColorAppearance(fn) {
  colorIsDark = typeof fn === 'function' ? fn : () => false;
}

function parseColorHex(hex) {
  let h = String(hex).trim().replace(/^#/, '');
  if (h.length === 3 || h.length === 4) h = h.split('').map((c) => c + c).join('');
  if (!/^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(h)) return null;
  const n = (i) => parseInt(h.slice(i, i + 2), 16) / 255;
  return { r: n(0), g: n(2), b: n(4), a: h.length === 8 ? n(6) : null };
}

function colorHex2(v) {
  return Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16).toUpperCase().padStart(2, '0');
}

export class Color {
  constructor(hex, alpha) {
    const p = parseColorHex(hex);
    // Scriptable ist hier nachsichtig: ungültige Werte ergeben Schwarz statt eines Fehlers.
    const c = p || { r: 0, g: 0, b: 0, a: null };
    this._r = c.r;
    this._g = c.g;
    this._b = c.b;
    this._a = alpha !== undefined && alpha !== null ? Math.max(0, Math.min(1, Number(alpha))) : c.a ?? 1;
    this._light = null;
    this._dark = null;
  }

  _cur() {
    if (!this._light) return this;
    return colorIsDark() ? this._dark : this._light;
  }

  get hex() { const c = this._cur(); return colorHex2(c._r) + colorHex2(c._g) + colorHex2(c._b); }
  get red() { return this._cur()._r; }
  get green() { return this._cur()._g; }
  get blue() { return this._cur()._b; }
  get alpha() { return this._cur()._a; }

  /** Für Widget-Bäume (Phase 4): beide Varianten, damit der Renderer selbst umschalten kann. */
  toJSON() {
    const one = (c) => ({ hex: colorHex2(c._r) + colorHex2(c._g) + colorHex2(c._b), alpha: c._a });
    return this._light ? { light: one(this._light), dark: one(this._dark) } : one(this);
  }

  static dynamic(lightColor, darkColor) {
    const c = new Color('000000');
    c._light = lightColor._cur ? lightColor._cur() : lightColor;
    c._dark = darkColor._cur ? darkColor._cur() : darkColor;
    return c;
  }

  static black() { return new Color('000000'); }
  static darkGray() { return new Color('555555'); }
  static lightGray() { return new Color('AAAAAA'); }
  static white() { return new Color('FFFFFF'); }
  static gray() { return new Color('7F7F7F'); }
  static red() { return new Color('FF0000'); }
  static green() { return new Color('00FF00'); }
  static blue() { return new Color('0000FF'); }
  static cyan() { return new Color('00FFFF'); }
  static yellow() { return new Color('FFFF00'); }
  static magenta() { return new Color('FF00FF'); }
  static orange() { return new Color('FF8000'); }
  static purple() { return new Color('800080'); }
  static brown() { return new Color('996633'); }
  static clear() { return new Color('000000', 0); }
}

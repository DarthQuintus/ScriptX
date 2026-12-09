// Font wie in Scriptable. Der Kern beschreibt Schriften nur; gezeichnet wird erst im Host (Phase 3/4).

const FONT_TEXT_STYLES = {
  largeTitle: 34, title1: 28, title2: 22, title3: 20, headline: 17, subheadline: 15,
  body: 17, callout: 16, footnote: 13, caption1: 12, caption2: 11,
};
const FONT_WEIGHTS = ['ultraLight', 'thin', 'light', 'regular', 'medium', 'semibold', 'bold', 'heavy', 'black'];

export class Font {
  constructor(name, size) {
    this.name = String(name);
    this.size = Number(size);
    this.weight = null;
    this.design = null; // 'default' | 'monospaced' | 'rounded' | 'serif' bei Systemschriften
    this.italic = false;
    this.textStyle = null;
  }

  toJSON() {
    const o = { name: this.name, size: this.size };
    if (this.weight) o.weight = this.weight;
    if (this.design) o.design = this.design;
    if (this.italic) o.italic = true;
    if (this.textStyle) o.textStyle = this.textStyle;
    return o;
  }

  static _system(size, weight, design = 'default', italic = false) {
    const f = new Font('system', size);
    f.weight = weight;
    f.design = design;
    f.italic = italic;
    return f;
  }

  static systemFont(size) { return Font._system(size, 'regular'); }
  static italicSystemFont(size) { return Font._system(size, 'regular', 'default', true); }
}

// ultraLightSystemFont … blackSystemFont sowie die Monospaced- und Rounded-Varianten
for (const w of FONT_WEIGHTS) {
  Font[`${w}SystemFont`] = (size) => Font._system(size, w);
  Font[`${w}MonospacedSystemFont`] = (size) => Font._system(size, w, 'monospaced');
  Font[`${w}RoundedSystemFont`] = (size) => Font._system(size, w, 'rounded');
}
Font.boldSystemFont = (size) => Font._system(size, 'bold');

for (const [style, size] of Object.entries(FONT_TEXT_STYLES)) {
  Font[style] = () => {
    const f = Font._system(size, style === 'headline' ? 'semibold' : 'regular');
    f.textStyle = style;
    return f;
  };
}

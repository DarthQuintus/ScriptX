// Widget-Baum → HTML. Für Vorschauen ohne SwiftUI (Linux, Browser, Tests). Möglichst nah an der SwiftUI-Darstellung
// des Mac-Hosts, aber ohne Anspruch auf Pixelgleichheit (z. B. kein minimumScaleFactor, SF Symbols als Bild).
import { WIDGET_FAMILIES, WIDGET_DEFAULT_PADDING } from './widget.js';

const HTML_WEIGHTS = { ultraLight: 100, thin: 200, light: 300, regular: 400, medium: 500, semibold: 600, bold: 700, heavy: 800, black: 900 };
const HTML_DESIGNS = { monospaced: 'ui-monospace, Menlo, monospace', rounded: 'ui-rounded, system-ui, sans-serif', serif: 'ui-serif, Georgia, serif' };
// Mindestlänge eines flexiblen Abstands (wie Spacer() in SwiftUI)
const HTML_SPACER_MIN = 8;

function esc(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
}

function cssColor(c, dark) {
  if (!c) return null;
  const v = c.light ? (dark ? c.dark : c.light) : c;
  const n = parseInt(v.hex, 16);
  const a = v.alpha ?? 1;
  return `rgba(${(n >> 16) & 255}, ${(n >> 8) & 255}, ${n & 255}, ${+a.toFixed(3)})`;
}

function cssFont(f) {
  if (!f) return 'font: 400 17px system-ui, -apple-system, sans-serif';
  const weight = HTML_WEIGHTS[f.weight] ?? 400;
  const family = f.name === 'system' ? (HTML_DESIGNS[f.design] ?? 'system-ui, -apple-system, sans-serif') : `"${f.name.replace(/"/g, '')}", system-ui, sans-serif`;
  return `font: ${f.italic ? 'italic ' : ''}${weight} ${f.size}px ${family}`;
}

function imageSrc(img) {
  const d = img.data;
  const mime = d.startsWith('/9j/') ? 'image/jpeg' : 'image/png';
  return `data:${mime};base64,${d}`;
}

function cssGradient(g, dark) {
  const angle = Math.atan2(g.endPoint.x - g.startPoint.x, -(g.endPoint.y - g.startPoint.y)) * 180 / Math.PI;
  const stops = g.colors.map((c, i) => `${cssColor(c, dark)} ${(g.locations[i] * 100).toFixed(1)}%`).join(', ');
  return `linear-gradient(${angle.toFixed(1)}deg, ${stops})`;
}

function backgroundCSS(el, dark) {
  const css = [];
  if (el.backgroundColor) css.push(`background-color: ${cssColor(el.backgroundColor, dark)}`);
  if (el.backgroundGradient) css.push(`background-image: ${cssGradient(el.backgroundGradient, dark)}`);
  if (el.backgroundImage) css.push(`background-image: url(${imageSrc(el.backgroundImage)})`, 'background-size: cover', 'background-position: center');
  return css;
}

function paddingCSS(p, fallback) {
  const v = p ?? { top: fallback, leading: fallback, bottom: fallback, trailing: fallback };
  return `padding: ${v.top}px ${v.trailing}px ${v.bottom}px ${v.leading}px`;
}

const HTML_ALIGN = { top: 'flex-start', center: 'center', bottom: 'flex-end' };
const HTML_SELF = { left: 'flex-start', center: 'center', right: 'flex-end' };

/** Fortschritt als Hintergrund des Stacks: Ring (mit Maske) bzw. Balken. */
function progressCSS(p, dark) {
  const on = cssColor(p.progressColor, dark) ?? '#007aff';
  const off = cssColor(p.trackColor, dark) ?? 'rgba(127, 127, 127, 0.25)';
  if (p.style === 'linear') return [`background: linear-gradient(90deg, ${on} ${p.value}%, ${off} ${p.value}%)`, 'border-radius: 999px'];
  // Ring als SVG-Hintergrund (Umfang = 100, so ist der Wert gleich die Strichlänge)
  const w = p.thickness, r = (40 - w) / 2;
  const circle = (color, dash) => `<circle cx="20" cy="20" r="${r}" fill="none" stroke="${color}" stroke-width="${w}" pathLength="100" stroke-dasharray="${dash} 100" stroke-linecap="round" transform="rotate(-90 20 20)"/>`;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 40">${circle(off, 100)}${p.value > 0 ? circle(on, p.value) : ''}</svg>`;
  return [`background: url('data:image/svg+xml,${encodeURIComponent(svg)}') center / 100% 100% no-repeat`];
}

function formatWidgetDate(ms, style, locale) {
  const d = new Date(ms);
  const now = Date.now();
  try {
    if (style === 'time') return d.toLocaleTimeString(locale, { hour: '2-digit', minute: '2-digit' });
    if (style === 'date') return d.toLocaleDateString(locale, { day: 'numeric', month: 'long', year: 'numeric' });
  } catch { /* ohne Intl */ }
  let s = Math.round(Math.abs(ms - now) / 1000);
  const parts = [];
  for (const [unit, len] of [['d', 86400], ['h', 3600], ['min', 60]]) {
    if (s >= len) { parts.push(`${Math.floor(s / len)} ${unit}`); s %= len; }
  }
  if (style === 'timer') {
    const t = Math.round(Math.abs(ms - now) / 1000);
    const hh = Math.floor(t / 3600), mm = Math.floor((t % 3600) / 60), ss = t % 60;
    return `${hh ? hh + ':' : ''}${String(mm).padStart(hh ? 2 : 1, '0')}:${String(ss).padStart(2, '0')}`;
  }
  const text = parts.slice(0, 2).join(' ') || `${s} s`;
  if (style === 'offset') return (ms >= now ? '+' : '−') + text;
  return text; // relative
}

function renderChild(el, ctx, parentLayout) {
  const { dark } = ctx;
  const wrapURL = (html) => (el.url ? `<a href="${esc(el.url)}" style="color: inherit; text-decoration: none; display: contents">${html}</a>` : html);

  if (el.type === 'spacer') {
    const prop = parentLayout === 'horizontal' ? 'width' : 'height';
    if (el.length === null) return `<div style="flex: 1 1 0; min-${prop}: ${HTML_SPACER_MIN}px"></div>`;
    return `<div style="flex: 0 0 ${el.length}px; ${prop}: ${el.length}px"></div>`;
  }

  if (el.type === 'text' || el.type === 'date') {
    const text = el.type === 'text' ? el.text : formatWidgetDate(el.date, el.style, ctx.locale);
    const css = [cssFont(el.font), `color: ${cssColor(el.textColor, dark) ?? (dark ? '#fff' : '#000')}`, 'white-space: pre-wrap', 'min-width: 0'];
    if (el.textOpacity !== 1) css.push(`opacity: ${el.textOpacity}`);
    if (el.align !== 'left') css.push(`text-align: ${el.align}`);
    if (parentLayout === 'vertical' && el.align !== 'left') css.push(`align-self: ${HTML_SELF[el.align]}`);
    if (el.lineLimit > 0) css.push('display: -webkit-box', '-webkit-box-orient: vertical', `-webkit-line-clamp: ${el.lineLimit}`, 'overflow: hidden');
    if (el.shadow) css.push(`text-shadow: ${el.shadow.x}px ${el.shadow.y}px ${el.shadow.radius}px ${cssColor(el.shadow.color, dark)}`);
    return wrapURL(`<div style="${css.join('; ')}">${esc(text)}</div>`);
  }

  if (el.type === 'image') {
    if (!el.image) return '';
    const scale = el.image.scale || 1;
    const w = el.imageSize ? el.imageSize.width : el.image.width / scale;
    const h = el.imageSize ? el.imageSize.height : el.image.height / scale;
    const css = [`width: ${w}px`, `height: ${h}px`, 'flex: 0 0 auto'];
    if (el.cornerRadius) css.push(`border-radius: ${el.cornerRadius}px`, 'overflow: hidden');
    if (el.borderWidth && el.borderColor) css.push(`border: ${el.borderWidth}px solid ${cssColor(el.borderColor, dark)}`);
    if (el.imageOpacity !== 1) css.push(`opacity: ${el.imageOpacity}`);
    if (parentLayout === 'vertical' && el.align !== 'left') css.push(`align-self: ${HTML_SELF[el.align]}`);
    const fit = el.contentMode === 'fill' ? 'cover' : 'contain';
    const tint = el.tintColor ? cssColor(el.tintColor, dark) : el.image.symbol ? (dark ? '#fff' : '#000') : null;
    if (tint) {
      // Vorlagenbild (SF Symbol, tintColor): Farbe durch die Form des Bildes maskiert
      const mask = `url(${imageSrc(el.image)}) center / ${fit} no-repeat`;
      css.push(`background-color: ${tint}`, `-webkit-mask: ${mask}`, `mask: ${mask}`);
      return wrapURL(`<div style="${css.join('; ')}"></div>`);
    }
    return wrapURL(`<img src="${imageSrc(el.image)}" style="${css.join('; ')}; object-fit: ${fit}">`);
  }

  if (el.type === 'button' || el.type === 'toggle') {
    const mark = el.type === 'toggle' ? `<span style="color: ${el.isOn ? '#34c759' : '#8e8e93'}">${el.isOn ? '●' : '○'}</span> ` : '';
    return `<div style="padding: 4px 10px; border-radius: 8px; background: rgba(127, 127, 127, 0.2); font-size: 13px">${mark}${esc(el.title)}</div>`;
  }

  if (el.type === 'stack') {
    const css = ['display: flex', `flex-direction: ${el.layout === 'vertical' ? 'column' : 'row'}`, `align-items: ${HTML_ALIGN[el.align] ?? 'flex-start'}`,
      'box-sizing: border-box', 'min-width: 0', ...backgroundCSS(el, dark)];
    if (el.progress) css.push(...progressCSS(el.progress, dark));
    if (el.spacing) css.push(`gap: ${el.spacing}px`);
    if (el.padding) css.push(paddingCSS(el.padding, 0));
    if (el.size && el.size.width > 0) css.push(`width: ${el.size.width}px`, 'flex: 0 0 auto');
    if (el.size && el.size.height > 0) css.push(`height: ${el.size.height}px`);
    if (el.size && el.size.width > 0 && el.layout === 'horizontal') css.push('justify-content: center');
    if (el.size && el.size.height > 0 && el.layout === 'vertical') css.push('justify-content: center');
    if (el.cornerRadius) css.push(`border-radius: ${el.cornerRadius}px`, 'overflow: hidden');
    if (el.borderWidth && el.borderColor) css.push(`border: ${el.borderWidth}px solid ${cssColor(el.borderColor, dark)}`);
    const inner = el.children.map((c) => renderChild(c, ctx, el.layout)).join('');
    return wrapURL(`<div style="${css.join('; ')}">${inner}</div>`);
  }
  return '';
}

/**
 * HTML für einen Widget-Baum.
 * @param {object} tree  Baum aus ListWidget.toJSON()
 * @param {{family?: string, dark?: boolean, locale?: string, document?: boolean}} [opts]  document: vollständige HTML-Seite
 */
export function renderWidgetHTML(tree, { family = 'medium', dark = false, locale = 'de-DE', document = true } = {}) {
  const size = WIDGET_FAMILIES[family] ?? WIDGET_FAMILIES.medium;
  const ctx = { dark, locale };
  const accessory = family.startsWith('accessory');
  const css = [
    `width: ${size.width}px`, `height: ${size.height}px`, 'box-sizing: border-box', 'overflow: hidden',
    `border-radius: ${accessory ? (family === 'accessoryCircular' ? size.width / 2 : 12) : 22}px`,
    'display: flex', 'flex-direction: column', 'align-items: flex-start', 'justify-content: center',
    paddingCSS(tree.padding, accessory ? 0 : WIDGET_DEFAULT_PADDING),
    `background-color: ${dark ? '#1c1c1e' : '#ffffff'}`,
    ...backgroundCSS(tree, dark),
  ];
  if (tree.spacing) css.push(`gap: ${tree.spacing}px`);
  const body = tree.children.map((c) => renderChild(c, ctx, 'vertical')).join('');
  const html = `<div class="scriptx-widget" data-family="${esc(family)}" style="${css.join('; ')}">${body}</div>`;
  if (!document) return html;
  return `<!DOCTYPE html><html><head><meta charset="utf-8"><title>Widget</title></head>`
    + `<body style="margin: 0; padding: 24px; background: ${dark ? '#000' : '#e5e5ea'}; ${cssFont(null)}">${html}</body></html>`;
}

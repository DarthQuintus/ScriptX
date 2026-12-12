// Widgets wie in Scriptable: ListWidget, WidgetStack, WidgetText, WidgetDate, WidgetImage, WidgetSpacer, LinearGradient.
// Der Kern baut nur einen JSON-Baum (Format: docs/widget-tree.md); zeichnen tun ihn die Hosts
// (Mac: SwiftUI im Fenster und in der WidgetKit-Erweiterung, Vorschau/Linux: render-html.js).
import { Color } from './color.js';
import { Font } from './font.js';
import { Point, Size } from './geometry.js';
import { Image } from './image.js';
import { msg } from './messages.js';

export const WIDGET_TREE_VERSION = 1;

/** Familien, die present…() und config.widgetFamily kennen, mit ungefährer Größe auf dem Mac (Punkte). */
export const WIDGET_FAMILIES = {
  small: { width: 170, height: 170 },
  medium: { width: 364, height: 170 },
  large: { width: 364, height: 382 },
  extraLarge: { width: 764, height: 382 },
  extraLargePortrait: { width: 382, height: 764 },
  accessoryCircular: { width: 76, height: 76 },
  accessoryRectangular: { width: 172, height: 76 },
  accessoryInline: { width: 257, height: 26 },
};

/** Standard-Innenabstand eines ListWidget (wie WidgetKit). */
export const WIDGET_DEFAULT_PADDING = 16;

const colorJSON = (c) => (c instanceof Color ? c.toJSON() : null);
const fontJSON = (f) => (f instanceof Font ? f.toJSON() : null);
const numOrNull = (v) => (v === null || v === undefined || Number.isNaN(Number(v)) ? null : Number(v));
const urlOrNull = (v) => (v === null || v === undefined || v === '' ? null : String(v));

function gradientJSON(g) {
  return g instanceof LinearGradient ? g.toJSON() : null;
}

function imageJSON(img) {
  return img instanceof Image ? img.toJSON() : null;
}

function paddingJSON(p) {
  return p ? { top: p[0], leading: p[1], bottom: p[2], trailing: p[3] } : null;
}

export class LinearGradient {
  constructor() {
    this.colors = [];
    this.locations = [];
    this.startPoint = new Point(0.5, 0);
    this.endPoint = new Point(0.5, 1);
  }

  toJSON() {
    const colors = (this.colors || []).map(colorJSON).filter(Boolean);
    let locations = (this.locations || []).map(Number);
    // Ohne passende Positionen gleichmäßig verteilen (Scriptable verlangt gleich viele, wir sind nachsichtig).
    if (locations.length !== colors.length) locations = colors.map((_, i) => (colors.length > 1 ? i / (colors.length - 1) : 0));
    const pt = (p, d) => ({ x: numOrNull(p && p.x) ?? d.x, y: numOrNull(p && p.y) ?? d.y });
    return { colors, locations, startPoint: pt(this.startPoint, { x: 0.5, y: 0 }), endPoint: pt(this.endPoint, { x: 0.5, y: 1 }) };
  }
}

/** Gemeinsame Text-Eigenschaften von WidgetText und WidgetDate. */
class WidgetTextBase {
  constructor() {
    this.textColor = null;
    this.font = null;
    this.textOpacity = 1;
    this.lineLimit = 0;
    this.minimumScaleFactor = 1;
    this.shadowColor = null;
    this.shadowRadius = 0;
    this.shadowOffset = new Point(0, 0);
    this.url = null;
    this._align = 'left';
  }

  leftAlignText() { this._align = 'left'; }
  centerAlignText() { this._align = 'center'; }
  rightAlignText() { this._align = 'right'; }

  _textJSON() {
    const o = {
      textColor: colorJSON(this.textColor),
      font: fontJSON(this.font),
      textOpacity: numOrNull(this.textOpacity) ?? 1,
      lineLimit: Math.max(0, Math.floor(Number(this.lineLimit) || 0)),
      minimumScaleFactor: numOrNull(this.minimumScaleFactor) ?? 1,
      align: this._align,
      url: urlOrNull(this.url),
    };
    if (this.shadowColor instanceof Color && Number(this.shadowRadius) > 0) {
      o.shadow = {
        color: colorJSON(this.shadowColor),
        radius: Number(this.shadowRadius),
        x: numOrNull(this.shadowOffset && this.shadowOffset.x) ?? 0,
        y: numOrNull(this.shadowOffset && this.shadowOffset.y) ?? 0,
      };
    }
    return o;
  }
}

export class WidgetText extends WidgetTextBase {
  constructor(text) {
    super();
    this.text = text === undefined || text === null ? '' : String(text);
  }

  toJSON() { return { type: 'text', text: String(this.text ?? ''), ...this._textJSON() }; }
}

export class WidgetDate extends WidgetTextBase {
  constructor(date) {
    super();
    this.date = date instanceof Date ? date : new Date(date);
    this._style = 'date';
  }

  applyTimeStyle() { this._style = 'time'; }
  applyDateStyle() { this._style = 'date'; }
  applyRelativeStyle() { this._style = 'relative'; }
  applyOffsetStyle() { this._style = 'offset'; }
  applyTimerStyle() { this._style = 'timer'; }

  toJSON() {
    const t = this.date instanceof Date ? this.date.getTime() : NaN;
    return { type: 'date', date: Number.isNaN(t) ? 0 : t, style: this._style, ...this._textJSON() };
  }
}

export class WidgetImage {
  constructor(image) {
    this.image = image;
    this.resizable = true;
    this.imageSize = null;
    this.imageOpacity = 1;
    this.cornerRadius = 0;
    this.borderWidth = 0;
    this.borderColor = null;
    this.containerRelativeShape = false;
    this.tintColor = null;
    this.url = null;
    this._align = 'left';
    this._contentMode = 'fit';
  }

  leftAlignImage() { this._align = 'left'; }
  centerAlignImage() { this._align = 'center'; }
  rightAlignImage() { this._align = 'right'; }
  applyFittingContentMode() { this._contentMode = 'fit'; }
  applyFillingContentMode() { this._contentMode = 'fill'; }

  toJSON() {
    const s = this.imageSize;
    return {
      type: 'image',
      image: imageJSON(this.image),
      resizable: this.resizable !== false,
      imageSize: s ? { width: numOrNull(s.width) ?? 0, height: numOrNull(s.height) ?? 0 } : null,
      imageOpacity: numOrNull(this.imageOpacity) ?? 1,
      cornerRadius: numOrNull(this.cornerRadius) ?? 0,
      borderWidth: numOrNull(this.borderWidth) ?? 0,
      borderColor: colorJSON(this.borderColor),
      containerRelativeShape: !!this.containerRelativeShape,
      tintColor: colorJSON(this.tintColor),
      align: this._align,
      contentMode: this._contentMode,
      url: urlOrNull(this.url),
    };
  }
}

export class WidgetSpacer {
  constructor(length) {
    this.length = length === undefined ? null : length;
  }

  toJSON() { return { type: 'spacer', length: numOrNull(this.length) }; }
}

/** Kennung einer Widget-Aktion (addButton, addToggle, setAction). */
function actionId(options, where) {
  const id = options && options.id;
  if (typeof id !== 'string' || !id) throw new TypeError(msg('{0} braucht options.id (nicht leerer Text).', where));
  return id;
}

/** Knopf, Aktualisieren-Knopf oder Schalter; das Script läuft danach erneut (args.widgetAction). */
class WidgetControl {
  constructor(type, title, action, isOn) {
    this._json = { type, title: String(title ?? ''), action };
    if (type === 'toggle') this._json.isOn = !!isOn;
  }

  toJSON() { return { ...this._json }; }
}

/** Gemeinsame Teile von ListWidget und WidgetStack: Kinder, Hintergrund, Abstände. */
class WidgetContainer {
  constructor() {
    this._children = [];
    this.backgroundColor = null;
    this.backgroundImage = null;
    this.backgroundGradient = null;
    this.spacing = 0;
    this.url = null;
    this._padding = null;
  }

  _add(el) { this._children.push(el); return el; }
  addText(text) { return this._add(new WidgetText(text)); }
  addDate(date) { return this._add(new WidgetDate(date)); }
  addImage(image) { return this._add(new WidgetImage(image)); }
  addSpacer(length) { return this._add(new WidgetSpacer(length === undefined ? null : length)); }
  addStack() { return this._add(new WidgetStack()); }

  /** Fortschritt 0–100 als Ring oder Balken; liefert einen Stack, dessen Inhalt mittig darauf liegt. */
  addProgress(value, options = {}) {
    const o = options || {};
    const linear = o.style === 'linear';
    const thickness = numOrNull(o.thickness) ?? (linear ? 6 : 5);
    const s = this.addStack();
    s.size = linear ? new Size(120, thickness) : new Size(40, 40);
    s.centerAlignContent();
    s._progress = {
      style: linear ? 'linear' : 'circular',
      value: Math.min(100, Math.max(0, Number(value) || 0)),
      thickness,
      progressColor: colorJSON(o.progressColor),
      trackColor: colorJSON(o.trackColor),
    };
    return s;
  }

  addButton(title, options) { this._add(new WidgetControl('button', title, actionId(options, 'addButton'))); }
  addRefreshButton(title) { this._add(new WidgetControl('button', title, null)); }
  addToggle(title, isOn, options) { this._add(new WidgetControl('toggle', title, actionId(options, 'addToggle'), isOn)); }

  setPadding(top, leading, bottom, trailing) {
    this._padding = [top, leading, bottom, trailing].map((v) => Number(v) || 0);
  }

  useDefaultPadding() { this._padding = null; }

  _containerJSON() {
    return {
      backgroundColor: colorJSON(this.backgroundColor),
      backgroundImage: imageJSON(this.backgroundImage),
      backgroundGradient: gradientJSON(this.backgroundGradient),
      spacing: numOrNull(this.spacing) ?? 0,
      padding: paddingJSON(this._padding),
      url: urlOrNull(this.url),
      children: this._children.map((c) => c.toJSON()),
    };
  }
}

export class WidgetStack extends WidgetContainer {
  constructor() {
    super();
    this.size = null;
    this.cornerRadius = 0;
    this.borderWidth = 0;
    this.borderColor = null;
    this._layout = 'horizontal';
    this._align = 'top';
    this._progress = null;
    this._action = null;
  }

  /** Antippen des Stacks löst eine Widget-Aktion aus; title = Beschreibung für VoiceOver, null = keine Aktion. */
  setAction(title, options) {
    this._action = title === null || title === undefined ? null : { title: String(title), id: actionId(options, 'setAction') };
  }

  layoutHorizontally() { this._layout = 'horizontal'; }
  layoutVertically() { this._layout = 'vertical'; }
  topAlignContent() { this._align = 'top'; }
  centerAlignContent() { this._align = 'center'; }
  bottomAlignContent() { this._align = 'bottom'; }

  toJSON() {
    const s = this.size instanceof Size || (this.size && typeof this.size === 'object') ? this.size : null;
    return {
      type: 'stack',
      layout: this._layout,
      align: this._align,
      // 0 = in dieser Richtung nicht festgelegt (wie in Scriptable)
      size: s ? { width: numOrNull(s.width) ?? 0, height: numOrNull(s.height) ?? 0 } : null,
      cornerRadius: numOrNull(this.cornerRadius) ?? 0,
      borderWidth: numOrNull(this.borderWidth) ?? 0,
      borderColor: colorJSON(this.borderColor),
      ...(this._progress ? { progress: this._progress } : {}),
      ...(this._action ? { action: this._action } : {}),
      ...this._containerJSON(),
    };
  }
}

/**
 * @param {{bridge: object}} ctx  present…() zeigt das Widget über widget.present (Fähigkeit ui)
 */
export function createListWidgetClass(bridge) {
  class ListWidget extends WidgetContainer {
    constructor() {
      super();
      this.refreshAfterDate = null;
      this.addAccessoryWidgetBackground = false;
      this.backgroundStyle = 'default';
    }

    toJSON() {
      const r = this.refreshAfterDate;
      const t = r instanceof Date ? r.getTime() : NaN;
      return {
        type: 'widget',
        version: WIDGET_TREE_VERSION,
        refreshAfter: Number.isNaN(t) ? null : t,
        addAccessoryWidgetBackground: !!this.addAccessoryWidgetBackground,
        ...(this.backgroundStyle === 'transparent' ? { backgroundStyle: 'transparent' } : {}),
        ...this._containerJSON(),
      };
    }

    async _present(family) {
      await bridge.call('widget.present', { family, tree: this.toJSON() });
    }

    presentSmall() { return this._present('small'); }
    presentMedium() { return this._present('medium'); }
    presentLarge() { return this._present('large'); }
    presentExtraLarge() { return this._present('extraLarge'); }
    presentExtraLargePortrait() { return this._present('extraLargePortrait'); }
    presentAccessoryCircular() { return this._present('accessoryCircular'); }
    presentAccessoryRectangular() { return this._present('accessoryRectangular'); }
    presentAccessoryInline() { return this._present('accessoryInline'); }
  }
  return ListWidget;
}

/** Baum eines ListWidget (oder null, wenn kein Widget). Für Script.setWidget und das Lauf-Ergebnis. */
export function widgetTree(widget) {
  if (!widget || typeof widget.toJSON !== 'function') return null;
  const t = widget.toJSON();
  return t && t.type === 'widget' ? t : null;
}

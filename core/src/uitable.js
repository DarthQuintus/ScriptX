// UITable, UITableRow und UITableCell wie in Scriptable. Der Kern baut ein JSON-Modell der Zeilen,
// der Host zeigt es an und meldet Klicks als Ereignis ui.tableSelect zurück.
import { Image } from './image.js';
import { logCallbackError } from './errors.js';
import { msg } from './messages.js';

export class UITableCell {
  constructor(type) {
    this._type = type;
    this.title = null;
    this.subtitle = null;
    this.titleColor = null;
    this.subtitleColor = null;
    this.titleFont = null;
    this.subtitleFont = null;
    this.widthWeight = 1;
    this.onTap = null;
    this.dismissOnTap = false;
    this._align = 'left';
    this._image = null;
    this._url = null;
  }

  leftAligned() { this._align = 'left'; }
  centerAligned() { this._align = 'center'; }
  rightAligned() { this._align = 'right'; }

  static text(title, subtitle) {
    const c = new UITableCell('text');
    c.title = title === undefined ? null : title;
    c.subtitle = subtitle === undefined ? null : subtitle;
    return c;
  }

  static image(image) {
    const c = new UITableCell('image');
    c._image = image instanceof Image ? image : null;
    return c;
  }

  static imageAtURL(url) {
    const c = new UITableCell('image');
    c._url = String(url);
    return c;
  }

  static button(title) {
    const c = new UITableCell('button');
    c.title = title === undefined ? null : title;
    return c;
  }

  _model() {
    const str = (v) => (v === null || v === undefined ? null : String(v));
    return {
      type: this._type,
      title: str(this.title),
      subtitle: str(this.subtitle),
      titleColor: this.titleColor ? this.titleColor.toJSON() : null,
      subtitleColor: this.subtitleColor ? this.subtitleColor.toJSON() : null,
      titleFont: this.titleFont ? this.titleFont.toJSON() : null,
      subtitleFont: this.subtitleFont ? this.subtitleFont.toJSON() : null,
      align: this._align,
      widthWeight: Number(this.widthWeight) || 1,
      image: this._image ? this._image.toJSON() : null,
      url: this._url,
      tappable: this._type === 'button' && typeof this.onTap === 'function',
      dismissOnTap: !!this.dismissOnTap,
    };
  }
}

export class UITableRow {
  constructor() {
    this.cellSpacing = 0;
    this.height = 44;
    this.isHeader = false;
    this.dismissOnSelect = true;
    this.onSelect = null;
    this.backgroundColor = null;
    this._cells = [];
  }

  addCell(cell) { if (cell instanceof UITableCell) this._cells.push(cell); }
  addText(title, subtitle) { const c = UITableCell.text(title, subtitle); this._cells.push(c); return c; }
  addImage(image) { const c = UITableCell.image(image); this._cells.push(c); return c; }
  addImageAtURL(url) { const c = UITableCell.imageAtURL(url); this._cells.push(c); return c; }
  addButton(title) { const c = UITableCell.button(title); this._cells.push(c); return c; }

  _model() {
    return {
      height: Number(this.height) || 44,
      isHeader: !!this.isHeader,
      cellSpacing: Number(this.cellSpacing) || 0,
      backgroundColor: this.backgroundColor ? this.backgroundColor.toJSON() : null,
      selectable: typeof this.onSelect === 'function',
      dismissOnSelect: !!this.dismissOnSelect,
      cells: this._cells.map((c) => c._model()),
    };
  }
}

export function createUITableClass(bridge, nextId) {
  class UITable {
    constructor() {
      this.showSeparators = false;
      this._rows = [];
      this._id = null;
    }

    addRow(row) { if (row instanceof UITableRow) this._rows.push(row); }
    removeRow(row) {
      const i = this._rows.indexOf(row);
      if (i >= 0) this._rows.splice(i, 1);
    }
    removeAllRows() { this._rows = []; }

    _model() {
      return { rows: this._rows.map((r) => r._model()), showSeparators: !!this.showSeparators };
    }

    /** Zeigt Änderungen an einer offenen Tabelle an (ohne offene Tabelle wirkungslos, wie in Scriptable). */
    reload() {
      if (this._id) bridge.callSync('ui.tableUpdate', { id: this._id, ...this._model() });
    }

    async present(fullscreen = false) {
      if (this._id) throw new Error(msg('Die Tabelle wird schon angezeigt.'));
      const id = nextId('t');
      this._id = id;
      // Zeilen zum Zeitpunkt des Klicks: reload() kann sie zwischendurch ändern.
      const off = bridge.on('ui.tableSelect', (d) => {
        if (!d || d.id !== id) return;
        const row = this._rows[d.row];
        if (!row) return;
        try {
          if (d.cell === null || d.cell === undefined) {
            if (typeof row.onSelect === 'function') row.onSelect(d.row);
          } else {
            const cell = row._cells[d.cell];
            if (cell && typeof cell.onTap === 'function') cell.onTap();
          }
        } catch (e) {
          logCallbackError(bridge, 'UITable', e);
        }
      });
      try {
        await bridge.call('ui.table', { id, fullscreen: !!fullscreen, ...this._model() });
      } finally {
        off();
        this._id = null;
      }
    }
  }
  return UITable;
}

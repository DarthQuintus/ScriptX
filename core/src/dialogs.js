// Kleinere Fenster und Systemdienste wie in Scriptable: QuickLook, DocumentPicker, ShareSheet, Pasteboard,
// Safari, Photos, DatePicker, Mail und Message.
import { Data } from './data.js';
import { Image, imageBytes } from './image.js';
import { HostError, UnsupportedError, logCallbackError } from './errors.js';
import { base64Encode, base64Decode, utf8Encode } from './encoding.js';
import { joinPath } from './paths.js';
import { msg } from './messages.js';

const dialogCancelled = (what) => new HostError('cancelled', msg('{0}: abgebrochen.', what), what);

function isExistingFile(bridge, s) {
  if (!s.startsWith('/')) return false;
  try { return bridge.callSync('fs.stat', { path: s }).exists; } catch { return false; }
}

/** Datei in den temporären Ordner schreiben (für Anhänge, Vorschau …); liefert den Pfad. */
function writeTempFile(bridge, name, bytes) {
  const dir = joinPath(bridge.callSync('fs.roots').temp, `scriptx-${Date.now()}-${Math.floor(Math.random() * 1e6)}`);
  bridge.callSync('fs.mkdir', { path: dir, recursive: true });
  const path = joinPath(dir, String(name).replace(/[/\\:]/g, '_') || 'Datei');
  bridge.callSync('fs.write', { path, data: base64Encode(bytes), encoding: 'base64' });
  return path;
}

export function createQuickLook(bridge) {
  return {
    async present(item, fullscreen = false) {
      let params;
      if (item instanceof Image) params = { data: base64Encode(imageBytes(item, 'png')), name: 'Bild.png' };
      else if (item instanceof Data) params = { data: item.toBase64String(), name: 'Daten' };
      else {
        const s = typeof item === 'string' ? item : JSON.stringify(item, null, 2);
        const path = s.startsWith('file://') ? decodeURIComponent(s.slice(7)) : s;
        params = isExistingFile(bridge, path) ? { path } : { data: base64Encode(utf8Encode(s)), name: 'Text.txt' };
      }
      await bridge.call('ui.quicklook', { ...params, fullscreen: !!fullscreen });
    },
  };
}

export function createDocumentPicker(bridge) {
  const pick = async (types, multiple, directory) => {
    const r = await bridge.call('ui.pickFile', { types: Array.isArray(types) ? types.map(String) : [], multiple, directory });
    if (!r.paths || !r.paths.length) throw dialogCancelled('DocumentPicker');
    return r.paths;
  };
  const exportWith = async (params) => (await bridge.call('ui.exportFile', params)).paths || [];
  return {
    open: (types) => pick(types, true, false),
    openFile: async () => (await pick([], false, false))[0],
    openFolder: async () => (await pick([], false, true))[0],
    'export': (path) => exportWith({ path: String(path) }),
    exportString: (content, name = 'Untitled.txt') => exportWith({ data: base64Encode(utf8Encode(String(content))), name: String(name) }),
    exportData: (data, name = 'Untitled') => exportWith({ data: data.toBase64String(), name: String(name) }),
    exportImage: (image, name = 'Untitled.png') => {
      const jpeg = /\.jpe?g$/i.test(String(name));
      return exportWith({ data: base64Encode(imageBytes(image, jpeg ? 'jpeg' : 'png', 0.9)), name: String(name) });
    },
  };
}

export function createShareSheet(bridge) {
  return {
    async present(activityItems) {
      const items = [];
      for (const it of Array.isArray(activityItems) ? activityItems : [activityItems]) {
        if (it instanceof Image) items.push({ type: 'image', value: base64Encode(imageBytes(it, 'png')) });
        else if (it instanceof Data) items.push({ type: 'file', value: writeTempFile(bridge, 'Daten', it._bytes) });
        else if (typeof it === 'string' && it.startsWith('file://')) items.push({ type: 'file', value: decodeURIComponent(it.slice(7)) });
        else if (typeof it === 'string' && isExistingFile(bridge, it)) items.push({ type: 'file', value: it });
        else if (typeof it === 'string' && /^[a-z][a-z0-9+.-]*:\/\//i.test(it)) items.push({ type: 'url', value: it });
        else if (it !== null && it !== undefined) items.push({ type: 'text', value: typeof it === 'string' ? it : JSON.stringify(it) });
      }
      const r = await bridge.call('ui.share', { items });
      return { completed: !!r.completed, activity_type: r.activityType ?? null };
    },
  };
}

export function createPasteboard(bridge) {
  const readText = () => bridge.callSync('sys.clipboardRead', { type: 'text' }).text ?? null;
  const writeText = (s) => { bridge.callSync('sys.clipboardWrite', { text: String(s) }); };
  return {
    copy: writeText,
    paste: readText,
    copyString: writeText,
    pasteString: readText,
    copyImage(image) { bridge.callSync('sys.clipboardWrite', { image: base64Encode(imageBytes(image, 'png')) }); },
    pasteImage() {
      const b64 = bridge.callSync('sys.clipboardRead', { type: 'image' }).image;
      return b64 ? Image._fromBytes(base64Decode(b64)) : null;
    },
  };
}

export function createSafari(bridge, WebView) {
  return {
    /** Öffnet die URL im Standard-Browser (wie in Scriptable ohne Rückgabe). */
    open(url) {
      bridge.call('sys.openURL', { url: String(url) }).catch((e) => logCallbackError(bridge, 'Safari.open', e));
    },
    /** Auf dem Mac: eigenes Fenster mit WebView. */
    async openInApp(url, fullscreen = false) {
      const wv = new WebView();
      await wv.loadURL(url);
      await wv.present(fullscreen);
    },
  };
}

export function createPhotos(bridge) {
  const unsupported = (what) => () => Promise.reject(new UnsupportedError(`Photos.${what}`, bridge.info().platform));
  const many = (n) => Math.max(1, Math.floor(Number(n) || 1));
  const latest = async (kind, count) => {
    const r = await bridge.call('sys.photosLatest', { kind, count: many(count) });
    const list = r.images.map((b64) => Image._fromBytes(base64Decode(b64))).filter(Boolean);
    if (!list.length) throw new HostError('not_found', msg('Kein Bild in der Fotos-Mediathek.'), 'Photos');
    return list;
  };
  const removeLatest = async (kind, count) => { await bridge.call('sys.photosRemove', { kind, count: many(count) }); };
  return {
    /** Auf dem Mac: Bilddatei auswählen. */
    async fromLibrary() {
      const r = await bridge.call('ui.pickFile', { types: ['public.image'], multiple: false, directory: false });
      if (!r.paths || !r.paths.length) throw dialogCancelled('Photos.fromLibrary');
      const img = Image.fromFile(r.paths[0]);
      if (!img) throw new HostError('invalid_image', msg('Kein lesbares Bild: {0}', r.paths[0]), 'Photos.fromLibrary');
      return img;
    },
    async save(image) {
      await bridge.call('sys.photoSave', { data: base64Encode(imageBytes(image, 'jpeg', 0.95)) });
    },
    fromCamera: unsupported('fromCamera'),
    latestPhoto: async () => (await latest('photo', 1))[0],
    latestPhotos: (count) => latest('photo', count),
    latestScreenshot: async () => (await latest('screenshot', 1))[0],
    latestScreenshots: (count) => latest('screenshot', count),
    // Vor dem Löschen fragt macOS selbst nach.
    removeLatestPhoto: () => removeLatest('photo', 1),
    removeLatestPhotos: (count) => removeLatest('photo', count),
    removeLatestScreenshot: () => removeLatest('screenshot', 1),
    removeLatestScreenshots: (count) => removeLatest('screenshot', count),
  };
}

export function createDatePickerClass(bridge) {
  const ms = (d) => (d instanceof Date ? d.getTime() : null);
  class DatePicker {
    constructor() {
      this.initialDate = new Date();
      this.minimumDate = null;
      this.maximumDate = null;
      this.countdownDuration = 0;
      this.minuteInterval = 1;
    }

    async _pick(mode) {
      const r = await bridge.call('ui.datePicker', {
        mode,
        initial: ms(this.initialDate) ?? Date.now(),
        min: ms(this.minimumDate),
        max: ms(this.maximumDate),
        minuteInterval: Number(this.minuteInterval) || 1,
        countdown: Number(this.countdownDuration) || 0,
      });
      if (!r || r.value === null || r.value === undefined) throw dialogCancelled('DatePicker');
      return mode === 'countdown' ? Number(r.value) : new Date(r.value);
    }

    pickTime() { return this._pick('time'); }
    pickDate() { return this._pick('date'); }
    pickDateAndTime() { return this._pick('dateAndTime'); }
    pickCountdownDuration() { return this._pick('countdown'); }
  }
  return DatePicker;
}

function createComposeClass(bridge, kind) {
  const list = (v) => (Array.isArray(v) ? v.map(String) : []);
  return class {
    constructor() {
      this._attachments = [];
      if (kind === 'mail') {
        this.toRecipients = [];
        this.ccRecipients = [];
        this.bccRecipients = [];
        this.subject = '';
        this.isBodyHTML = false;
        this.preferredSendingEmailAddress = null;
      } else {
        this.recipients = [];
      }
      this.body = '';
    }

    addImageAttachment(image) { this._attachments.push(writeTempFile(bridge, 'Bild.png', imageBytes(image, 'png'))); }
    addFileAttachment(filePath) { this._attachments.push(String(filePath)); }
    addDataAttachment(data, mimeType, filename) { this._attachments.push(writeTempFile(bridge, filename || 'Datei', data._bytes)); }

    async send() {
      const r = await bridge.call('ui.compose', {
        kind,
        to: list(kind === 'mail' ? this.toRecipients : this.recipients),
        cc: kind === 'mail' ? list(this.ccRecipients) : [],
        bcc: kind === 'mail' ? list(this.bccRecipients) : [],
        subject: kind === 'mail' ? String(this.subject ?? '') : '',
        body: String(this.body ?? ''),
        isHTML: kind === 'mail' && !!this.isBodyHTML,
        attachments: this._attachments.slice(),
      });
      return r ? r.result : 'unknown';
    }
  };
}

export function createMailClass(bridge) { return createComposeClass(bridge, 'mail'); }
export function createMessageClass(bridge) { return createComposeClass(bridge, 'message'); }

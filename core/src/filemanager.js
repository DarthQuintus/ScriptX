// FileManager wie in Scriptable, über die fs.*-Aufrufe des Hosts.
// FileManager.iCloud() arbeitet im Scripts-Ordner (fs.roots.icloud), FileManager.local() im lokalen Ordner.
import { Data } from './data.js';
import { Image, imageBytes } from './image.js';
import { utf8Encode, base64Encode } from './encoding.js';
import { HostError } from './errors.js';
import { basename, dirname, joinPath, normalize } from './paths.js';
import { msg } from './messages.js';

const UTI_BY_EXT = {
  txt: 'public.plain-text', js: 'com.netscape.javascript-source', json: 'public.json', html: 'public.html',
  htm: 'public.html', css: 'public.css', xml: 'public.xml', csv: 'public.comma-separated-values-text',
  md: 'net.daringfireball.markdown', pdf: 'com.adobe.pdf', png: 'public.png', jpg: 'public.jpeg',
  jpeg: 'public.jpeg', gif: 'com.compuserve.gif', heic: 'public.heic', svg: 'public.svg-image',
  zip: 'public.zip-archive', mp3: 'public.mp3', mp4: 'public.mpeg-4', mov: 'com.apple.quicktime-movie',
  wasm: 'org.webassembly.wasm', stl: 'public.standard-tesselated-geometry-format', '3mf': 'public.3mf',
};

export function createFileManagerClass(bridge) {
  let roots = null;
  const getRoots = () => roots || (roots = bridge.callSync('fs.roots'));
  const stat = (path) => bridge.callSync('fs.stat', { path: String(path) });

  const bookmarks = () => bridge.callSync('fs.bookmarks').bookmarks;
  const xattr = (path, action, name = null, value = null) => bridge.callSync('fs.xattr', { path: String(path), action, name: name === null ? null : String(name), value });

  class FileManager {
    constructor(kind) {
      this._kind = kind;
    }

    static local() { return new FileManager('local'); }
    static iCloud() { return new FileManager('icloud'); }

    // Ordner
    documentsDirectory() { return getRoots()[this._kind]; }
    libraryDirectory() { return joinPath(dirname(getRoots()[this._kind]), 'Library'); }
    cacheDirectory() { return getRoots().cache; }
    temporaryDirectory() { return getRoots().temp; }

    // Lesen
    read(filePath) {
      const p = String(filePath);
      if (!this.fileExists(p)) throw fmNotFound(p);
      return Data.fromFile(p);
    }
    readString(filePath) {
      return bridge.callSync('fs.read', { path: String(filePath), encoding: 'utf8' }).data;
    }
    readImage(filePath) {
      const p = String(filePath);
      if (!this.fileExists(p)) throw fmNotFound(p);
      return Image.fromFile(p);
    }

    // Schreiben
    write(filePath, data) {
      const bytes = data instanceof Data ? data._bytes : utf8Encode(String(data));
      bridge.callSync('fs.write', { path: String(filePath), data: base64Encode(bytes), encoding: 'base64' });
    }
    writeString(filePath, content) {
      bridge.callSync('fs.write', { path: String(filePath), data: String(content), encoding: 'utf8' });
    }
    /** Schreibt PNG, bei Endung .jpg/.jpeg JPEG. */
    writeImage(filePath, image) {
      const jpeg = /\.jpe?g$/i.test(String(filePath));
      this.write(filePath, new Data(imageBytes(image, jpeg ? 'jpeg' : 'png', 0.9)));
    }

    remove(filePath) { bridge.callSync('fs.remove', { path: String(filePath) }); }
    move(sourceFilePath, destinationFilePath) {
      bridge.callSync('fs.move', { from: String(sourceFilePath), to: String(destinationFilePath) });
    }
    copy(sourceFilePath, destinationFilePath) {
      bridge.callSync('fs.copy', { from: String(sourceFilePath), to: String(destinationFilePath) });
    }
    createDirectory(path, intermediateDirectories = false) {
      bridge.callSync('fs.mkdir', { path: String(path), recursive: !!intermediateDirectories });
    }

    // Abfragen
    fileExists(filePath) { return stat(filePath).exists; }
    isDirectory(path) { const s = stat(path); return s.exists && s.isDirectory; }
    listContents(directoryPath) { return bridge.callSync('fs.list', { path: String(directoryPath) }).names; }
    fileName(filePath, includeFileExtension = false) {
      const name = basename(normalize(String(filePath)));
      if (includeFileExtension) return name;
      const dot = name.lastIndexOf('.');
      return dot > 0 ? name.slice(0, dot) : name;
    }
    fileExtension(filePath) {
      const name = basename(String(filePath));
      const dot = name.lastIndexOf('.');
      return dot > 0 ? name.slice(dot + 1) : '';
    }
    joinPath(lhsPath, rhsPath) {
      const l = String(lhsPath), r = String(rhsPath);
      if (!l) return r;
      return l.replace(/\/+$/, '') + '/' + r.replace(/^\/+/, '');
    }
    getUTI(filePath) { return UTI_BY_EXT[this.fileExtension(filePath).toLowerCase()] || 'public.data'; }
    creationDate(filePath) { const s = stat(filePath); return s.exists && s.created != null ? new Date(s.created) : null; }
    modificationDate(filePath) { const s = stat(filePath); return s.exists && s.modified != null ? new Date(s.modified) : null; }
    /** Wie Scriptable: Größe in Kilobyte. */
    fileSize(filePath) { const s = stat(filePath); return s.exists ? s.size / 1000 : null; }

    // iCloud
    isFileStoredIniCloud(filePath) {
      const root = getRoots().icloud;
      const p = normalize(String(filePath));
      return p === root || p.startsWith(root + '/');
    }
    isFileDownloaded(filePath) { const s = stat(filePath); return s.exists && s.downloaded !== false; }
    async downloadFileFromiCloud(filePath) { await bridge.call('fs.download', { path: String(filePath) }); }

    // Lesezeichen (in ScriptX: Einstellungen › Lesezeichen)
    allFileBookmarks() { return bookmarks().map((b) => ({ name: b.name, source: 'host' })); }
    bookmarkExists(name) { return bookmarks().some((b) => b.name === String(name)); }
    bookmarkedPath(name) {
      const b = bookmarks().find((x) => x.name === String(name));
      if (!b) throw new HostError('not_found', msg('Lesezeichen nicht gefunden: {0}', name), 'FileManager.bookmarkedPath');
      return b.path;
    }

    // Tags und erweiterte Attribute
    allTags(filePath) { return bridge.callSync('fs.tags', { path: String(filePath), set: null }).tags; }
    addTag(filePath, tag) {
      const tags = this.allTags(filePath);
      if (!tags.includes(String(tag))) bridge.callSync('fs.tags', { path: String(filePath), set: [...tags, String(tag)] });
    }
    removeTag(filePath, tag) {
      bridge.callSync('fs.tags', { path: String(filePath), set: this.allTags(filePath).filter((t) => t !== String(tag)) });
    }
    allExtendedAttributes(filePath) { return xattr(filePath, 'list').names; }
    readExtendedAttribute(filePath, name) { return xattr(filePath, 'get', name).value; }
    writeExtendedAttribute(filePath, value, name) { xattr(filePath, 'set', name, String(value)); }
    removeExtendedAttribute(filePath, name) { xattr(filePath, 'remove', name); }
  }
  return FileManager;
}

function fmNotFound(p) {
  return new HostError('not_found', msg('Datei nicht gefunden: {0}', p), 'FileManager');
}

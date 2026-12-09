// Script-Liste aus dem Scripts-Ordner, mit Icon und Farbe aus dem Scriptable-Kopf:
//   // Variables used by Scriptable.
//   // These must be at the very top of the file. Do not edit.
//   // icon-color: deep-purple; icon-glyph: magic;
import { basename } from './paths.js';

// Scriptable-Icon-Farben (angenähert). Unbekannte Namen → gray.
export const ICON_COLORS = {
  red: '#E5484D', 'deep-red': '#B4232A', pink: '#E93D82', purple: '#9B59D0', 'deep-purple': '#6E3FC7',
  blue: '#3E8BF7', 'deep-blue': '#2F5BD3', 'light-blue': '#5AC8FA', cyan: '#2EC4D6', teal: '#30A89A',
  green: '#46A758', 'deep-green': '#2B7A3D', 'light-green': '#8BCB5A', yellow: '#F2C94C', orange: '#F28C38',
  brown: '#9C6B4E', 'deep-brown': '#6F4A35', 'light-brown': '#C29A78', gray: '#8E8E93', 'deep-gray': '#555559',
  'light-gray': '#B8B8BD',
};

export function parseHeader(source) {
  const head = source.split('\n', 6).join('\n');
  const color = /icon-color:\s*([\w-]+)\s*;/.exec(head);
  const glyph = /icon-glyph:\s*([\w-]+)\s*;/.exec(head);
  const iconColor = color ? color[1] : 'gray';
  return {
    iconColor,
    iconGlyph: glyph ? glyph[1] : null,
    colorHex: ICON_COLORS[iconColor] || ICON_COLORS.gray,
  };
}

/** Alle .js-Dateien direkt im Scripts-Ordner (wie die Liste in Scriptable), alphabetisch. */
export function listScripts(bridge) {
  const root = bridge.callSync('fs.roots').icloud;
  const names = bridge.callSync('fs.list', { path: root }).names.filter((n) => n.endsWith('.js') && !n.startsWith('.'));
  const scripts = [];
  for (const file of names) {
    const path = `${root}/${file}`;
    const stat = bridge.callSync('fs.stat', { path });
    if (!stat.exists || stat.isDirectory) continue;
    let header = parseHeader('');
    try {
      header = parseHeader(bridge.callSync('fs.read', { path }).data);
    } catch {
      // nicht lesbar (z. B. iCloud-Download fehlgeschlagen) → Standard-Icon
    }
    scripts.push({ name: basename(file).replace(/\.js$/, ''), path, modified: stat.modified, ...header });
  }
  return scripts.sort((a, b) => a.name.localeCompare(b.name, 'de'));
}

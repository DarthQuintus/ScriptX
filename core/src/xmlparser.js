// XMLParser wie in Scriptable (ereignisbasiert wie NSXMLParser):
//   didStartDocument(), didStartElement(name, attributes), foundCharacters(text),
//   didEndElement(name), didEndDocument(), parseErrorOccurred(message); parse() → true/false.

const XML_ENTITIES = { lt: '<', gt: '>', amp: '&', quot: '"', apos: "'" };

export function decodeXMLEntities(s) {
  return s.replace(/&(#x[0-9a-fA-F]+|#\d+|\w+);/g, (all, e) => {
    if (e[0] === '#') {
      const cp = e[1] === 'x' || e[1] === 'X' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
      return Number.isFinite(cp) && cp <= 0x10ffff ? String.fromCodePoint(cp) : all;
    }
    return e in XML_ENTITIES ? XML_ENTITIES[e] : all;
  });
}

export class XMLParser {
  constructor(string) {
    this.string = String(string ?? '');
    this.didStartDocument = () => {};
    this.didEndDocument = () => {};
    this.didStartElement = () => {};
    this.didEndElement = () => {};
    this.foundCharacters = () => {};
    this.parseErrorOccurred = () => {};
  }

  parse() {
    const s = this.string;
    const stack = [];
    let i = 0;
    let started = false;
    const fail = (msg) => {
      this.parseErrorOccurred(`${msg} (Zeichen ${i})`);
      return false;
    };
    this.didStartDocument();
    while (i < s.length) {
      const lt = s.indexOf('<', i);
      const textEnd = lt < 0 ? s.length : lt;
      if (textEnd > i) {
        const text = s.slice(i, textEnd);
        if (stack.length) this.foundCharacters(decodeXMLEntities(text));
        else if (text.trim()) return fail('Text außerhalb des Wurzelelements');
      }
      if (lt < 0) break;
      i = lt;
      if (s.startsWith('<?', i)) {
        const e = s.indexOf('?>', i);
        if (e < 0) return fail('Verarbeitungsanweisung nicht beendet');
        i = e + 2;
      } else if (s.startsWith('<!--', i)) {
        const e = s.indexOf('-->', i);
        if (e < 0) return fail('Kommentar nicht beendet');
        i = e + 3;
      } else if (s.startsWith('<![CDATA[', i)) {
        const e = s.indexOf(']]>', i);
        if (e < 0) return fail('CDATA nicht beendet');
        if (!stack.length) return fail('CDATA außerhalb des Wurzelelements');
        this.foundCharacters(s.slice(i + 9, e));
        i = e + 3;
      } else if (s.startsWith('<!', i)) {
        // DOCTYPE (auch mit [interner Teilmenge])
        let depth = 0, j = i + 2;
        for (; j < s.length; j++) {
          if (s[j] === '[') depth++;
          else if (s[j] === ']') depth--;
          else if (s[j] === '>' && depth <= 0) break;
        }
        if (j >= s.length) return fail('DOCTYPE nicht beendet');
        i = j + 1;
      } else if (s[i + 1] === '/') {
        const e = s.indexOf('>', i);
        if (e < 0) return fail('End-Tag nicht beendet');
        const name = s.slice(i + 2, e).trim();
        const open = stack.pop();
        if (open !== name) return fail(`End-Tag </${name}> passt nicht zu <${open ?? ''}>`);
        this.didEndElement(name);
        i = e + 1;
      } else {
        const m = /^<([A-Za-z_:][\w:.\-]*)/.exec(s.slice(i, i + 256));
        if (!m) return fail('Ungültiges Tag');
        if (!stack.length && started) return fail('Mehr als ein Wurzelelement');
        let j = i + m[0].length;
        const attributes = {};
        const attrRe = /\s*([A-Za-z_:][\w:.\-]*)\s*=\s*("([^"]*)"|'([^']*)')|\s*(\/?>)/y;
        let selfClosing = false, closed = false;
        while (j < s.length) {
          attrRe.lastIndex = j;
          const a = attrRe.exec(s);
          if (!a) return fail(`Ungültiges Attribut in <${m[1]}>`);
          j = attrRe.lastIndex;
          if (a[5]) { selfClosing = a[5] === '/>'; closed = true; break; }
          attributes[a[1]] = decodeXMLEntities(a[3] ?? a[4]);
        }
        if (!closed) return fail(`Tag <${m[1]}> nicht beendet`);
        started = true;
        this.didStartElement(m[1], attributes);
        if (selfClosing) this.didEndElement(m[1]);
        else stack.push(m[1]);
        i = j;
      }
    }
    if (stack.length) return fail(`Element <${stack[stack.length - 1]}> nicht geschlossen`);
    if (!started) return fail('Kein Wurzelelement');
    this.didEndDocument();
    return true;
  }
}

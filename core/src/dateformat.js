// DateFormatter und RelativeDateTimeFormatter wie in Scriptable.
// Muster nach Unicode TR35 (wie NSDateFormatter): yyyy-MM-dd HH:mm, EEEE, d. MMMM, 'Text' usw.
// Namen (Monate, Wochentage) und Datums-/Zeitstile kommen aus Intl; Zeitzone ist die des Systems.

/** "de_DE" (Scriptable) → "de-DE" (Intl). */
export function toIntlLocale(locale) {
  return String(locale || 'en-US').replace(/_/g, '-');
}

function dfPad(n, len) {
  const s = String(Math.abs(n));
  return (n < 0 ? '-' : '') + (s.length >= len ? s : '0'.repeat(len - s.length) + s);
}

/** Zerlegt ein Muster in [{field, len}] und [{text}]. */
export function tokenizeDatePattern(pattern) {
  const out = [];
  const p = String(pattern);
  let i = 0;
  while (i < p.length) {
    const ch = p[i];
    if (ch === "'") {
      if (p[i + 1] === "'") { out.push({ text: "'" }); i += 2; continue; }
      let j = i + 1, text = '';
      while (j < p.length) {
        if (p[j] === "'" && p[j + 1] === "'") { text += "'"; j += 2; continue; }
        if (p[j] === "'") break;
        text += p[j++];
      }
      out.push({ text });
      i = j + 1;
    } else if (/[A-Za-z]/.test(ch)) {
      let j = i;
      while (p[j] === ch) j++;
      out.push({ field: ch, len: j - i });
      i = j;
    } else {
      out.push({ text: ch });
      i++;
    }
  }
  return out;
}

function dfName(locale, opts, date) {
  try {
    return new Intl.DateTimeFormat(locale, opts).format(date);
  } catch {
    return new Intl.DateTimeFormat('en-US', opts).format(date);
  }
}

function dfMonthName(locale, month, width, standalone) {
  const d = new Date(2001, month, 1, 12);
  if (!standalone && width !== 'narrow') {
    // Formatform (z. B. polnisch „stycznia“): aus „d. MMMM“ den Monatsteil holen
    try {
      const parts = new Intl.DateTimeFormat(locale, { day: 'numeric', month: width }).formatToParts(d);
      const m = parts.find((x) => x.type === 'month');
      if (m) return m.value;
    } catch { /* Fallback unten */ }
  }
  return dfName(locale, { month: width }, d);
}

function dfDayPeriod(locale, date) {
  try {
    const parts = new Intl.DateTimeFormat(locale, { hour: 'numeric', hour12: true }).formatToParts(date);
    const p = parts.find((x) => x.type === 'dayPeriod');
    if (p) return p.value;
  } catch { /* Fallback unten */ }
  return date.getHours() < 12 ? 'AM' : 'PM';
}

function dfZone(date, len, field) {
  const off = -date.getTimezoneOffset();
  const sign = off >= 0 ? '+' : '-';
  const h = dfPad(Math.floor(Math.abs(off) / 60), 2), m = dfPad(Math.abs(off) % 60, 2);
  if ((field === 'X') && off === 0) return 'Z';
  if (field === 'Z') {
    if (len <= 3) return `${sign}${h}${m}`;
    if (len === 4) return `GMT${sign}${h}:${m}`;
    return off === 0 ? 'Z' : `${sign}${h}:${m}`;
  }
  // x/X: 1 → +01, 2 → +0100, 3 → +01:00
  if (len === 1) return `${sign}${h}${m === '00' ? '' : m}`;
  if (len === 2 || len === 4) return `${sign}${h}${m}`;
  return `${sign}${h}:${m}`;
}

export function formatDatePattern(date, pattern, locale = 'en-US') {
  const loc = toIntlLocale(locale);
  let out = '';
  for (const t of tokenizeDatePattern(pattern)) {
    if (t.text !== undefined) { out += t.text; continue; }
    const n = t.len;
    switch (t.field) {
      case 'G': out += date.getFullYear() > 0 ? (n === 4 ? 'Anno Domini' : 'AD') : (n === 4 ? 'Before Christ' : 'BC'); break;
      case 'y': case 'u': case 'Y': {
        const y = date.getFullYear();
        out += n === 2 ? dfPad(y % 100, 2) : dfPad(y, n);
        break;
      }
      case 'Q': case 'q': {
        const q = Math.floor(date.getMonth() / 3) + 1;
        out += n <= 2 ? dfPad(q, n) : n === 3 ? `Q${q}` : `${q}. Quartal`;
        break;
      }
      case 'M': case 'L': {
        const m = date.getMonth();
        if (n <= 2) out += dfPad(m + 1, n);
        else out += dfMonthName(loc, m, n === 3 ? 'short' : n === 4 ? 'long' : 'narrow', t.field === 'L');
        break;
      }
      case 'd': out += dfPad(date.getDate(), n); break;
      case 'D': {
        const start = new Date(date.getFullYear(), 0, 1);
        out += dfPad(Math.round((new Date(date.getFullYear(), date.getMonth(), date.getDate()) - start) / 864e5) + 1, n);
        break;
      }
      case 'E': case 'e': case 'c': {
        if ((t.field === 'e' || t.field === 'c') && n <= 2) {
          out += dfPad(((date.getDay() + 6) % 7) + 1, n); // Montag = 1 (wie de-DE)
          break;
        }
        const width = n <= 3 ? 'short' : n === 4 ? 'long' : 'narrow';
        out += dfName(loc, { weekday: n === 6 ? 'short' : width }, date);
        break;
      }
      case 'a': case 'b': case 'B': out += dfDayPeriod(loc, date); break;
      case 'h': out += dfPad(date.getHours() % 12 || 12, n); break;
      case 'H': out += dfPad(date.getHours(), n); break;
      case 'K': out += dfPad(date.getHours() % 12, n); break;
      case 'k': out += dfPad(date.getHours() || 24, n); break;
      case 'm': out += dfPad(date.getMinutes(), n); break;
      case 's': out += dfPad(date.getSeconds(), n); break;
      case 'S': out += String(dfPad(date.getMilliseconds(), 3) + '000000').slice(0, n); break;
      case 'A': out += dfPad(((date.getHours() * 60 + date.getMinutes()) * 60 + date.getSeconds()) * 1000 + date.getMilliseconds(), n); break;
      case 'Z': case 'x': case 'X': out += dfZone(date, n, t.field); break;
      case 'z': case 'O': case 'v': case 'V': {
        try {
          const parts = new Intl.DateTimeFormat(loc, { timeZoneName: n >= 4 ? 'long' : 'short' }).formatToParts(date);
          out += (parts.find((x) => x.type === 'timeZoneName') || {}).value || dfZone(date, 4, 'Z');
        } catch {
          out += dfZone(date, 4, 'Z');
        }
        break;
      }
      default: out += t.field.repeat(n);
    }
  }
  return out;
}

function dfEscape(s) {
  return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/** Liest ein Datum nach Muster; null, wenn der Text nicht passt. */
export function parseDatePattern(text, pattern, locale = 'en-US') {
  const loc = toIntlLocale(locale);
  const fields = [];
  let re = '^';
  for (const t of tokenizeDatePattern(pattern)) {
    if (t.text !== undefined) { re += t.text === ' ' ? '\\s+' : dfEscape(t.text); continue; }
    const n = t.len;
    const num = n === 1 ? '(\\d+)' : `(\\d{${n}})`;
    switch (t.field) {
      case 'y': case 'u': case 'Y': re += n === 2 ? '(\\d{2})' : '(\\d{1,4})'; fields.push({ f: 'y', n }); break;
      case 'M': case 'L':
        if (n <= 2) { re += n === 1 ? '(\\d{1,2})' : num; fields.push({ f: 'M', n }); }
        else {
          const width = n === 3 ? 'short' : 'long';
          const names = [];
          for (let m = 0; m < 12; m++) names.push(dfMonthName(loc, m, width, false), dfMonthName(loc, m, width, true));
          re += `(${[...new Set(names)].sort((a, b) => b.length - a.length).map(dfEscape).join('|')})`;
          fields.push({ f: 'MN', width });
        }
        break;
      case 'd': re += n === 1 ? '(\\d{1,2})' : num; fields.push({ f: 'd' }); break;
      case 'H': case 'k': re += n === 1 ? '(\\d{1,2})' : num; fields.push({ f: 'H' }); break;
      case 'h': case 'K': re += n === 1 ? '(\\d{1,2})' : num; fields.push({ f: 'h' }); break;
      case 'm': re += n === 1 ? '(\\d{1,2})' : num; fields.push({ f: 'm' }); break;
      case 's': re += n === 1 ? '(\\d{1,2})' : num; fields.push({ f: 's' }); break;
      case 'S': re += '(\\d+)'; fields.push({ f: 'S' }); break;
      case 'a': re += '([^\\s\\d]+)'; fields.push({ f: 'a' }); break;
      case 'E': case 'e': case 'c': re += n <= 2 && t.field !== 'E' ? '\\d+' : '[^\\s\\d,.]+\\.?'; break;
      case 'Z': case 'x': case 'X': re += '(Z|GMT|[+-]\\d{2}:?(?:\\d{2})?|GMT[+-]\\d{2}:\\d{2})'; fields.push({ f: 'Z' }); break;
      default: re += '.+?';
    }
  }
  const m = new RegExp(re + '$', 'i').exec(String(text).trim());
  if (!m) return null;
  const v = { y: 2000, M: 1, d: 1, H: 0, m: 0, s: 0, S: 0, pm: null, zone: null };
  fields.forEach((fd, i) => {
    const raw = m[i + 1];
    switch (fd.f) {
      case 'y': v.y = Number(raw) + (fd.n === 2 ? 2000 : 0); break;
      case 'M': v.M = Number(raw); break;
      case 'MN': {
        const low = raw.toLowerCase();
        for (let k = 0; k < 12; k++) {
          if ([dfMonthName(loc, k, fd.width, false), dfMonthName(loc, k, fd.width, true)].some((x) => x.toLowerCase() === low)) { v.M = k + 1; break; }
        }
        break;
      }
      case 'd': v.d = Number(raw); break;
      case 'H': v.H = Number(raw) % 24; break;
      case 'h': v.H = Number(raw) % 12; break;
      case 'm': v.m = Number(raw); break;
      case 's': v.s = Number(raw); break;
      case 'S': v.S = Math.round(Number('0.' + raw) * 1000); break;
      case 'a': v.pm = raw.toLowerCase() === dfDayPeriod(loc, new Date(2001, 0, 1, 15)).toLowerCase() || /^p/i.test(raw); break;
      case 'Z': v.zone = raw; break;
    }
  });
  if (v.pm === true && v.H < 12) v.H += 12;
  if (v.M < 1 || v.M > 12 || v.d < 1 || v.d > 31 || v.m > 59 || v.s > 60) return null;
  if (v.zone !== null) {
    let off = 0;
    const z = /([+-])(\d{2}):?(\d{2})?/.exec(v.zone);
    if (z) off = (z[1] === '-' ? -1 : 1) * (Number(z[2]) * 60 + Number(z[3] || 0));
    return new Date(Date.UTC(v.y, v.M - 1, v.d, v.H, v.m, v.s, v.S) - off * 60000);
  }
  return new Date(v.y, v.M - 1, v.d, v.H, v.m, v.s, v.S);
}

const DF_STYLES = { none: undefined, short: 'short', medium: 'medium', long: 'long', full: 'full' };

/** Baut die DateFormatter-Klasse; defaultLocale() liefert die Gerätesprache (z. B. "de_DE"). */
export function createDateFormatterClass(defaultLocale = () => 'en_US') {
  class DateFormatter {
    constructor() {
      this.dateFormat = '';
      this.locale = defaultLocale();
      this._dateStyle = 'none';
      this._timeStyle = 'none';
    }

    string(date) {
      const d = date instanceof Date ? date : new Date(date);
      if (this.dateFormat) return formatDatePattern(d, this.dateFormat, this.locale);
      if (this._dateStyle === 'none' && this._timeStyle === 'none') return '';
      const opts = {};
      if (DF_STYLES[this._dateStyle]) opts.dateStyle = DF_STYLES[this._dateStyle];
      if (DF_STYLES[this._timeStyle]) opts.timeStyle = DF_STYLES[this._timeStyle];
      return new Intl.DateTimeFormat(toIntlLocale(this.locale), opts).format(d);
    }

    date(str) {
      if (this.dateFormat) return parseDatePattern(str, this.dateFormat, this.locale);
      const t = Date.parse(str);
      return Number.isNaN(t) ? null : new Date(t);
    }

    useNoDateStyle() { this._dateStyle = 'none'; }
    useShortDateStyle() { this._dateStyle = 'short'; }
    useMediumDateStyle() { this._dateStyle = 'medium'; }
    useLongDateStyle() { this._dateStyle = 'long'; }
    useFullDateStyle() { this._dateStyle = 'full'; }
    useNoTimeStyle() { this._timeStyle = 'none'; }
    useShortTimeStyle() { this._timeStyle = 'short'; }
    useMediumTimeStyle() { this._timeStyle = 'medium'; }
    useLongTimeStyle() { this._timeStyle = 'long'; }
    useFullTimeStyle() { this._timeStyle = 'full'; }
  }
  return DateFormatter;
}

const RDF_UNITS = [
  ['year', 365 * 864e5], ['month', 30 * 864e5], ['week', 7 * 864e5], ['day', 864e5],
  ['hour', 36e5], ['minute', 6e4], ['second', 1e3],
];

export function createRelativeDateTimeFormatterClass(defaultLocale = () => 'en_US') {
  class RelativeDateTimeFormatter {
    constructor() {
      this.locale = defaultLocale();
      this._numeric = 'always';
      this._style = 'long';
    }

    string(date, referenceDate) {
      const diff = new Date(date).getTime() - new Date(referenceDate).getTime();
      let unit = 'second', value = Math.round(diff / 1000);
      for (const [u, ms] of RDF_UNITS) {
        if (Math.abs(diff) >= ms) { unit = u; value = Math.round(diff / ms); break; }
      }
      const fmt = new Intl.RelativeTimeFormat(toIntlLocale(this.locale), { numeric: this._numeric, style: this._style });
      return fmt.format(value, unit);
    }

    useNamedDateTimeStyle() { this._numeric = 'auto'; }
    useNumericDateTimeStyle() { this._numeric = 'always'; }
    useSpellOutUnitsStyle() { this._style = 'long'; }
    useFullUnitsStyle() { this._style = 'long'; }
    useShortUnitsStyle() { this._style = 'short'; }
    useAbbreviatedUnitsStyle() { this._style = 'narrow'; }
  }
  return RelativeDateTimeFormatter;
}

// Phase 2: reine JS-Klassen (ohne Host).
import { test, eq, ok } from './harness.js';
import { Point, Size, Rect } from '../src/geometry.js';
import { Color, setColorAppearance } from '../src/color.js';
import { Font } from '../src/font.js';
import { UUID } from '../src/uuid.js';
import { XMLParser } from '../src/xmlparser.js';
import { Data } from '../src/data.js';
import { formatDatePattern, parseDatePattern, createDateFormatterClass, createRelativeDateTimeFormatterClass } from '../src/dateformat.js';

test('Geometrie: Point, Size, Rect mit abgeleiteten Werten', () => {
  const r = new Rect(10, 20, 100, 50);
  eq([r.minX, r.midX, r.maxX, r.minY, r.midY, r.maxY], [10, 60, 110, 20, 45, 70]);
  eq(r.origin, new Point(10, 20));
  eq(r.size, new Size(100, 50));
  r.size = new Size(4, 6);
  eq([r.width, r.height], [4, 6]);
});

test('Color: Hex mit und ohne #, Kurzform, Alpha, Kanäle', () => {
  const c = new Color('#ff8000');
  eq(c.hex, 'FF8000');
  eq([c.red, Math.round(c.green * 255), c.blue, c.alpha], [1, 128, 0, 1]);
  eq(new Color('0F0').hex, '00FF00');
  eq(new Color('#11223380').alpha.toFixed(2), '0.50');
  eq(new Color('112233', 0.25).alpha, 0.25);
  eq(Color.clear().alpha, 0);
  eq(Color.white().hex, 'FFFFFF');
});

test('Color.dynamic folgt dem Erscheinungsmodus', () => {
  let dark = false;
  setColorAppearance(() => dark);
  const c = Color.dynamic(Color.white(), Color.black());
  eq(c.hex, 'FFFFFF');
  dark = true;
  eq(c.hex, '000000');
  eq(c.toJSON(), { light: { hex: 'FFFFFF', alpha: 1 }, dark: { hex: '000000', alpha: 1 } });
  setColorAppearance(null);
});

test('Font: Systemschriften, Gewichte, Varianten und Textstile', () => {
  eq(Font.boldSystemFont(13).toJSON(), { name: 'system', size: 13, weight: 'bold', design: 'default' });
  eq(Font.semiboldRoundedSystemFont(12).design, 'rounded');
  eq(Font.semiboldMonospacedSystemFont(12).weight, 'semibold');
  eq(Font.heavySystemFont(9).weight, 'heavy');
  eq(Font.mediumSystemFont(9).weight, 'medium');
  eq(Font.italicSystemFont(10).italic, true);
  eq(Font.headline().textStyle, 'headline');
  eq(new Font('Menlo', 11).toJSON(), { name: 'Menlo', size: 11 });
});

test('UUID: Format und Eindeutigkeit', () => {
  const a = UUID.string();
  ok(/^[0-9A-F]{8}-[0-9A-F]{4}-4[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$/.test(a), a);
  ok(a !== UUID.string());
});

test('Data: Text, Base64, Bytes', () => {
  const d = Data.fromString('Grüße');
  eq(d.toBase64String(), 'R3LDvMOfZQ==');
  eq(Data.fromBase64String('R3LDvMOfZQ==').toRawString(), 'Grüße');
  eq(Data.fromBytes([1, 2, 255]).getBytes(), [1, 2, 255]);
  eq(Data.fromBase64String('%%%'), null);
});

test('XMLParser: Elemente, Attribute, Text, Entitäten, CDATA', () => {
  const ev = [];
  const p = new XMLParser(`<?xml version="1.0"?><!-- k --><rss v="2.0"><item id='1'>A &amp; B</item><x/><d><![CDATA[<roh>]]></d></rss>`);
  p.didStartDocument = () => ev.push('start');
  p.didStartElement = (n, a) => ev.push(`<${n}${JSON.stringify(a)}`);
  p.foundCharacters = (t) => ev.push(`"${t}"`);
  p.didEndElement = (n) => ev.push(`</${n}`);
  p.didEndDocument = () => ev.push('end');
  eq(p.parse(), true);
  eq(ev, ['start', '<rss{"v":"2.0"}', '<item{"id":"1"}', '"A & B"', '</item', '<x{}', '</x', '<d{}', '"<roh>"', '</d', '</rss', 'end']);
});

test('XMLParser: Fehler werden gemeldet', () => {
  let err = null;
  const p = new XMLParser('<a><b></a>');
  p.parseErrorOccurred = (e) => { err = e; };
  eq(p.parse(), false);
  ok(err && err.includes('passt nicht'), err);
});

test('DateFormatter: Muster formatieren', () => {
  const d = new Date(2026, 2, 7, 9, 5, 3, 42);
  eq(formatDatePattern(d, 'yyyy-MM-dd HH:mm:ss.SSS'), '2026-03-07 09:05:03.042');
  eq(formatDatePattern(d, "d. MMMM yy 'um' H:mm", 'de_DE'), '7. März 26 um 9:05');
  eq(formatDatePattern(d, 'EEEE, MMM d', 'en_US'), 'Saturday, Mar 7');
  eq(formatDatePattern(d, 'EEE', 'de_DE').replace('.', ''), 'Sa');
  eq(formatDatePattern(d, "h:mm a 'o''clock'", 'en_US'), "9:05 AM o'clock");
});

test('DateFormatter: Muster lesen', () => {
  const d = parseDatePattern('2026-03-07 09:05', 'yyyy-MM-dd HH:mm');
  eq([d.getFullYear(), d.getMonth(), d.getDate(), d.getHours(), d.getMinutes()], [2026, 2, 7, 9, 5]);
  const m = parseDatePattern('7. März 2026', 'd. MMMM yyyy', 'de_DE');
  eq([m.getMonth(), m.getDate()], [2, 7]);
  const z = parseDatePattern('2026-03-07T09:05:00Z', "yyyy-MM-dd'T'HH:mm:ssZ");
  eq(z.toISOString(), '2026-03-07T09:05:00.000Z');
  eq(parseDatePattern('kein Datum', 'yyyy-MM-dd'), null);
});

test('DateFormatter-Klasse: Stile, Standard-Locale, leer ohne Format', () => {
  const DateFormatter = createDateFormatterClass(() => 'de_DE');
  const f = new DateFormatter();
  eq(f.locale, 'de_DE');
  eq(f.string(new Date()), '');
  f.useShortDateStyle();
  eq(f.string(new Date(2026, 11, 24)), '24.12.26');
  f.dateFormat = 'dd.MM.yyyy';
  eq(f.date('24.12.2026').getDate(), 24);
});

test('RelativeDateTimeFormatter: numerisch und benannt', () => {
  const R = createRelativeDateTimeFormatterClass(() => 'de_DE');
  const f = new R();
  const ref = new Date(2026, 0, 10, 12);
  eq(f.string(new Date(2026, 0, 9, 12), ref), 'vor 1 Tag');
  f.useNamedDateTimeStyle();
  eq(f.string(new Date(2026, 0, 9, 12), ref), 'gestern');
  f.locale = 'en_US';
  f.useNumericDateTimeStyle();
  eq(f.string(new Date(2026, 0, 10, 15), ref), 'in 3 hours');
});

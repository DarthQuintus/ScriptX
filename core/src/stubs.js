// Platzhalter für Scriptable-Klassen, die ScriptX noch nicht kann.
// Statt "Color is not defined" bekommt das Script eine klare Meldung mit der geplanten Phase.
import { msg } from './messages.js';

export class NotImplementedError extends Error {
  constructor(api, phase) {
    super(typeof phase === 'number' ? msg('{0} ist in ScriptX noch nicht umgesetzt (geplant: Phase {1}).', api, phase) : msg('{0} ist in ScriptX noch nicht umgesetzt (noch nicht eingeplant).', api));
    this.name = 'NotImplementedError';
    this.api = api;
    this.phase = phase;
  }
}

// Alle globalen Scriptable-Klassen/-Objekte mit der Phase, in der sie kommen (siehe PLAN.md).
export const SCRIPTABLE_APIS = {
  // Phase 2 – Grundbefehle
  Color: 2, Font: 2, Point: 2, Size: 2, Rect: 2, Data: 2, DateFormatter: 2, RelativeDateTimeFormatter: 2,
  Device: 2, FileManager: 2, Keychain: 2, Request: 2, Script: 2, Timer: 2, UUID: 2, URLScheme: 2, XMLParser: 2,
  // Phase 3 – Fenster und Dialoge
  Alert: 3, UITable: 3, UITableRow: 3, UITableCell: 3, WebView: 3, QuickLook: 3, DocumentPicker: 3,
  ShareSheet: 3, Pasteboard: 3, Safari: 3, Photos: 3, DatePicker: 3, Mail: 3, Message: 3, Image: 3,
  // Phase 4 – Widgets
  ListWidget: 4, WidgetStack: 4, WidgetText: 4, WidgetImage: 4, WidgetDate: 4, WidgetSpacer: 4,
  DrawContext: 4, LinearGradient: 4, Path: 4, SFSymbol: 4,
  // Phase 5 – Anbindung ans System
  Notification: 5, CallbackURL: 5, Location: 5,
  // Phase 9 – Kalender, Kontakte, Sprache
  Calendar: 9, CalendarEvent: 9, Reminder: 9, RecurrenceRule: 9, Contact: 9,
  ContactsContainer: 9, ContactsGroup: 9, Speech: 9, Dictation: 9,
};

// Diese Eigenschaften dürfen ohne Fehler gelesen werden (typeof, String(), Debugger …).
const SAFE_PROPS = new Set(['name', 'length', 'toString', 'valueOf', 'constructor', 'prototype', 'call', 'apply', 'bind']);

function createStub(api, phase) {
  const fail = () => { throw new NotImplementedError(api, phase); };
  const target = { [api]: function () {} }[api];
  return new Proxy(target, {
    get(t, prop, receiver) {
      if (typeof prop === 'symbol' || SAFE_PROPS.has(prop)) return Reflect.get(t, prop, receiver);
      return fail();
    },
    set: fail,
    construct: fail,
    apply: fail,
  });
}

/** Platzhalter für alle Scriptable-APIs, die nicht in `implemented` stehen. */
export function createStubs(implemented = {}) {
  const stubs = {};
  for (const [api, phase] of Object.entries(SCRIPTABLE_APIS)) {
    if (!(api in implemented)) stubs[api] = createStub(api, phase);
  }
  return stubs;
}

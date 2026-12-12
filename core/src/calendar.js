// Calendar, CalendarEvent, Reminder und RecurrenceRule wie in Scriptable (cal.*-Aufrufe, Fähigkeit calendar).
// Lesen ist asynchron; save()/remove() sind wie in Scriptable synchron.
import { Color } from './color.js';
import { HostError } from './errors.js';
import { msg } from './messages.js';

const calMs = (d) => (d instanceof Date && !Number.isNaN(d.getTime()) ? d.getTime() : null);
const calDate = (v) => (typeof v === 'number' ? new Date(v) : null);
const calText = (v) => (v === null || v === undefined ? '' : String(v));
const calDay = (base, offset) => new Date(base.getFullYear(), base.getMonth(), base.getDate() + offset);

/** Zeitraum [start, ende) eines Tages bzw. einer Woche; offset 0 = heute/diese Woche. firstWeekday: 1 = Sonntag … 7 = Samstag. */
export function calendarRange(unit, offset, firstWeekday = 2, now = new Date()) {
  if (unit === 'day') return [calDay(now, offset), calDay(now, offset + 1)];
  const back = (now.getDay() + 1 - firstWeekday + 7) % 7;
  return [calDay(now, -back + offset * 7), calDay(now, -back + (offset + 1) * 7)];
}

// Namensteil → [Einheit, Versatz]
const CAL_RANGES = {
  Today: ['day', 0], Tomorrow: ['day', 1], Yesterday: ['day', -1],
  ThisWeek: ['week', 0], NextWeek: ['week', 1], LastWeek: ['week', -1],
};

export class RecurrenceRule {
  constructor() {
    throw new TypeError(msg('RecurrenceRule hat keinen Konstruktor – z. B. RecurrenceRule.daily(1) verwenden.'));
  }

  toJSON() { return { ...this._rule }; }
}

function makeRule(frequency, interval, extra = {}) {
  const n = Number(interval);
  if (!(n >= 1)) throw new TypeError(msg('RecurrenceRule: interval muss mindestens 1 sein.'));
  const r = Object.create(RecurrenceRule.prototype);
  r._rule = { frequency, interval: Math.floor(n), ...extra };
  return r;
}

// Jede Regel gibt es dreimal: ohne Ende, …EndDate(…, datum) und …OccurrenceCount(…, anzahl).
function defineRule(name, frequency, fields) {
  const build = (args, end) => {
    const extra = {};
    fields.forEach((f, i) => { if (Array.isArray(args[i + 1])) extra[f] = args[i + 1].map(Number); });
    return makeRule(frequency, args[0], { ...extra, ...end });
  };
  RecurrenceRule[name] = (...args) => build(args, {});
  RecurrenceRule[`${name}EndDate`] = (...args) => {
    const endDate = calMs(args[fields.length + 1]);
    if (endDate === null) throw new TypeError(msg('RecurrenceRule.{0}EndDate braucht ein gültiges Enddatum.', name));
    return build(args, { endDate });
  };
  RecurrenceRule[`${name}OccurrenceCount`] = (...args) => build(args, { count: Math.max(1, Math.floor(Number(args[fields.length + 1]) || 1)) });
}
for (const f of ['daily', 'weekly', 'monthly', 'yearly']) defineRule(f, f, []);
defineRule('complexWeekly', 'weekly', ['daysOfTheWeek', 'setPositions']);
defineRule('complexMonthly', 'monthly', ['daysOfTheWeek', 'daysOfTheMonth', 'setPositions']);
defineRule('complexYearly', 'yearly', ['daysOfTheWeek', 'monthsOfTheYear', 'weeksOfTheYear', 'daysOfTheYear', 'setPositions']);

/**
 * @param {object} bridge  Bridge des Laufs
 * @param {{Alert: Function, DatePicker: Function}} ui  für presentPicker/presentCreate/presentEdit
 */
export function createCalendarClasses(bridge, { Alert, DatePicker }) {
  const firstWeekday = () => bridge.info().firstWeekday || 2;
  const range = (name) => calendarRange(...CAL_RANGES[name], firstWeekday());
  const cancelledBy = (what) => new HostError('cancelled', msg('{0}: abgebrochen.', what), what);

  // ---- Kalender und Erinnerungslisten

  class Calendar {
    constructor() {
      throw new TypeError(msg('Calendar hat keinen Konstruktor – z. B. Calendar.forEvents() verwenden.'));
    }

    get identifier() { return this._id; }
    get title() { return this._title; }
    set title(v) { this._title = calText(v); }
    get color() { return this._color; }
    set color(v) { if (v instanceof Color) this._color = v; }
    get isSubscribed() { return this._subscribed; }
    get allowsContentModifications() { return this._writable; }

    supportsAvailability(availability) { return this._availabilities.includes(String(availability)); }

    save() {
      const r = bridge.callSync('cal.saveCalendar', { id: this._id, type: this._type, title: this._title, color: this._color.hex });
      this._id = r.id;
    }

    remove() { bridge.callSync('cal.removeCalendar', { id: this._id }); }

    static async forEvents() { return (await loadCalendars('event')).list; }
    static async forReminders() { return (await loadCalendars('reminder')).list; }
    static forEventsByTitle(title) { return calendarByTitle('event', title); }
    static forRemindersByTitle(title) { return calendarByTitle('reminder', title); }
    static defaultForEvents() { return defaultCalendar('event'); }
    static defaultForReminders() { return defaultCalendar('reminder'); }

    static async createForReminders(title) {
      return calendarFromHost(bridge.callSync('cal.saveCalendar', { id: null, type: 'reminder', title: calText(title), color: null }));
    }

    static async findOrCreateForReminders(title) {
      const { list } = await loadCalendars('reminder');
      return list.find((c) => c.title === String(title)) ?? Calendar.createForReminders(title);
    }

    static async presentPicker(allowMultiple = false) {
      const { list } = await loadCalendars('event');
      const chosen = new Set();
      for (;;) {
        const a = new Alert();
        a.title = msg('Kalender auswählen');
        for (const c of list) a.addAction(`${chosen.has(c) ? '✓ ' : ''}${c.title}`);
        if (allowMultiple) a.addAction(msg('Fertig'));
        a.addCancelAction(msg('Abbrechen'));
        const i = await a.presentSheet();
        if (i < 0) return [];
        if (!allowMultiple) return [list[i]];
        if (i >= list.length) return list.filter((c) => chosen.has(c));
        if (!chosen.delete(list[i])) chosen.add(list[i]);
      }
    }
  }

  function calendarFromHost(p) {
    const c = Object.create(Calendar.prototype);
    c._title = p.title ?? '';
    c._color = new Color(p.color ?? '#8e8e93');
    c._id = p.id ?? null;
    c._type = p.type ?? 'event';
    c._subscribed = !!p.isSubscribed;
    c._writable = p.allowsContentModifications !== false;
    c._availabilities = p.availabilities ?? [];
    return c;
  }

  async function loadCalendars(type) {
    const r = await bridge.call('cal.calendars', { type });
    const list = r.calendars.map(calendarFromHost);
    return { list, standard: list.find((c) => c._id === r.defaultId) ?? null };
  }

  async function calendarByTitle(type, title) {
    const found = (await loadCalendars(type)).list.find((c) => c.title === String(title));
    if (!found) throw new HostError('not_found', msg('Kein Kalender „{0}“ gefunden.', title), 'Calendar');
    return found;
  }

  async function defaultCalendar(type) {
    const { standard } = await loadCalendars(type);
    if (!standard) throw new HostError('not_found', msg('Kein Standardkalender eingestellt.'), 'Calendar');
    return standard;
  }

  /** Kennungen für den Host: null = alle Kalender. */
  function calendarIds(calendars) {
    if (calendars === null || calendars === undefined) return null;
    return (Array.isArray(calendars) ? calendars : [calendars]).map((c) => c._id);
  }

  const calendarMap = (r) => new Map(r.calendars.map((p) => [p.id, calendarFromHost(p)]));

  /** Gemeinsam für Termin und Erinnerung: Wiederholungen, erst mit save() übertragen. */
  class CalendarItem {
    addRecurrenceRule(recurrenceRule) {
      if (!(recurrenceRule instanceof RecurrenceRule)) throw new TypeError(msg('addRecurrenceRule erwartet eine RecurrenceRule.'));
      this._rules.push(recurrenceRule.toJSON());
    }

    removeAllRecurrenceRules() {
      this._rules = [];
      this._clearRules = true;
    }

    get identifier() { return this._id; }
  }

  function initItem(item, p, calendars) {
    item.title = p.title ?? '';
    item.notes = p.notes ?? '';
    item.calendar = (p.calendarId && calendars.get(p.calendarId)) ?? null;
    item._id = p.id ?? null;
    item._rules = [];
    item._clearRules = false;
  }

  function itemJSON(item) {
    return {
      id: item._id,
      title: calText(item.title),
      notes: calText(item.notes),
      calendarId: item.calendar ? item.calendar._id : null,
      recurrence: item._rules.length || item._clearRules ? { clear: item._clearRules, add: item._rules } : null,
    };
  }

  // ---- Termine

  class CalendarEvent extends CalendarItem {
    constructor() {
      super();
      const start = new Date();
      start.setMinutes(0, 0, 0);
      start.setHours(start.getHours() + 1);
      fillEvent(this, { start: start.getTime(), end: start.getTime() + 3600000 }, new Map());
    }

    get attendees() { return this._attendees.map((a) => ({ ...a })); }

    save() {
      if (calMs(this.startDate) === null || calMs(this.endDate) === null) throw new TypeError(msg('CalendarEvent braucht startDate und endDate.'));
      const r = bridge.callSync('cal.saveEvent', {
        ...itemJSON(this),
        location: calText(this.location),
        start: calMs(this.startDate),
        end: calMs(this.endDate),
        isAllDay: !!this.isAllDay,
        availability: this.availability ?? null,
        timeZone: this.timeZone ?? null,
        occurrence: this._occurrence,
      });
      this._id = r.id;
      this._occurrence = r.occurrence ?? null;
      this._rules = [];
      this._clearRules = false;
    }

    remove() { bridge.callSync('cal.removeEvent', { id: this._id, occurrence: this._occurrence }); }

    /** Auf dem Mac: Titel, Ort und Notiz in einem Dialog, danach Beginn und Ende. */
    async presentEdit() {
      const a = new Alert();
      a.title = this._id ? 'Termin bearbeiten' : 'Neuer Termin';
      a.addTextField('Titel', this.title);
      a.addTextField('Ort', this.location);
      a.addTextField('Notizen', this.notes);
      a.addAction(msg('Weiter'));
      a.addCancelAction(msg('Abbrechen'));
      if ((await a.presentAlert()) < 0) throw cancelledBy('CalendarEvent');
      const pick = async (date, min) => {
        const p = new DatePicker();
        p.initialDate = date;
        p.minimumDate = min;
        return this.isAllDay ? p.pickDate() : p.pickDateAndTime();
      };
      const start = await pick(this.startDate, null);
      const length = Math.max(0, this.endDate - this.startDate);
      const end = await pick(new Date(start.getTime() + length), start);
      this.title = a.textFieldValue(0);
      this.location = a.textFieldValue(1);
      this.notes = a.textFieldValue(2);
      this.startDate = start;
      this.endDate = end;
      this.save();
      return this;
    }

    static presentCreate() { return new CalendarEvent().presentEdit(); }

    static async between(startDate, endDate, calendars) {
      const r = await bridge.call('cal.events', { start: calMs(startDate), end: calMs(endDate), calendarIds: calendarIds(calendars) });
      const map = calendarMap(r);
      return r.events.map((p) => fillEvent(Object.create(CalendarEvent.prototype), p, map));
    }
  }

  for (const name of Object.keys(CAL_RANGES)) {
    CalendarEvent[name[0].toLowerCase() + name.slice(1)] = (calendars) => CalendarEvent.between(...range(name), calendars);
  }

  function fillEvent(e, p, calendars) {
    initItem(e, p, calendars);
    e.location = p.location ?? '';
    e.startDate = calDate(p.start);
    e.endDate = calDate(p.end);
    e.isAllDay = !!p.isAllDay;
    e.availability = p.availability ?? 'busy';
    e.timeZone = p.timeZone ?? null;
    e._attendees = p.attendees ?? [];
    e._occurrence = p.occurrence ?? null;
    return e;
  }

  // ---- Erinnerungen

  class Reminder extends CalendarItem {
    constructor() {
      super();
      fillReminder(this, {}, new Map());
    }

    get completionDate() { return this._completionDate; }
    get creationDate() { return this._creationDate; }

    get isOverdue() {
      if (this.isCompleted || !(this.dueDate instanceof Date)) return false;
      const limit = this.dueDateIncludesTime ? new Date() : calDay(new Date(), 0);
      return this.dueDate < limit;
    }

    save() {
      const r = bridge.callSync('cal.saveReminder', {
        ...itemJSON(this),
        isCompleted: !!this.isCompleted,
        priority: Number(this.priority) || 0,
        due: calMs(this.dueDate),
        dueIncludesTime: !!this.dueDateIncludesTime,
      });
      this._id = r.id;
      this._completionDate = calDate(r.completionDate);
      this._creationDate = calDate(r.creationDate);
      this._rules = [];
      this._clearRules = false;
    }

    remove() { bridge.callSync('cal.removeReminder', { id: this._id }); }

    static all(calendars) { return loadReminders('all', calendars); }
    static allCompleted(calendars) { return loadReminders('completed', calendars); }
    static allIncomplete(calendars) { return loadReminders('incomplete', calendars); }
    /** Alle mit Fälligkeit. */
    static async scheduled(calendars) { return (await loadReminders('incomplete', calendars)).filter((r) => r.dueDate); }
    static allDueBetween(startDate, endDate, calendars) { return dueBetween('all', startDate, endDate, calendars); }
    static completedDueBetween(startDate, endDate, calendars) { return dueBetween('completed', startDate, endDate, calendars); }
    static incompleteDueBetween(startDate, endDate, calendars) { return dueBetween('incomplete', startDate, endDate, calendars); }
    static async completedBetween(startDate, endDate, calendars) {
      return (await loadReminders('completed', calendars)).filter((r) => r.completionDate && r.completionDate >= startDate && r.completionDate < endDate);
    }
  }

  for (const name of Object.keys(CAL_RANGES)) {
    for (const status of ['all', 'completed', 'incomplete']) {
      Reminder[`${status}Due${name}`] = (calendars) => dueBetween(status, ...range(name), calendars);
    }
  }
  for (const name of ['Today', 'ThisWeek', 'LastWeek']) {
    Reminder[`completed${name}`] = (calendars) => Reminder.completedBetween(...range(name), calendars);
  }

  function fillReminder(r, p, calendars) {
    initItem(r, p, calendars);
    r.isCompleted = !!p.isCompleted;
    r.priority = p.priority ?? 0;
    r.dueDate = calDate(p.due);
    r.dueDateIncludesTime = p.dueIncludesTime ?? true;
    r._completionDate = calDate(p.completionDate);
    r._creationDate = calDate(p.creationDate);
    return r;
  }

  async function loadReminders(status, calendars) {
    const r = await bridge.call('cal.reminders', { status, calendarIds: calendarIds(calendars) });
    const map = calendarMap(r);
    return r.reminders.map((p) => fillReminder(Object.create(Reminder.prototype), p, map));
  }

  async function dueBetween(status, start, end, calendars) {
    return (await loadReminders(status, calendars)).filter((r) => r.dueDate && r.dueDate >= start && r.dueDate < end);
  }

  return { Calendar, CalendarEvent, Reminder, RecurrenceRule };
}

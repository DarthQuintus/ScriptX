// Phase 9: Kalender, Erinnerungen, Kontakte, Standort, Sprache, Fotos, Lesezeichen/Tags, Widget-Bedienelemente.
import { test, eq, ok, throws } from './harness.js';
import { createBridge } from '../src/bridge.js';
import { runScript } from '../src/runtime.js';
import { calendarRange } from '../src/calendar.js';
import { createMockHost } from '../../hosts/test/mock-host.js';

async function run(source, hostOpts = {}, opts = {}) {
  const host = createMockHost(hostOpts);
  const r = await runScript(source, { bridge: createBridge(host.transport), name: 'T', ...opts });
  const logs = host.state.logs.map((l) => l.text);
  if (!r.ok) throw new Error('Script fehlgeschlagen: ' + logs.join(' | '));
  return { host, logs, r };
}
const at = (h, d = 0) => { const x = new Date(); return new Date(x.getFullYear(), x.getMonth(), x.getDate() + d, h).getTime(); };

test('Kalender: Zeiträume für Tage und Wochen', () => {
  const now = new Date(2026, 11, 10, 15); // Donnerstag
  const s = (r) => r.map((d) => `${d.getMonth() + 1}-${d.getDate()} ${d.getHours()}`).join(' / ');
  eq(s(calendarRange('day', 0, 2, now)), '12-10 0 / 12-11 0');
  eq(s(calendarRange('day', -1, 2, now)), '12-9 0 / 12-10 0');
  eq(s(calendarRange('week', 0, 2, now)), '12-7 0 / 12-14 0');
  eq(s(calendarRange('week', 1, 1, now)), '12-13 0 / 12-20 0');
  eq(s(calendarRange('week', 0, 2, new Date(2026, 11, 13))), '12-7 0 / 12-14 0'); // Sonntag gehört zur alten Woche
});

test('Kalender: auflisten, suchen, Liste anlegen, ändern, löschen', async () => {
  const { logs, host } = await run(`
    const all = await Calendar.forEvents()
    console.log(all.map(c => c.title).join(), all[0].color.hex, all[1].isSubscribed, all[0].supportsAvailability("free"), all[1].supportsAvailability("free"))
    console.log((await Calendar.defaultForReminders()).title, (await Calendar.forEventsByTitle("Feiertage")).identifier)
    try { await Calendar.forEventsByTitle("x") } catch (e) { console.log(e.code) }
    const a = await Calendar.findOrCreateForReminders("Neu"), b = await Calendar.findOrCreateForReminders("Neu")
    console.log(a.identifier === b.identifier)
    b.title = "Anders"; b.color = Color.red(); b.save(); console.log((await Calendar.forReminders()).map(c => c.title).join())
    b.remove(); console.log((await Calendar.forReminders()).length)`);
  eq(logs, ['Privat,Feiertage FF0000 true true false', 'Einkaufen k2', 'not_found', 'true', 'Einkaufen,Anders', '1']);
  eq(host.state.calendars.length, 3);
});

test('CalendarEvent: lesen, filtern, anlegen mit Wiederholung, löschen', async () => {
  const events = [
    { id: 'a', title: 'Heute', calendarId: 'k1', start: at(10), end: at(11), isAllDay: false, attendees: [{ name: 'Ada', isCurrentUser: false }] },
    { id: 'b', title: 'Morgen', calendarId: 'k2', start: at(10, 1), end: at(11, 1) },
  ];
  const { logs, host } = await run(`
    const t = await CalendarEvent.today()
    console.log(t.length, t[0].title, t[0].calendar.title, t[0].startDate instanceof Date, t[0].attendees[0].name, t[0].notes === "")
    console.log((await CalendarEvent.tomorrow([await Calendar.defaultForEvents()])).length, (await CalendarEvent.tomorrow()).length)
    const e = new CalendarEvent()
    e.title = "Neu"; e.calendar = await Calendar.defaultForEvents()
    e.startDate = new Date(2030, 0, 1, 9); e.endDate = new Date(2030, 0, 1, 10)
    e.addRecurrenceRule(RecurrenceRule.complexWeeklyOccurrenceCount(2, [2, 4], [1], 5)); e.save()
    console.log(!!e.identifier); e.title = "Anders"; e.save()
    console.log((await CalendarEvent.between(new Date(2030, 0, 1), new Date(2030, 0, 2))).map(x => x.title).join())
    e.remove(); console.log((await CalendarEvent.between(new Date(2030, 0, 1), new Date(2030, 0, 2))).length)`, { events });
  eq(logs, ['1 Heute Privat true Ada true', '0 1', 'true', 'Anders', '0']);
  const saves = host.state.calls.filter((c) => c.name === 'cal.saveEvent').map((c) => c.params.recurrence);
  eq(saves, [{ clear: false, add: [{ frequency: 'weekly', interval: 2, daysOfTheWeek: [2, 4], setPositions: [1], count: 5 }] }, null]);
});

test('RecurrenceRule: Varianten und falsche Werte', async () => {
  const { logs } = await run(`
    const j = (r) => console.log(JSON.stringify(r))
    j(RecurrenceRule.daily(1)); j(RecurrenceRule.monthlyEndDate(2, new Date(0))); j(RecurrenceRule.complexYearly(1, [1], [2], [3], [4], [5]))
    for (const f of [() => RecurrenceRule.daily(0), () => RecurrenceRule.dailyEndDate(1, "x"), () => new RecurrenceRule()]) try { f() } catch (e) { console.log(e.name) }`);
  eq(logs, ['{"frequency":"daily","interval":1}', '{"frequency":"monthly","interval":2,"endDate":0}',
    '{"frequency":"yearly","interval":1,"daysOfTheWeek":[1],"monthsOfTheYear":[2],"weeksOfTheYear":[3],"daysOfTheYear":[4],"setPositions":[5]}',
    'TypeError', 'TypeError', 'TypeError']);
});

test('Reminder: filtern, überfällig, anlegen, erledigen, löschen', async () => {
  const reminders = [
    { id: '1', title: 'alt', calendarId: 'r1', isCompleted: false, due: at(0, -20), dueIncludesTime: true },
    { id: '2', title: 'heute', calendarId: 'r1', isCompleted: false, due: at(0), dueIncludesTime: false },
    { id: '3', title: 'fertig', calendarId: 'r1', isCompleted: true, due: at(5), completionDate: at(0) },
    { id: '4', title: 'ohne', calendarId: 'r1', isCompleted: false },
  ];
  const { logs, host } = await run(`
    const t = (l) => l.map(r => r.title).join()
    console.log(t(await Reminder.all()), "|", t(await Reminder.scheduled()), "|", t(await Reminder.allDueToday()), "|", t(await Reminder.incompleteDueToday()), "|", t(await Reminder.completedToday()))
    console.log((await Reminder.allIncomplete()).map(r => r.isOverdue).join())
    const r = new Reminder(); r.title = "neu"; r.calendar = await Calendar.defaultForReminders(); r.dueDate = new Date(2030, 0, 1); r.dueDateIncludesTime = false; r.save()
    r.isCompleted = true; r.save(); console.log(r.completionDate instanceof Date, t(await Reminder.allCompleted()))
    r.remove(); console.log(t(await Reminder.allCompleted()))`, { reminders });
  eq(logs, ['alt,heute,fertig,ohne | alt,heute | heute,fertig | heute | fertig', 'true,false,false', 'true fertig,neu', 'fertig']);
  eq(host.state.calls.find((c) => c.name === 'cal.saveReminder').params.dueIncludesTime, false);
});

test('Contact: lesen, ändern, gesammelt speichern, Gruppen', async () => {
  const contacts = [{ id: 'p1', containerId: 'c1', groups: ['g1'], givenName: 'Ada', emailAddresses: [{ label: 'Privat', value: 'a@example.com' }], birthday: 0, dates: [{ label: 'x', date: 86400000 }], available: ['givenName'] },
    { id: 'p2', containerId: 'c2', givenName: 'Bob' }];
  const { logs, host } = await run(`
    const c = await ContactsContainer.default()
    const l = await Contact.all([c]); const p = l[0]
    console.log(l.length, p.givenName, p.familyName === "", p.emailAddresses[0].value, p.birthday.getTime(), p.dates[0].value.getTime(), p.isGiveNameAvailable, p.isNoteAvailable)
    const [g] = await ContactsGroup.all([c]); console.log(g.name, (await Contact.inGroups([g]))[0].identifier)
    const n = new Contact(); n.givenName = "Neu"; n.phoneNumbers = [{ value: "1" }]; const before = n.identifier
    Contact.add(n); p.jobTitle = "Chefin"; Contact.update(p); g.addMember(n)
    await Contact.persistChanges(); console.log(n.identifier !== before); await Contact.persistChanges()`, { contacts, contactGroups: [{ id: 'g1', name: 'Team', containerId: 'c1' }] });
  eq(logs, ['1 Ada true a@example.com 0 86400000 true false', 'Team p1', 'true']);
  eq(host.state.contactChanges.map((c) => c.type), ['addContact', 'updateContact', 'addMember']);
  const [add, upd, mem] = host.state.contactChanges;
  eq([add.containerId, add.contact.phoneNumbers, 'image' in upd.contact, upd.contact.dates[0].date, mem.group.id, mem.contact.givenName], [null, [{ value: '1' }], false, 86400000, 'g1', 'Neu']);
});

test('Contact: nach Fehler bleiben die Änderungen vorgemerkt', async () => {
  const { logs, host } = await run(`
    Contact.add(new Contact())
    for (let i = 0; i < 2; i++) try { await Contact.persistChanges() } catch (e) { console.log(e.message) }`, { contactsFail: true });
  eq(logs, ['Speichern fehlgeschlagen', 'Speichern fehlgeschlagen']);
  eq(host.state.calls.filter((c) => c.name === 'contacts.persist').map((c) => c.params.changes.length), [1, 1]);
});

test('Location, Speech, Dictation', async () => {
  const { logs, host } = await run(`
    Location.setAccuracyToKilometer()
    const p = await Location.current(); const [o] = await Location.reverseGeocode(p.latitude, p.longitude, "de")
    console.log(p.latitude, o.locality, o.locale); Speech.speak("Hallo"); console.log(await Dictation.start("de"))`);
  eq(logs, ['52.5 Berlin de', 'Diktat de']);
  eq([host.state.accuracy, host.state.spoken], ['kilometer', ['Hallo']]);
  eq((await run('try { await Dictation.start() } catch (e) { console.log(e.code) }', { dictation: null })).logs, ['cancelled']);
});

test('Ohne Fähigkeit: klare Meldung statt Absturz', async () => {
  const { logs } = await run(`
    for (const f of [() => CalendarEvent.today(), () => Contact.all(), () => Location.current(), () => Dictation.start(), () => Photos.latestPhoto()])
      try { await f(); console.log("kein Fehler") } catch (e) { console.log(e.name) }
    Speech.speak("x")`, { capabilities: ['fs'] });
  eq(logs.slice(0, 5), Array(5).fill('UnsupportedError'));
});

test('FileManager: Lesezeichen, Tags, erweiterte Attribute', async () => {
  const { logs } = await run(`
    const fm = FileManager.local(), f = "/icloud/a.txt"
    console.log(fm.bookmarkExists("B"), fm.bookmarkedPath("B"), JSON.stringify(fm.allFileBookmarks()))
    try { fm.bookmarkedPath("x") } catch (e) { console.log(e.code) }
    fm.addTag(f, "Rot"); fm.addTag(f, "Rot"); fm.addTag(f, "Neu"); fm.removeTag(f, "Rot"); console.log(fm.allTags(f).join())
    fm.writeExtendedAttribute(f, "w", "n"); console.log(fm.readExtendedAttribute(f, "n"), fm.allExtendedAttributes(f).join())
    fm.removeExtendedAttribute(f, "n"); console.log(fm.allExtendedAttributes(f).length)`, { files: { '/icloud/a.txt': 'x' }, bookmarks: [{ name: 'B', path: '/b' }] });
  eq(logs, ['true /b [{"name":"B","source":"host"}]', 'not_found', 'Neu', 'w n', '0']);
});

test('Photos: neueste Bilder und Löschen', async () => {
  const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
  const { logs, host } = await run(`
    console.log((await Photos.latestPhotos(5)).length, (await Photos.latestPhoto()).size.width)
    try { await Photos.latestScreenshot() } catch (e) { console.log(e.code) }
    await Photos.removeLatestPhotos(2)`, { photos: { photo: [png, png] } });
  eq(logs, ['2 1', 'not_found']);
  eq(host.state.photosRemoved, { kind: 'photo', count: 2 });
});

test('args, config und console: neue Mitglieder', async () => {
  const { logs } = await run(`
    console.log(args.length, args.all.join(), args.widgetAction.id, args.widgetAction.isOn, JSON.stringify(args.siriShortcutArguments), config.runsInAccessoryWidget)
    console.logError("a"); logError("b"); logWarning("c"); log("d")`, {},
  { args: { plainTexts: ['a'], urls: ['b'], widgetAction: { id: 'x', isOn: true } }, config: { runsInWidget: true, widgetFamily: 'accessoryCircular' } });
  eq(logs, ['2 a,b x true {} true', 'a', 'b', 'c', 'd']);
});

test('btoa und atob sind global, auch in Modulen und überschreibbar', async () => {
  const { logs } = await run(`
    console.log(btoa("user:pass"), atob("dXNlcjpwYXNz"), importModule("b64").x)
    { const btoa = () => "eigenes"; console.log(btoa()) }`, { files: { '/icloud/b64.js': 'module.exports = { x: btoa("a") }' } });
  eq(logs, ['dXNlcjpwYXNz user:pass YQ==', 'eigenes']);
});

test('Widgets: Fortschritt, Knöpfe, Schalter, Aktion, durchsichtiger Hintergrund', async () => {
  const { r, logs } = await run(`
    const w = new ListWidget(); w.backgroundStyle = "transparent"
    const p = w.addProgress(140, { progressColor: Color.red() }); p.addText("x")
    const l = w.addProgress(30, { style: "linear", thickness: 9 }); console.log(l.size.width, l.size.height)
    w.addButton("Los", { id: "go" }); w.addRefreshButton("Neu"); w.addToggle("An", true, { id: "t" })
    const s = w.addStack(); s.setAction("Tipp", { id: "s" })
    for (const f of [() => w.addButton("x"), () => w.addToggle("x", true, {}), () => s.setAction("x", { id: "" })]) try { f() } catch (e) { console.log(e.name) }
    Script.setWidget(w)`);
  eq(logs, ['120 9', 'TypeError', 'TypeError', 'TypeError']);
  const c = r.widget.children;
  eq(r.widget.backgroundStyle, 'transparent');
  eq([c[0].progress.style, c[0].progress.value, c[0].progress.thickness, c[0].children.length], ['circular', 100, 5, 1]);
  eq(c.slice(2, 5), [{ type: 'button', title: 'Los', action: 'go' }, { type: 'button', title: 'Neu', action: null }, { type: 'toggle', title: 'An', action: 't', isOn: true }]);
  eq(c[5].action, { title: 'Tipp', id: 's' });
});

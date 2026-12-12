// Ein Script-Lauf: wann er fertig ist, Script.complete(), Abbrechen und laufende Timer.
// Wie in Scriptable endet ein Lauf nicht schon, wenn der oberste Code durch ist, sondern erst,
// wenn keine Host-Aufrufe (Netz, Dialoge …) und keine Timer mehr ausstehen – oder Script.complete() kommt.
import { HostError } from './errors.js';
import { msg } from './messages.js';

// Schließt der Nutzer das Fenster einer WebView, ist das Script für ihn zu Ende. Rührt es sich danach so viele
// Sekunden lang nicht mehr (nur noch Timer oder Abfragen an die geschlossene Seite), wird der Lauf beendet.
const QUIET_SECONDS_AFTER_CLOSE = 3;

export function createRun(bridge) {
  let pending = 0;
  let timers = 0;
  let mainDone = false;
  let finished = false;
  let cancelled = false;
  let resolveEnd;
  const ended = new Promise((r) => { resolveEnd = r; });
  const output = { shortcutOutput: undefined, widget: undefined, menuBar: undefined };

  function finish(result) {
    if (finished) return;
    finished = true;
    resolveEnd(result);
  }

  // Offen ist nichts mehr – aber .then-Ketten des Scripts laufen evtl. noch. Darum erst nach einer
  // Runde über den Host (sys.sleep 0 = neuer Makrotask, alle Microtasks sind dann abgearbeitet) erneut prüfen.
  let probing = false;
  const isIdle = () => mainDone && pending === 0 && timers === 0;
  function checkIdle() {
    if (finished || probing || !isIdle()) return;
    probing = true;
    bridge.call('sys.sleep', { ms: 0 }).then(
      () => { probing = false; if (isIdle()) finish({ ok: true, reason: 'idle' }); },
      () => { probing = false; if (isIdle()) finish({ ok: true, reason: 'idle' }); },
    );
  }

  let openWindows = 0; // offene Fenster und Dialoge (web.present, ui.*, widget.present)
  let openWork = 0;    // offene Aufrufe, auf die sich das Warten lohnt (Netz, KI, Dateien …)
  let activity = 0;    // zählt Aufrufe, die zeigen, dass das Script noch etwas tut
  let closeWatch = 0;  // gültige Beobachtung nach dem Schließen; jede neue ersetzt die alte
  const kindOf = (name) => {
    if (name === 'web.present' || name === 'widget.present' || name.startsWith('ui.')) return 'window';
    // tools.wait hält den Lauf offen, solange Werkzeuge bereitstehen – ein geschlossenes Fenster beendet ihn trotzdem.
    if (name.startsWith('web.') || name === 'sys.sleep' || name === 'log.write' || name === 'tools.wait') return 'idle';
    return 'work';
  };

  async function windowClosed() {
    const watch = ++closeWatch;
    let quiet = 0;
    let seen = activity;
    while (quiet < QUIET_SECONDS_AFTER_CLOSE) {
      await bridge.call('sys.sleep', { ms: 1000 });
      // Ein anderes Fenster ist offen: Dessen Schließen entscheidet neu.
      if (finished || watch !== closeWatch || openWindows > 0) return;
      quiet = openWork === 0 && seen === activity ? quiet + 1 : 0;
      seen = activity;
    }
    bridge.callSync('log.write', { level: 'log', text: 'Fenster geschlossen – Script beendet.' });
    cancelled = true; // Schleifen, die das Schließen nicht bemerken, sollen nicht weiterlaufen
    finish({ ok: true, reason: 'closed' });
  }

  const cancelledError = () => new HostError('cancelled', msg('Script wurde abgebrochen.'), 'Script');

  // Bridge für das Script: zählt offene Aufrufe; nach dem Abbrechen schlägt jeder Aufruf fehl.
  // log.write bleibt immer erlaubt, damit Meldungen nach dem Ende nicht verloren gehen.
  const guarded = {
    info: bridge.info,
    supports: bridge.supports,
    on: bridge.on,
    callSync(name, params) {
      if (cancelled && name !== 'log.write') throw cancelledError();
      if (kindOf(name) === 'work') activity++;
      return bridge.callSync(name, params);
    },
    call(name, params) {
      if (cancelled) return Promise.reject(cancelledError());
      const counts = name !== 'sys.sleep'; // Timer zählen über addTimer
      const kind = kindOf(name);
      if (counts) pending++;
      if (kind === 'window') openWindows++;
      if (kind === 'work') { openWork++; activity++; }
      const done = () => {
        if (counts) pending--;
        if (kind === 'window') openWindows--;
        if (kind === 'work') { openWork--; activity++; }
        Promise.resolve().then(checkIdle);
      };
      return bridge.call(name, params).then(
        (r) => { done(); if (name === 'web.present') windowClosed().catch(() => {}); if (cancelled) throw cancelledError(); return r; },
        (e) => { done(); throw cancelled ? cancelledError() : e; },
      );
    },
  };

  return {
    bridge: guarded,
    output,
    ended,
    get finished() { return finished; },
    get cancelled() { return cancelled; },
    addTimer() { timers++; },
    removeTimer() { timers--; Promise.resolve().then(checkIdle); },
    mainFinished() { mainDone = true; checkIdle(); },
    mainFailed(error) { finish({ ok: false, error }); },
    complete() { finish({ ok: true, reason: 'complete' }); },
    cancel() {
      if (finished) return false;
      cancelled = true;
      finish({ ok: false, error: cancelledError() });
      return true;
    },
  };
}

// Ein Script-Lauf: wann er fertig ist, Script.complete(), Abbrechen und laufende Timer.
// Wie in Scriptable endet ein Lauf nicht schon, wenn der oberste Code durch ist, sondern erst,
// wenn keine Host-Aufrufe (Netz, Dialoge …) und keine Timer mehr ausstehen – oder Script.complete() kommt.
import { HostError } from './errors.js';

export function createRun(bridge) {
  let pending = 0;
  let timers = 0;
  let mainDone = false;
  let finished = false;
  let cancelled = false;
  let resolveEnd;
  const ended = new Promise((r) => { resolveEnd = r; });
  const output = { shortcutOutput: undefined, widget: undefined };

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

  const cancelledError = () => new HostError('cancelled', 'Script wurde abgebrochen.', 'Script');

  // Bridge für das Script: zählt offene Aufrufe; nach dem Abbrechen schlägt jeder Aufruf fehl.
  // log.write bleibt immer erlaubt, damit Meldungen nach dem Ende nicht verloren gehen.
  const guarded = {
    info: bridge.info,
    supports: bridge.supports,
    on: bridge.on,
    callSync(name, params) {
      if (cancelled && name !== 'log.write') throw cancelledError();
      return bridge.callSync(name, params);
    },
    call(name, params) {
      if (cancelled) return Promise.reject(cancelledError());
      const counts = name !== 'sys.sleep'; // Timer zählen über addTimer
      if (counts) pending++;
      const done = () => {
        if (counts) pending--;
        Promise.resolve().then(checkIdle);
      };
      return bridge.call(name, params).then(
        (r) => { done(); if (cancelled) throw cancelledError(); return r; },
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

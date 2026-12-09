// Timer wie in Scriptable. Gewartet wird im Host (sys.sleep), weil JSContext kein setTimeout hat.

export function createTimerClass(bridge, run) {
  class Timer {
    constructor() {
      this.timeInterval = 0; // Millisekunden
      this.repeats = false;
      this._active = false;
      this._gen = 0;
    }

    schedule(callback) {
      this.invalidate();
      const gen = ++this._gen;
      this._active = true;
      run.addTimer();
      const tick = () => {
        bridge.call('sys.sleep', { ms: Math.max(0, Number(this.timeInterval) || 0) }).then(
          () => {
            if (gen !== this._gen || !this._active || run.finished) return;
            try {
              callback(this);
            } finally {
              if (gen === this._gen && this._active && this.repeats && !run.finished) tick();
              else if (gen === this._gen && this._active) this._stop();
            }
          },
          () => { if (gen === this._gen && this._active) this._stop(); },
        );
      };
      tick();
    }

    invalidate() {
      if (this._active) this._stop();
      this._gen++;
    }

    _stop() {
      this._active = false;
      run.removeTimer();
    }

    static schedule(timeInterval, repeats, callback) {
      const t = new Timer();
      t.timeInterval = timeInterval;
      t.repeats = !!repeats;
      t.schedule(callback);
      return t;
    }
  }
  return Timer;
}

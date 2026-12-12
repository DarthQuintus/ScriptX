// Notification wie in Scriptable. Anzeigen und Planen übernimmt der Host (sys.notify …, Fähigkeit notify).
import { UUID } from './uuid.js';
import { msg } from './messages.js';

const textOrNull = (v) => (v === null || v === undefined || v === '' ? null : String(v));
const dateOrNull = (ms) => (typeof ms === 'number' ? new Date(ms) : null);

/**
 * @param {object} bridge  Bridge des Laufs
 * @param {string} scriptName  Vorgabe für notification.scriptName
 * @param {object|null} current  Mitteilung, aus der das Script gestartet wurde (Host-Form, args.notification)
 */
export function createNotificationClass(bridge, scriptName, current) {
  class Notification {
    constructor() {
      this.identifier = UUID.string();
      this.title = '';
      this.subtitle = '';
      this.body = '';
      this.preferredContentHeight = null; // nur iOS, ohne Wirkung
      this.badge = null;
      this.threadIdentifier = '';
      this.userInfo = {};
      this.sound = null;
      this.openURL = null;
      this.scriptName = scriptName;
      this.actions = [];
      this._trigger = null;
      this._deliveryDate = null;
      this._nextTriggerDate = null;
    }

    get deliveryDate() { return this._deliveryDate; }
    get nextTriggerDate() { return this._nextTriggerDate; }

    addAction(title, url, destructive = false) {
      this.actions.push({ title: String(title), url: textOrNull(url), destructive: !!destructive });
    }

    setTriggerDate(date) {
      const ms = date instanceof Date ? date.getTime() : NaN;
      if (Number.isNaN(ms)) throw new TypeError(msg('Notification.setTriggerDate braucht ein gültiges Datum.'));
      this._trigger = { type: 'date', date: ms };
    }

    setDailyTrigger(hour, minute, repeats = false) {
      this._trigger = { type: 'calendar', weekday: null, hour: Number(hour), minute: Number(minute), repeats: !!repeats };
    }

    /** weekday: 1 = Sonntag … 7 = Samstag */
    setWeeklyTrigger(weekday, hour, minute, repeats = false) {
      this._trigger = { type: 'calendar', weekday: Number(weekday), hour: Number(hour), minute: Number(minute), repeats: !!repeats };
    }

    async schedule() {
      const params = {
        id: String(this.identifier),
        title: String(this.title ?? ''),
        subtitle: String(this.subtitle ?? ''),
        body: String(this.body ?? ''),
        sound: textOrNull(this.sound),
        badge: typeof this.badge === 'number' ? this.badge : null,
        threadId: String(this.threadIdentifier ?? ''),
        openURL: textOrNull(this.openURL),
        scriptName: textOrNull(this.scriptName),
        userInfo: this.userInfo ?? {},
        actions: this.actions,
        trigger: this._trigger,
      };
      await bridge.call('sys.notify', params);
    }

    async remove() {
      const ids = [String(this.identifier)];
      await bridge.call('sys.notifyRemove', { state: 'pending', ids });
      await bridge.call('sys.notifyRemove', { state: 'delivered', ids });
    }

    static current() { return currentNotification; }
    static resetCurrent() { currentNotification = null; }
    static allPending() { return load('pending'); }
    static allDelivered() { return load('delivered'); }
    static async removeAllPending() { await bridge.call('sys.notifyRemove', { state: 'pending', ids: null }); }
    static async removeAllDelivered() { await bridge.call('sys.notifyRemove', { state: 'delivered', ids: null }); }
    static async removePending(identifiers) { await bridge.call('sys.notifyRemove', { state: 'pending', ids: identifiers.map(String) }); }
    static async removeDelivered(identifiers) { await bridge.call('sys.notifyRemove', { state: 'delivered', ids: identifiers.map(String) }); }
  }

  function fromHost(p) {
    const n = new Notification();
    n.identifier = p.id ?? n.identifier;
    n.title = p.title ?? '';
    n.subtitle = p.subtitle ?? '';
    n.body = p.body ?? '';
    n.sound = p.sound ?? null;
    n.badge = p.badge ?? null;
    n.threadIdentifier = p.threadId ?? '';
    n.openURL = p.openURL ?? null;
    n.scriptName = p.scriptName ?? null;
    n.userInfo = p.userInfo ?? {};
    n.actions = p.actions ?? [];
    n._trigger = p.trigger ?? null;
    n._deliveryDate = dateOrNull(p.deliveryDate);
    n._nextTriggerDate = dateOrNull(p.nextTriggerDate);
    return n;
  }

  async function load(state) {
    const r = await bridge.call('sys.notifications', { state });
    return r.notifications.map(fromHost);
  }

  let currentNotification = current ? fromHost(current) : null;
  return Notification;
}

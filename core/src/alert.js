// Alert wie in Scriptable: Modell im Kern, Anzeige über ui.alert im Host.

/** Textfeld eines Alerts. Tastatur-, Farb- und Ausrichtungs-Einstellungen gibt es auf dem Mac nicht – sie werden angenommen und ignoriert. */
class AlertTextField {
  constructor(placeholder, text, secure) {
    this.placeholder = placeholder === undefined || placeholder === null ? '' : String(placeholder);
    this.text = text === undefined || text === null ? '' : String(text);
    this.isSecure = !!secure;
    this.textColor = null;
    this.font = null;
    this.minimumFontSize = null;
    this.autocorrect = true;
  }
}
for (const m of ['setDefaultKeyboard', 'setNumberPadKeyboard', 'setDecimalPadKeyboard', 'setNumbersAndPunctuationKeyboard',
  'setPhonePadKeyboard', 'setWebSearchKeyboard', 'setEmailAddressKeyboard', 'setURLKeyboard', 'setTwitterKeyboard',
  'leftAlignText', 'centerAlignText', 'rightAlignText']) {
  AlertTextField.prototype[m] = function () {};
}

export function createAlertClass(bridge) {
  class Alert {
    constructor() {
      this.title = '';
      this.message = '';
      this._actions = [];
      this._cancel = null;
      this._fields = [];
      this._values = [];
    }

    addAction(title) { this._actions.push({ title: String(title), style: 'default' }); }
    addDestructiveAction(title) { this._actions.push({ title: String(title), style: 'destructive' }); }
    /** Wie in Scriptable gibt es nur eine Abbrechen-Aktion; sie liefert -1. */
    addCancelAction(title) { this._cancel = { title: String(title), style: 'cancel' }; }

    addTextField(placeholder, text) {
      const f = new AlertTextField(placeholder, text, false);
      this._fields.push(f);
      return f;
    }

    addSecureTextField(placeholder, text) {
      const f = new AlertTextField(placeholder, text, true);
      this._fields.push(f);
      return f;
    }

    textFieldValue(index) {
      const i = Number(index);
      if (i in this._values) return this._values[i];
      const f = this._fields[i];
      return f ? f.text : null;
    }

    present() { return this.presentAlert(); }
    presentAlert() { return this._present(false); }
    presentSheet() { return this._present(true); }

    async _present(sheet) {
      const actions = this._actions.slice();
      // Ohne Aktionen bekäme der Nutzer keinen Knopf – dann wenigstens „OK“.
      if (!actions.length && !this._cancel) actions.push({ title: 'OK', style: 'default' });
      if (this._cancel) actions.push(this._cancel);
      const r = await bridge.call('ui.alert', {
        title: String(this.title ?? ''),
        message: String(this.message ?? ''),
        actions,
        textFields: this._fields.map((f) => ({ placeholder: f.placeholder, text: f.text, secure: f.isSecure })),
        sheet,
      });
      this._values = this._fields.map((f, i) => (r.texts && typeof r.texts[i] === 'string' ? r.texts[i] : f.text));
      const index = typeof r.index === 'number' ? r.index : -1;
      if (index < 0 || index >= actions.length || actions[index].style === 'cancel') return -1;
      return index;
    }
  }
  return Alert;
}

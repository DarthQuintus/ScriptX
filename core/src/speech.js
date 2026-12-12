// Speech und Dictation wie in Scriptable (sys.speak, sys.dictate; Fähigkeit speech).
import { HostError, logCallbackError } from './errors.js';
import { msg } from './messages.js';

export function createSpeech(bridge) {
  return {
    /** Ohne Rückgabe wie in Scriptable; der Lauf endet erst, wenn der Text gesprochen ist. */
    speak(text) {
      bridge.call('sys.speak', { text: String(text ?? '') }).catch((e) => logCallbackError(bridge, 'Speech.speak', e));
    },
  };
}

export function createDictation(bridge) {
  return {
    async start(locale = null) {
      const r = await bridge.call('sys.dictate', { locale: locale ? String(locale) : null });
      if (!r || typeof r.text !== 'string') throw new HostError('cancelled', msg('{0}: abgebrochen.', 'Dictation'), 'Dictation');
      return r.text;
    },
  };
}

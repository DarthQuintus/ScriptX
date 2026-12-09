// Device wie in Scriptable. Angaben aus host.info (device, locale, languages, darkMode).
import { Size } from './geometry.js';

export function createDevice(bridge) {
  const info = () => bridge.info();
  const dev = () => info().device || {};
  const screen = () => dev().screen || { width: 0, height: 0, scale: 1 };
  return {
    name: () => dev().name ?? 'ScriptX',
    systemName: () => dev().systemName ?? info().platform,
    systemVersion: () => dev().systemVersion ?? '',
    model: () => dev().model ?? info().platform,
    isPhone: () => dev().kind === 'phone',
    isPad: () => dev().kind === 'pad',
    screenSize: () => new Size(screen().width, screen().height),
    screenResolution: () => new Size(screen().width * screen().scale, screen().height * screen().scale),
    screenScale: () => screen().scale,
    screenBrightness: () => 1,
    setScreenBrightness: () => {},
    isInPortrait: () => screen().height > screen().width,
    isInPortraitUpsideDown: () => false,
    isInLandscapeLeft: () => screen().width >= screen().height,
    isInLandscapeRight: () => false,
    isFaceUp: () => false,
    isFaceDown: () => false,
    batteryLevel: () => (dev().battery?.level ?? 1),
    isDischarging: () => dev().battery?.state === 'discharging',
    isCharging: () => dev().battery?.state === 'charging',
    isFullyCharged: () => (dev().battery?.state ?? 'full') === 'full',
    preferredLanguages: () => [...(info().languages || [])],
    /** Scriptable-Form mit Unterstrich, z. B. "de_DE". */
    locale: () => String(info().locale || 'en-US').replace(/-/g, '_'),
    language: () => String(info().locale || 'en').split(/[-_]/)[0],
    isUsingDarkAppearance: () => !!info().darkMode,
    volume: () => 0,
  };
}

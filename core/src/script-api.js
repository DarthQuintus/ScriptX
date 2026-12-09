// Script und URLScheme wie in Scriptable.

export function createScriptObject(run, name) {
  return {
    name: () => name,
    complete: () => run.complete(),
    setShortcutOutput: (value) => { run.output.shortcutOutput = value; },
    setWidget: (widget) => { run.output.widget = widget; },
  };
}

export function createURLScheme(name, queryParameters) {
  return {
    /** Auf dem Mac öffnet scriptx:// das Script in ScriptX (Phase 5). */
    forRunningScript: () => `scriptx://run?scriptName=${encodeURIComponent(name)}`,
    allParameters: () => ({ ...(queryParameters || {}) }),
    parameter: (n) => (queryParameters || {})[n] ?? null,
  };
}

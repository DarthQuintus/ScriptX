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
    /**
     * Auf dem Mac öffnet scriptx:// das Script in ScriptX. Wie bei Scriptable steht der Name im Pfad (nicht in der
     * Query), damit Scripts mit `URLScheme.forRunningScript() + "?p=…"` Parameter anhängen können.
     */
    forRunningScript: () => `scriptx:///run/${encodeURIComponent(name)}`,
    forOpeningScript: () => `scriptx:///open/${encodeURIComponent(name)}`,
    forOpeningScriptSettings: () => `scriptx:///open/${encodeURIComponent(name)}`,
    allParameters: () => ({ ...(queryParameters || {}) }),
    parameter: (n) => (queryParameters || {})[n] ?? null,
  };
}

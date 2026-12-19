// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: deep-purple; icon-glyph: tools;

// Werkzeuge für KI-Apps (nur in ScriptX): Solange dieses Script läuft, kann eine KI-App – etwa die Claude-App,
// in der ScriptX eingetragen ist (Einstellungen › KI › Werkzeuge für KI-Apps) – die Notizliste lesen und ergänzen.
// Die KI ändert nichts selbst: Neue Notizen landen erst nach deiner Zustimmung in der Liste.

if (typeof ScriptX === "undefined" || !ScriptX.supports("tools")) {
  console.log("Werkzeuge für KI-Apps gibt es nur in ScriptX.")
  Script.complete()
} else {
  const notes = ["Milch kaufen", "ScriptX ausprobieren"]

  const tools = new AITools("Notizen")
  tools.add({
    name: "notizen_lesen",
    description: "Liefert alle Notizen der Liste.",
    readOnly: true, // Hinweis für die KI-App: ändert nichts
    run: () => notes,
  })
  tools.add({
    name: "notiz_vorschlagen",
    description: "Schlägt eine neue Notiz vor. Der Nutzer entscheidet, ob sie in die Liste kommt.",
    parameters: {
      type: "object",
      properties: { text: { type: "string", description: "Text der Notiz" } },
      required: ["text"],
    },
    run: async ({ text }) => {
      const a = new Alert()
      a.title = "Neue Notiz von der KI"
      a.message = text
      a.addAction("Übernehmen")
      a.addCancelAction("Ablehnen")
      if (await a.present() === -1) return "Der Nutzer hat die Notiz abgelehnt."
      notes.push(text)
      return "Notiz übernommen."
    },
  })
  // Zum Anhängen (Claude-App: Plus-Menü, Claude Code: @) und als fertige Anfrage (Claude-App: Plus-Menü, Claude Code: /)
  tools.addResource({
    name: "notizen",
    title: "Alle Notizen",
    description: "Die aktuelle Notizliste.",
    mimeType: "text/markdown",
    read: () => notes.map((n) => `- ${n}`).join("\n"),
  })
  tools.addPrompt({
    name: "woche_planen",
    title: "Woche aus Notizen planen",
    description: "Verteilt die Notizen auf eine Woche.",
    arguments: [{ name: "woche", description: "z. B. KW 52", required: true }],
    run: ({ woche }) => `Verteile diese Notizen sinnvoll auf ${woche}:\n${notes.map((n) => `- ${n}`).join("\n")}`,
  })
  tools.add({
    name: "fertig",
    description: "Beendet das Script, wenn nichts mehr zu tun ist.",
    run: () => { Timer.schedule(100, false, () => tools.close()); return "Script wird beendet." },
  })
  tools.open()
  console.log(`Werkzeuge bereit: ${tools.tools.join(", ")}. Frag z. B. in der Claude-App: „Was steht in meinen ScriptX-Notizen?“`)
}

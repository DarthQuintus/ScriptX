// Apple Intelligence mit Werkzeugen: Das Modell im System ruft Funktionen dieses Scripts auf.
// Nur in ScriptX (ab macOS 26, Apple Intelligence eingeschaltet); nichts verlässt den Mac.
if (typeof ScriptX === "undefined") throw new Error("Dieses Script braucht ScriptX.")

const ai = new AI("apple")
ai.instructions = "Du bist ein Helfer auf dem Mac. Antworte kurz und auf Deutsch. Nutze die Werkzeuge, wenn sie helfen."
ai.tools = [
  {
    name: "uhrzeit",
    description: "Liefert das aktuelle Datum und die Uhrzeit auf diesem Mac.",
    parameters: { type: "object", properties: {} },
    run: () => {
      console.log("Werkzeug uhrzeit aufgerufen")
      return new Date().toLocaleString("de-DE")
    },
  },
  {
    name: "rechnen",
    description: "Rechnet zwei Zahlen zusammen.",
    parameters: {
      type: "object",
      properties: { a: { type: "number", description: "erste Zahl" }, b: { type: "number", description: "zweite Zahl" } },
      required: ["a", "b"],
    },
    run: ({ a, b }) => {
      console.log(`Werkzeug rechnen aufgerufen: ${a} + ${b}`)
      return { summe: a + b }
    },
  },
]
ai.onText = (neu) => {}

const frage = args.plainTexts[0] ?? "Wie spät ist es gerade? Und was ist 1234 plus 4321?"
console.log("Frage: " + frage)
try {
  console.log("Antwort: " + await ai.ask(frage))
} catch (e) {
  console.error(`Fehler (${e.code}): ${e.message}`)
}
Script.complete()

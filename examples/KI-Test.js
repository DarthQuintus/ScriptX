// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: purple; icon-glyph: magic;

// KI über das eigene Abo (nur in ScriptX). In Scriptable gibt es AI nicht – daran erkennt das Script, wo es läuft.

if (typeof ScriptX === "undefined") {
  console.log("Läuft in Scriptable – hier gibt es keine KI.")
} else {
  console.log(`Läuft in ScriptX ${ScriptX.version} (${ScriptX.platform})`)
  for (const p of await AI.providers()) console.log(`${p.name}: ${p.available ? `bereit (Abo: ${p.plan})` : p.reason}`)

  const ai = new AI()
  ai.instructions = "Du schreibst OpenSCAD. Antworte nur mit Code, ohne Erklärung."
  let teile = 0
  ai.onText = () => { teile++ } // hier ließe sich der Text laufend anzeigen

  console.log(await ai.ask("Ein Würfel mit 20 mm Kante und einer mittigen Bohrung von 5 mm von oben nach unten."))
  console.log(await ai.ask("Mach die Bohrung 8 mm groß.")) // Rückfrage: kennt den Verlauf

  console.log(`Antwort kam in ${teile} Stücken.`)
  const h = ai.limits && ai.limits.fiveHour
  if (h) console.log(`Abo-Verbrauch (5 Stunden): ${Math.round(h.used * 100)} %`)
}

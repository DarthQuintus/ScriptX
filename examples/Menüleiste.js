// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: teal; icon-glyph: list-ul;

// Ein Script für die Menüleiste (nur ScriptX): Rechtsklick auf die Kachel › „Automatisch ausführen …“ › „In der Menüleiste zeigen“.
// In Scriptable (und ohne Menüleiste) zeigt es dasselbe als Widget.

const fm = FileManager.local()
const file = fm.joinPath(fm.documentsDirectory(), "menueleiste-zaehler.json")
let count = fm.fileExists(file) ? JSON.parse(fm.readString(file)).count : 0
if (args.menuBarAction === "plus") count++
if (args.menuBarAction === "null") count = 0
fm.writeString(file, JSON.stringify({ count }))

const time = new DateFormatter()
time.useShortTimeStyle()

if (typeof ScriptX !== "undefined" && config.runsInMenuBar) {
  ScriptX.setMenuBar({
    title: String(count),
    symbol: "number.circle",
    items: [
      `Stand: ${time.string(new Date())}`,
      "-",
      { title: "Eins dazu", action: "plus", symbol: "plus" },
      { title: "Auf null setzen", action: "null", symbol: "arrow.counterclockwise", disabled: count === 0 },
      "-",
      { title: "Scriptable-Dokumentation", url: "https://docs.scriptable.app" },
    ],
    refreshAfter: new Date(Date.now() + 15 * 60 * 1000),
  })
} else {
  const w = new ListWidget()
  w.addText(`Zähler: ${count}`).font = Font.boldSystemFont(20)
  w.addText(`Stand: ${time.string(new Date())}`)
  Script.setWidget(w)
  if (config.runsInApp) await w.presentSmall()
}
Script.complete()

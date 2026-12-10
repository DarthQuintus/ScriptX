// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: deep-purple; icon-glyph: moon;

// Widget: die heutige Mondphase, berechnet ohne Internet. Läuft gleich in Scriptable und in ScriptX.
// Als Widget-Parameter geht auch ein anderes Datum, z. B. 2026-12-20.

const zeit = args.widgetParameter ? new Date(`${args.widgetParameter}T12:00:00`).getTime() : Date.now()

const MONAT = 29.530588853 // Tage von Neumond zu Neumond
const neumond = Date.UTC(2000, 0, 6, 18, 14)
const alter = (((zeit - neumond) / 86400000) % MONAT + MONAT) % MONAT
const phase = alter / MONAT // 0 = Neumond, 0,5 = Vollmond
const namen = ["Neumond", "Zunehmende Sichel", "Erstes Viertel", "Zunehmender Mond", "Vollmond", "Abnehmender Mond", "Letztes Viertel", "Abnehmende Sichel"]
const nr = Math.round(phase * 8) % 8
const hell = Math.round((1 - Math.cos(2 * Math.PI * phase)) / 2 * 100)

console.log(`${namen[nr]}, ${hell} % beleuchtet, ${alter.toFixed(1)} Tage alt`)
console.log(`Nächster Vollmond in ${Math.ceil(((0.5 - phase + 1) % 1) * MONAT)} Tagen`)

function mond(groesse) {
  const ctx = new DrawContext()
  ctx.size = new Size(groesse, groesse)
  ctx.opaque = false
  ctx.respectScreenScale = true
  const r = groesse / 2 - 1
  ctx.setFillColor(new Color("#ffffff", 0.13))
  ctx.fillEllipse(new Rect(1, 1, 2 * r, 2 * r))
  const c = Math.cos(2 * Math.PI * phase)
  ctx.setFillColor(new Color("#fdf3d0"))
  for (let y = -r; y < r; y += 0.5) { // Streifen für Streifen: beleuchtet zwischen Rand und Schattengrenze
    const x = Math.sqrt(Math.max(0, r * r - y * y))
    const [von, bis] = phase < 0.5 ? [x * c, x] : [-x, -x * c]
    if (bis > von) ctx.fillRect(new Rect(groesse / 2 + von, groesse / 2 + y, bis - von, 0.6))
  }
  return ctx.getImage()
}

const w = new ListWidget()
const g = new LinearGradient()
g.colors = [new Color("#3a2d6b"), new Color("#0d1028")]
g.locations = [0, 1]
w.backgroundGradient = g
w.setPadding(14, 14, 14, 14)

w.addSpacer()
const bild = w.addImage(mond(76))
bild.imageSize = new Size(76, 76)
bild.centerAlignImage()
w.addSpacer()
const titel = w.addText(namen[nr])
titel.font = Font.semiboldRoundedSystemFont(14)
titel.textColor = Color.white()
titel.centerAlignText()
titel.minimumScaleFactor = 0.7
titel.lineLimit = 1
const anteil = w.addText(`${hell} % beleuchtet`)
anteil.font = Font.systemFont(11)
anteil.textColor = new Color("#ffffff", 0.65)
anteil.centerAlignText()

w.refreshAfterDate = new Date(Date.now() + 6 * 3600 * 1000)

if (config.runsInWidget) Script.setWidget(w)
else await w.presentSmall()
Script.complete()

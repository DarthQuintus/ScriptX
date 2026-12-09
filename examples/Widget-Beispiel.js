// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: teal; icon-glyph: chart-bar;
// Beispiel für Phase 4: ListWidget, Stacks, SF Symbols, Datum, Verlauf und ein mit DrawContext gezeichnetes Diagramm.
// In ScriptX: Menü Script › Widget-Vorschau, oder
//   build/scriptx run Widget-Beispiel --root examples --widget medium --preview
//   build/scriptx run Widget-Beispiel --root examples --widget small --no-ui --png /tmp/widget.png

const werte = [3, 7, 4, 9, 6, 8, 5]

function diagramm(breite, hoehe) {
  const ctx = new DrawContext()
  ctx.size = new Size(breite, hoehe)
  ctx.opaque = false
  const max = Math.max(...werte)
  const w = breite / werte.length
  werte.forEach((v, i) => {
    const h = (v / max) * (hoehe - 4)
    const p = new Path()
    p.addRoundedRect(new Rect(i * w + 2, hoehe - h, w - 4, h), 3, 3)
    ctx.addPath(p)
    ctx.setFillColor(new Color("#ffffff", 0.35 + 0.65 * (v / max)))
    ctx.fillPath()
  })
  return ctx.getImage()
}

const family = config.widgetFamily || "medium"
const w = new ListWidget()
const g = new LinearGradient()
g.colors = [new Color("#0f766e"), new Color("#155e75")]
g.locations = [0, 1]
w.backgroundGradient = g
w.setPadding(14, 16, 14, 16)

const kopf = w.addStack()
kopf.centerAlignContent()
const symbol = SFSymbol.named("chart.bar.fill")
symbol.applyFont(Font.boldSystemFont(14))
const icon = kopf.addImage(symbol.image)
icon.imageSize = new Size(16, 16)
icon.tintColor = Color.white()
kopf.addSpacer(6)
const titel = kopf.addText("ScriptX")
titel.font = Font.boldRoundedSystemFont(15)
titel.textColor = Color.white()
kopf.addSpacer()
const zeit = kopf.addDate(new Date())
zeit.applyTimeStyle()
zeit.font = Font.systemFont(11)
zeit.textColor = new Color("#ffffff", 0.7)

w.addSpacer()

const zeile = w.addStack()
zeile.bottomAlignContent()
const links = zeile.addStack()
links.layoutVertically()
const zahl = links.addText(String(werte.reduce((a, b) => a + b, 0)))
zahl.font = Font.heavyRoundedSystemFont(family === "small" ? 34 : 44)
zahl.textColor = Color.white()
zahl.minimumScaleFactor = 0.5
const unter = links.addText("Punkte diese Woche")
unter.font = Font.mediumSystemFont(11)
unter.textColor = new Color("#ffffff", 0.75)

if (family !== "small") {
  zeile.addSpacer()
  const bild = zeile.addImage(diagramm(140, 60))
  bild.imageSize = new Size(140, 60)
}

w.refreshAfterDate = new Date(Date.now() + 30 * 60 * 1000)

if (config.runsInWidget) {
  Script.setWidget(w)
} else {
  await w.presentMedium()
}
Script.complete()

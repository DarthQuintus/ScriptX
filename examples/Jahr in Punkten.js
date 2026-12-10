// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: orange; icon-glyph: calendar-alt;

// Widget: das Jahr als Punkte, einer je Tag. Läuft gleich in Scriptable (iPad/iPhone) und in ScriptX (Mac).

const jetzt = new Date()
const jahr = jetzt.getFullYear()
const tage = Math.round((Date.UTC(jahr + 1, 0, 1) - Date.UTC(jahr, 0, 1)) / 86400000)
const heute = Math.floor((Date.UTC(jahr, jetzt.getMonth(), jetzt.getDate()) - Date.UTC(jahr, 0, 1)) / 86400000) + 1
const family = config.widgetFamily || "medium"

function punkte(breite, hoehe, spalten) {
  const ctx = new DrawContext()
  ctx.size = new Size(breite, hoehe)
  ctx.opaque = false
  ctx.respectScreenScale = true
  const zeilen = Math.ceil(tage / spalten)
  const feld = Math.min(breite / spalten, hoehe / zeilen)
  const d = feld * 0.66
  const rand = (breite - feld * spalten) / 2
  for (let i = 0; i < tage; i++) {
    const tag = i + 1
    ctx.setFillColor(tag === heute ? new Color("#ff9f0a") : new Color("#ffffff", tag < heute ? 0.9 : 0.22))
    ctx.fillEllipse(new Rect(rand + (i % spalten) * feld, Math.floor(i / spalten) * feld, d, d))
  }
  return ctx.getImage()
}

const masse = { small: [130, 88, 23], medium: [306, 88, 37], large: [306, 270, 21] }[family] || [306, 88, 37]

const w = new ListWidget()
const g = new LinearGradient()
g.colors = [new Color("#2b2d42"), new Color("#121320")]
g.locations = [0, 1]
w.backgroundGradient = g
w.setPadding(14, 16, 14, 16)

const kopf = w.addStack()
kopf.centerAlignContent()
const titel = kopf.addText(String(jahr))
titel.font = Font.boldRoundedSystemFont(18)
titel.textColor = Color.white()
kopf.addSpacer()
const rest = kopf.addText(family === "small" ? `${tage - heute} Tage` : `noch ${tage - heute} Tage`)
rest.font = Font.mediumRoundedSystemFont(13)
rest.textColor = new Color("#ff9f0a")

w.addSpacer()
const bild = w.addImage(punkte(...masse))
bild.imageSize = new Size(masse[0], masse[1])
bild.centerAlignImage()

w.refreshAfterDate = new Date(jahr, jetzt.getMonth(), jetzt.getDate() + 1)

if (config.runsInWidget) Script.setWidget(w)
else await w.presentMedium()
Script.complete()

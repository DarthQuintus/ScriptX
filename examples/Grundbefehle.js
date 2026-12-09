// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: blue; icon-glyph: toolbox;

// Beispiel für Phase 2: Device, DateFormatter, FileManager, Data, Color, Timer, Script.
// Läuft gleich in Scriptable (iPad/iPhone) und in ScriptX (Mac). Schreibt nur in den lokalen Ordner.

console.log(`${Device.name()} – ${Device.systemName()} ${Device.systemVersion()}, Sprache ${Device.language()}`)

const df = new DateFormatter()
df.locale = Device.locale()
df.dateFormat = "EEEE, d. MMMM yyyy 'um' HH:mm"
console.log(df.string(new Date()))

const rel = new RelativeDateTimeFormatter()
rel.useNamedDateTimeStyle()
const silvester = new Date(new Date().getFullYear(), 11, 31)
console.log(`Silvester: ${rel.string(silvester, new Date())}`)

const fm = FileManager.local()
const pfad = fm.joinPath(fm.documentsDirectory(), "grundbefehle.json")
const alt = fm.fileExists(pfad) ? JSON.parse(fm.readString(pfad)) : { laeufe: 0 }
alt.laeufe++
fm.writeString(pfad, JSON.stringify(alt))
console.log(`Lauf Nr. ${alt.laeufe} (${fm.fileSize(pfad)} KB in ${fm.fileName(pfad, true)})`)

console.log(`Base64: ${Data.fromString("ScriptX").toBase64String()}, Farbe: #${Color.dynamic(Color.white(), Color.black()).hex}`)

let n = 0
Timer.schedule(200, true, (t) => {
  console.log(`Timer ${++n}`)
  if (n === 3) {
    t.invalidate()
    Script.setShortcutOutput(`fertig nach ${n} Ticks`)
  }
})

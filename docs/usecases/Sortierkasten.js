// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: orange; icon-glyph: cube;

// Sortierkasten nach Maß (nur ScriptX): fragt die Maße ab, lässt SolidCraft über MCP den Kasten bauen,
// prüft das Volumen und sichert STL (Druck) und SC (zum Weiterbearbeiten in SolidCraft).
// Einrichtung: docs/usecases/mcp-solidcraft.md

const SERVER = "solidcraft"  // Name aus Einstellungen › KI › MCP-Server für Scripts
// Derselbe Ordner wie hinter --allow-path: SolidCraft-Export im Benutzerordner
const FOLDER = FileManager.local().documentsDirectory().split("/").slice(0, 3).join("/") + "/SolidCraft-Export"
const WALL = 1.6             // Wände und Boden in mm
const RADIUS = 4             // senkrechte Außenkanten in mm
const PLA = 1.24             // Dichte in g/cm³

if (typeof ScriptX === "undefined" || !ScriptX.supports("mcp")) {
  console.log("Dieses Script braucht ScriptX mit MCP-Client.")
} else {
  try {
    const size = await askSize()
    if (size) await makeBox(size)
  } catch (e) {
    const hints = {
      not_found: `Trage unter Einstellungen › KI einen MCP-Server mit dem Namen „${SERVER}“ ein.`,
      cancelled: "Der Zugriff auf SolidCraft wurde nicht erlaubt.",
    }
    const text = hints[e.code] ?? e.message
    console.error(text)
    if (args.queryParameters.l === undefined) {
      const a = new Alert()
      a.title = "Kein Kasten gebaut"
      a.message = text
      a.addAction("OK")
      await a.present()
    }
  }
}
Script.complete()

/** Maße aus der Adresse (?l=120&b=80&h=40&n=3), sonst per Dialog; null = abgebrochen */
async function askSize() {
  let values = ["l", "b", "h", "n"].map((k) => args.queryParameters[k])
  if (values.some((v) => v === undefined)) {
    const a = new Alert()
    a.title = "Sortierkasten"
    a.message = "Außenmaße in mm: Länge, Breite, Höhe. Dann die Zahl der Fächer."
    a.addTextField("Länge", "120")
    a.addTextField("Breite", "80")
    a.addTextField("Höhe", "40")
    a.addTextField("Fächer", "3")
    a.addAction("Bauen")
    a.addCancelAction("Abbrechen")
    if (await a.present() === -1) return null
    values = [0, 1, 2, 3].map((i) => a.textFieldValue(i))
  }
  const [l, b, h, n] = values.map((v) => Number(String(v).replace(",", ".")))
  if (![l, b, h].every((v) => v >= 20 && v <= 400)) throw new Error("Länge, Breite und Höhe müssen zwischen 20 und 400 mm liegen.")
  if (!Number.isInteger(n) || n < 1 || n > 20) throw new Error("Die Zahl der Fächer muss zwischen 1 und 20 liegen.")
  if ((l - (n + 1) * WALL) / n < 8) throw new Error("Die Fächer werden schmaler als 8 mm.")
  return { l, b, h, n }
}

async function makeBox({ l, b, h, n }) {
  const fm = FileManager.local()
  if (!fm.isDirectory(FOLDER)) throw new Error(`Der Ordner „${FOLDER}“ fehlt. Lege ihn an.`)
  const cad = new MCPClient(SERVER)
  const cell = (l - (n + 1) * WALL) / n

  // 1. Block, Außenkanten runden, aushöhlen (oben offen)
  const commands = [
    { command: "solid.box", params: { length: l, width: b, height: h, center: [0, 0, h / 2], name: "Block", body_name: "Kasten" } },
    { command: "solid.fillet", params: { edges: [[1, 1], [1, -1], [-1, 1], [-1, -1]].map(([x, y]) => [x * l / 2, y * b / 2, h / 2]), radius: RADIUS } },
    { command: "solid.shell", params: { faces: [[0, 0, h]], thickness: WALL } },
  ]
  // 2. Trennwände; sie reichen halb in Wand und Boden hinein, damit alles ein Körper wird
  for (let i = 1; i < n; i++) {
    const x = -l / 2 + i * (cell + WALL) + WALL / 2
    commands.push({ command: "solid.box", params: {
      length: WALL, width: b - WALL, height: h - WALL / 2, center: [x, 0, (h + WALL / 2) / 2],
      operation: "join", name: `Trennwand ${i}` } })
  }
  // 3. SolidCraft vergleicht das Ergebnis mit dem selbst gerechneten Volumen und meldet sonst einen Fehler
  const area = (x, y, r) => x * y - (4 - Math.PI) * r * r
  const volume = area(l, b, RADIUS) * h
    - area(l - 2 * WALL, b - 2 * WALL, RADIUS - WALL) * (h - WALL)
    + (n - 1) * WALL * (b - 2 * WALL) * (h - WALL)
  await cad.callTool("batch", { commands, verbose: false, expect: { volume_mm3: volume, bodies: 1 } })

  // 4. Dateien schreiben und ein Bild holen
  const base = fm.joinPath(FOLDER, `Sortierkasten ${l}x${b}x${h} ${n}F`)
  const files = [base + ".stl", base + ".sc"]
  await cad.callTool("call_command", { id: "file.export_stl", params: { path: files[0] } })
  await cad.callTool("call_command", { id: "file.save_as", params: { path: files[1] } })
  const shot = await cad.callTool("screenshot", { source: "model", view: "iso", width: 960, height: 640, grid: false, axes: false })
  cad.close()

  console.log(`${n} Fächer zu je ${cell.toFixed(1)} mm, massiv gedruckt ${(volume / 1000 * PLA).toFixed(0)} g PLA`)
  console.log(files.join("\n"))
  if (shot.images[0] && args.queryParameters.l === undefined) await QuickLook.present(shot.images[0])
}

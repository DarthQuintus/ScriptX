// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: deep-green; icon-glyph: magic;

// Beispiel für Phase 1: console, await, importModule, args und config.
// Läuft gleich in Scriptable (iPad/iPhone) und in ScriptX (Mac).

const gruss = importModule('lib/gruss')

const name = args.queryParameters.name || 'Welt'
console.log(gruss.hallo(name))

const t0 = Date.now()
const zahlen = await Promise.all([1, 2, 3].map(async (n) => n * n))
console.log('Quadrate:', zahlen.join(', '))

console.log(`Läuft als ${config.runsInWidget ? `Widget (${config.widgetFamily})` : 'App'}`)
if (zahlen.length !== 3) console.warn('Unerwartet!')
console.log(`Fertig in ${Date.now() - t0} ms`)

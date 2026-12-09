// Mini-Testrunner, läuft in jsc (macOS) und Bun. Kein console nötig.
const out = typeof print === 'function' ? print : console.log.bind(console);
const tests = [];

export function test(name, fn) {
  tests.push({ name, fn });
}

export function eq(actual, expected, msg = '') {
  const a = JSON.stringify(actual), e = JSON.stringify(expected);
  if (a !== e) throw new Error(`${msg ? msg + ': ' : ''}erwartet ${e}, erhalten ${a}`);
}

export function ok(value, msg = 'Bedingung nicht erfüllt') {
  if (!value) throw new Error(msg);
}

export function throws(fn, check) {
  try {
    fn();
  } catch (e) {
    if (check) check(e);
    return e;
  }
  throw new Error('Erwarteter Fehler blieb aus');
}

export async function rejects(promiseOrFn, check) {
  try {
    await (typeof promiseOrFn === 'function' ? promiseOrFn() : promiseOrFn);
  } catch (e) {
    if (check) check(e);
    return e;
  }
  throw new Error('Erwarteter Fehler blieb aus');
}

export async function readText(path) {
  if (typeof readFile === 'function') return readFile(path);
  if (typeof Bun !== 'undefined') return Bun.file(path).text();
  throw new Error('Keine Möglichkeit, Dateien zu lesen');
}

export async function run() {
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      out(`  ✓ ${t.name}`);
    } catch (e) {
      failed++;
      out(`  ✗ ${t.name}\n      ${(e && e.message) || e}`);
    }
  }
  out(`\n${tests.length - failed}/${tests.length} Tests bestanden${failed ? ` – ${failed} fehlgeschlagen` : ''}`);
  if (failed) {
    if (typeof process !== 'undefined' && process.exit) process.exit(1);
    // jsc: quit() ignoriert den Exit-Code, ein nicht abgefangener Fehler endet dagegen mit Code ≠ 0
    throw new Error(`${failed} Test(s) fehlgeschlagen`);
  }
}

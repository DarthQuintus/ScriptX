// Klassisches Script (kein Modul): prüft das Bündel so, wie ein JSContext es sieht.
// Aufruf: jsc build/core.bundle.js core/tests/bundle-smoke.js
(function () {
  const files = { '/i/A.js': '// icon-color: red; icon-glyph: cube;\nconsole.log(importModule("m").x)', '/i/m.js': 'module.exports = { x: 7 }' };
  const logs = [];
  let deliver = null;
  const handlers = {
    'host.info': () => ({ apiVersion: 1, platform: 'smoke', capabilities: ['fs'] }),
    'log.write': (p) => { logs.push(p.text); return null; },
    'fs.roots': () => ({ icloud: '/i', local: '/l', cache: '/c', temp: '/t' }),
    'fs.list': () => ({ names: Object.keys(files).map((p) => p.slice(3)) }),
    'fs.stat': (p) => ({ exists: p.path in files, isDirectory: false, size: 0, created: 0, modified: 0 }),
    'fs.read': (p) => ({ data: files[p.path] }),
  };
  const transport = {
    callSync(raw) {
      const { name, params } = JSON.parse(raw);
      return JSON.stringify({ ok: true, result: handlers[name](params) });
    },
    post(raw) {
      // nur sys.sleep (Leerlauf-Prüfung des Laufs); Antwort als eigener Makrotask wie im echten Host
      const { id, name, params } = JSON.parse(raw);
      if (name !== 'sys.sleep') throw new Error('Bundle-Smoke: unerwarteter Aufruf ' + name);
      setTimeout(() => deliver(JSON.stringify({ id, ok: true, result: null })), params.ms);
    },
    onMessage(fn) { deliver = fn; },
  };

  const fail = (msg) => { throw new Error('Bundle-Smoke: ' + msg); };
  if (typeof ScriptX !== 'object') fail('globalThis.ScriptX fehlt');
  for (const n of ['boot', 'createBridge', 'runFile', 'listScripts', 'NotImplementedError']) {
    if (!(n in ScriptX)) fail(`ScriptX.${n} fehlt`);
  }
  const sx = ScriptX.boot(transport);
  const list = JSON.parse(sx.listScriptsJSON());
  if (list.length !== 2 || list[0].iconColor !== 'red') fail('listScripts: ' + JSON.stringify(list));
  let result = null;
  sx.runFileJSON('/i/A.js').then((r) => { result = JSON.parse(r); });
  // Prüfung, nachdem der Lauf fertig ist
  setTimeout(() => {
    if (!result || !result.ok) fail('runFile: ' + JSON.stringify(result) + ' ' + logs);
    if (logs[0] !== '7') fail('Log: ' + JSON.stringify(logs));
    print('  ✓ Bündel lädt, listet und führt aus (klassisches Script)');
  }, 50);
})();

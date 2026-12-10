#!/bin/sh
# Bündelt den Editor (CodeMirror + editor/src) zu editor/dist/editor.html – eine Datei ohne Netz-Zugriffe.
# Nur nach Änderungen in editor/ nötig; das Ergebnis liegt im Git, zum Bauen der App braucht es weder Deno noch Netz.
# Beim ersten Mal lädt Deno die in editor/deno.json festgelegten npm-Pakete (Prüfsummen in editor/deno.lock).
set -e
cd "$(dirname "$0")/.."
command -v deno >/dev/null 2>&1 || { echo "Deno fehlt (brew install deno)." >&2; exit 1; }
mkdir -p build editor/dist
(cd editor && deno bundle --minify --platform browser --format iife -o ../build/editor.bundle.js src/editor.js)
python3 - <<'PY'
js = open('build/editor.bundle.js', encoding='utf-8').read().replace('</script', '<\\/script')
html = open('editor/template.html', encoding='utf-8').read()
assert html.count('/*EDITOR*/') == 1
html = html.replace('/*EDITOR*/', js)
open('editor/dist/editor.html', 'w', encoding='utf-8').write(html)
print(f'editor/dist/editor.html: {len(html) // 1024} KB')
PY

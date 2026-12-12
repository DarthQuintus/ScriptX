#!/bin/sh
# Erzeugt types/scriptable.d.ts und types/jsconfig.json aus editor/src/scriptable-api.js (nach Änderungen an der API-Liste).
set -e
cd "$(dirname "$0")/.."
JSC="${JSC:-/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc}"
"$JSC" -m tools/gen-types.mjs > types/scriptable.d.ts
"$JSC" -m tools/gen-types.mjs -- jsconfig > types/jsconfig.json
echo "types/scriptable.d.ts: $(wc -l < types/scriptable.d.ts | tr -d ' ') Zeilen"

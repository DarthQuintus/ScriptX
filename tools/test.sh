#!/bin/sh
# Startet alle Kern-Tests mit JavaScriptCore (macOS-eigenes jsc) oder ersatzweise Bun.
set -e
cd "$(dirname "$0")/.."
JSC="${JSC:-/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc}"
if [ -x "$JSC" ]; then
  "$JSC" -m core/tests/all.mjs
  python3 tools/bundle.py >/dev/null
  python3 tools/check-notices.py
  [ "$(python3 tools/l10n.py missing)" = "{}" ] || { echo "Übersetzungen fehlen: tools/l10n.py missing" >&2; exit 1; }
  "$JSC" build/core.bundle.js core/tests/bundle-smoke.js
  if [ -z "$SCRIPTX_SKIP_SWIFT" ] && command -v swift >/dev/null 2>&1; then
    echo "\nSwift-Tests (hosts/mac) …"
    (cd hosts/mac && swift test 2>&1 | grep -E "Executed [0-9]+ tests" | tail -1)
    (cd hosts/mac && swift test >/dev/null 2>&1) || { echo "Swift-Tests fehlgeschlagen" >&2; exit 1; }
  fi
  exit 0
elif command -v bun >/dev/null 2>&1; then
  exec bun core/tests/all.mjs
fi
echo "Keine JavaScriptCore-Laufzeit gefunden (jsc oder bun)." >&2
exit 1

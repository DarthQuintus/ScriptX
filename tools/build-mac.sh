#!/bin/sh
# Baut und installiert /Applications/ScriptX.app (mit Widget-Erweiterung, über das Xcode-Projekt) und build/scriptx (CLI, über SwiftPM).
# Signatur ad hoc („Sign to Run Locally“): reicht für den eigenen Mac, kein Entwicklerkonto nötig.
set -e
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
python3 tools/bundle.py
cp editor/dist/editor.html hosts/mac/App/editor.html

# CLI
(cd hosts/mac && swift build -c release --product scriptx)
BIN="$(cd hosts/mac && swift build -c release --show-bin-path)"
cp "$BIN/scriptx" build/scriptx

# App + Widget-Erweiterung
xcodebuild -project hosts/mac/ScriptX.xcodeproj -scheme ScriptX -configuration Release \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/DerivedData build -quiet
BUILT="$ROOT/build/DerivedData/Build/Products/Release/ScriptX.app"
APP=/Applications/ScriptX.app
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# Nach /Applications installieren (Anmeldeobjekt, andere Programme finden ScriptX nur dort). Nie eine fremde App ersetzen.
if [ -e "$APP" ] && [ "$(defaults read "$APP/Contents/Info" CFBundleIdentifier 2>/dev/null)" != local.scriptx.mac ]; then
  echo "$APP gehört nicht zu diesem Projekt – nicht ersetzt. Gebaut: $BUILT" >&2
  exit 1
fi
pkill -x ScriptX 2>/dev/null && sleep 1 || true
rm -rf "$APP"
ditto "$BUILT" "$APP"

# Alle anderen Kopien bei macOS abmelden, sonst gibt es App und Widget doppelt; dann die installierte anmelden.
for old in build/ScriptX.app build/DerivedData/Build/Products/*/ScriptX.app; do
  [ -d "$old" ] || continue
  pluginkit -r "$ROOT/$old/Contents/PlugIns/ScriptXWidget.appex" 2>/dev/null || true
  "$LSREGISTER" -u "$ROOT/$old" 2>/dev/null || true
done
rm -rf build/ScriptX.app # frühere Ablage
"$LSREGISTER" -f "$APP"
pluginkit -a "$APP/Contents/PlugIns/ScriptXWidget.appex"

echo "Fertig: $APP und $ROOT/build/scriptx"

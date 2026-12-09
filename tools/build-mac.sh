#!/bin/sh
# Baut build/ScriptX.app (mit Widget-Erweiterung, über das Xcode-Projekt) und build/scriptx (CLI, über SwiftPM).
# Signatur ad hoc („Sign to Run Locally“): reicht für den eigenen Mac, kein Entwicklerkonto nötig.
set -e
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
python3 tools/bundle.py

# CLI
(cd hosts/mac && swift build -c release --product scriptx)
BIN="$(cd hosts/mac && swift build -c release --show-bin-path)"
cp "$BIN/scriptx" build/scriptx

# App + Widget-Erweiterung
xcodebuild -project hosts/mac/ScriptX.xcodeproj -scheme ScriptX -configuration Release \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/DerivedData build -quiet
rm -rf build/ScriptX.app
cp -R build/DerivedData/Build/Products/Release/ScriptX.app build/ScriptX.app

# Bei LaunchServices anmelden, damit macOS die Widget-Erweiterung findet (sonst erst nach dem ersten Start).
# Die Kopie in DerivedData abmelden, sonst gibt es das Widget zweimal in der Galerie.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
for old in build/DerivedData/Build/Products/*/ScriptX.app; do
  [ -d "$old" ] && "$LSREGISTER" -u "$old" 2>/dev/null || true
done
"$LSREGISTER" -f "$ROOT/build/ScriptX.app"
pluginkit -a "$ROOT/build/ScriptX.app/Contents/PlugIns/ScriptXWidget.appex"

echo "Fertig: $ROOT/build/ScriptX.app und $ROOT/build/scriptx"

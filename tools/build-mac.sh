#!/bin/sh
# Baut build/ScriptX.app und build/scriptx (CLI). Ohne Xcode-Projekt, nur mit SwiftPM.
set -e
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
python3 tools/bundle.py
cd hosts/mac
swift build -c release --product ScriptXApp
swift build -c release --product scriptx
BIN="$(swift build -c release --show-bin-path)"
cd "$ROOT"

APP=build/ScriptX.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ScriptXApp" "$APP/Contents/MacOS/ScriptX"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>ScriptX</string>
  <key>CFBundleDisplayName</key><string>ScriptX</string>
  <key>CFBundleIdentifier</key><string>local.scriptx.mac</string>
  <key>CFBundleExecutable</key><string>ScriptX</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPhotoLibraryAddUsageDescription</key><string>Scripts können Bilder mit Photos.save() in der Fotos-Mediathek sichern.</string>
</dict>
</plist>
PLIST
# Ad-hoc-Signatur: reicht für den eigenen Mac. Weitergabe an andere bräuchte Developer ID + Notarisierung.
codesign --force --sign - "$APP"
cp "$BIN/scriptx" build/scriptx
echo "Fertig: $ROOT/$APP und $ROOT/build/scriptx"

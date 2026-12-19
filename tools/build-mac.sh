#!/bin/sh
# Baut ScriptX.app (mit Widget-Erweiterung, über das Xcode-Projekt) und build/scriptx (CLI, über SwiftPM), signiert beides.
#
#   tools/build-mac.sh             nach /Applications/ScriptX.app installieren
#   tools/build-mac.sh --release   nichts installieren, sondern build/ScriptX-<Version>.zip zum Weitergeben erzeugen
#                                  (Zertifikat „Developer ID Application“, von Apple notarisiert)
#
# Umgebungsvariablen:
#   SCRIPTX_SIGN            Zertifikat (Name oder SHA-1 aus „security find-identity -v -p codesigning“), „-“ = ad hoc.
#                           Ohne Angabe: „Apple Development“ aus dem Schlüsselbund, sonst ad hoc.
#   SCRIPTX_NOTARY_PROFILE  Profil von „xcrun notarytool store-credentials“ (für --release, Vorgabe: scriptx)
#
# Xcode baut ad hoc, signiert wird danach hier mit codesign. Das braucht kein Bereitstellungsprofil – deshalb läuft
# die App auch mit einem kostenlosen „persönlichen Team“ nicht nach sieben Tagen ab.
set -e
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP=/Applications/ScriptX.app
STAGE="$ROOT/build/ScriptX.app"
NOTARY_PROFILE="${SCRIPTX_NOTARY_PROFILE:-scriptx}"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

RELEASE=
case "${1:-}" in
  "") ;;
  --release) RELEASE=1 ;;
  *) echo "Aufruf: tools/build-mac.sh [--release]" >&2; exit 2 ;;
esac

# Zertifikat wählen. SIGN = SHA-1, Name oder „-“.
identities() { security find-identity -v -p codesigning | sed -nE 's/^ *[0-9]+\) ([0-9A-F]{40}) "(.*)"$/\1 \2/p'; }
SIGN="${SCRIPTX_SIGN:-}"
if [ -z "$SIGN" ]; then
  if [ -n "$RELEASE" ]; then KIND="Developer ID Application"; else KIND="Apple Development"; fi
  FOUND="$(identities | grep " $KIND: " | head -1 || true)"
  if [ -n "$FOUND" ]; then
    SIGN="${FOUND%% *}"
    echo "Signatur: ${FOUND#* }"
  elif [ -n "$RELEASE" ]; then
    echo "Kein Zertifikat „Developer ID Application“ im Schlüsselbund (braucht das kostenpflichtige Entwicklerprogramm)." >&2
    exit 1
  elif security find-identity -p codesigning | grep -q '"Apple Development: '; then
    SIGN=-
    echo "Signatur: ad hoc – das Zertifikat „Apple Development“ ist ungültig (abgelaufen oder Zwischenzertifikat fehlt: docs/entwicklung.md, „Signierung“)." >&2
  else
    SIGN=-
    echo "Signatur: ad hoc – kein Zertifikat „Apple Development“ gefunden (einrichten: docs/entwicklung.md, „Signierung“)."
  fi
else
  echo "Signatur: $SIGN"
fi

# $1 = Datei oder Bündel, Rest = weitere Optionen
sign() {
  target="$1"; shift
  if [ -n "$RELEASE" ]; then
    set -- --options runtime "$@"
    [ "$SIGN" = - ] || set -- --timestamp "$@"
  fi
  codesign --force --sign "$SIGN" "$@" "$target"
}

python3 tools/bundle.py
cp editor/dist/editor.html hosts/mac/App/editor.html
# Typen für VS Code (Einstellungen › Ordner); Endung .dts statt .d.ts, damit Xcode sie nicht als TypeScript-Quelle behandelt.
cp types/scriptable.d.ts hosts/mac/App/scriptable.dts
cp types/jsconfig.json hosts/mac/App/scriptx-jsconfig.json
# Anleitung zu den ScriptX-Extras, für das Werkzeug scriptx_api_reference (MCP).
cp docs/scripting.md hosts/mac/App/scripting-guide.md
# Als .bundle bleibt der Ordner in der App so, wie er ist (Xcode würde die Dateien sonst einzeln ablegen).
rm -rf hosts/mac/App/Beispiele.bundle
ditto examples hosts/mac/App/Beispiele.bundle

# CLI
if [ -z "$RELEASE" ]; then
  (cd hosts/mac && swift build -c release --product scriptx)
  BIN="$(cd hosts/mac && swift build -c release --show-bin-path)"
  # Neu anlegen statt überschreiben: macOS merkt sich die Signatur zur Datei und würde die geänderte sonst beenden.
  rm -f build/scriptx
  cp "$BIN/scriptx" build/scriptx
  # Übersetzungen (String Catalogs) liegen in den Ressourcen-Bündeln; ohne sie bricht die CLI bei der ersten Meldung ab.
  for b in ScriptX_ScriptXKit ScriptX_ScriptXWidgetKit; do
    rm -rf "build/$b.bundle"
    ditto "$BIN/$b.bundle" "build/$b.bundle"
  done
  sign build/scriptx --identifier local.scriptx.cli
fi

# App + Widget-Erweiterung
# Zum Weitergeben für Apple-Chips und Intel zugleich, sonst nur für diesen Mac.
if [ -n "$RELEASE" ]; then
  set -- -destination "generic/platform=macOS" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO
else
  set -- -destination "platform=macOS,arch=$(uname -m)"
fi
xcodebuild -project hosts/mac/ScriptX.xcodeproj -scheme ScriptX -configuration Release \
  "$@" -derivedDataPath build/DerivedData build -quiet
rm -rf "$STAGE"
ditto build/DerivedData/Build/Products/Release/ScriptX.app "$STAGE"

# Zum Weitergeben die Symboltabellen entfernen: Sie enthalten die Ordner (und damit den Benutzernamen) dieses Macs.
if [ -n "$RELEASE" ]; then
  strip -rSTx "$STAGE/Contents/MacOS/ScriptX" "$STAGE/Contents/PlugIns/ScriptXWidget.appex/Contents/MacOS/ScriptXWidget" 2>/dev/null
fi

# Nur ASCII-Dateinamen in der App: Das Archivprogramm von macOS legt Umlaute beim Entpacken anders kodiert ab (ü → u + Trema),
# danach passt die Signatur nicht mehr und macOS meldet „ScriptX ist beschädigt“.
NONASCII="$(cd "$STAGE" && find . | LC_ALL=C grep '[^ -~]' || true)"
if [ -n "$NONASCII" ]; then
  echo "Dateinamen mit Umlauten oder Sonderzeichen in der App (bitte umbenennen, z. B. ü → ue):" >&2
  echo "$NONASCII" >&2
  exit 1
fi

# Von innen nach außen signieren: erst die Erweiterung, dann die App.
sign "$STAGE/Contents/PlugIns/ScriptXWidget.appex" --entitlements hosts/mac/Support/ScriptXWidget.entitlements
if [ -n "$RELEASE" ]; then
  sign "$STAGE" --entitlements hosts/mac/Support/ScriptX-Release.entitlements
else
  sign "$STAGE"
fi
codesign --verify --deep --strict "$STAGE"

# Alle Kopien außer der installierten bei macOS abmelden, sonst gibt es App und Widget doppelt.
unregister_copies() {
  for old in build/ScriptX.app build/DerivedData/Build/Products/*/ScriptX.app; do
    [ -d "$old" ] || continue
    pluginkit -r "$ROOT/$old/Contents/PlugIns/ScriptXWidget.appex" 2>/dev/null || true
    "$LSREGISTER" -u "$ROOT/$old" 2>/dev/null || true
  done
  rm -rf "$STAGE"
}

# Packt $STAGE nach $1, ohne macOS-Zusatzdaten: Sonst stehen „._“-Dateien im Archiv, die manche Entpacker in die App legen
# (Signatur ungültig). Danach wie ein fremder Entpacker auspacken und die Signatur prüfen.
pack() {
  ditto -c -k --norsrc --noextattr --noqtn --keepParent "$STAGE" "$1"
  CHECK="$ROOT/build/zip-check"
  rm -rf "$CHECK"
  mkdir -p "$CHECK"
  if ! unzip -q "$1" -d "$CHECK" || ! codesign --verify --deep --strict --verbose=2 "$CHECK/ScriptX.app"; then
    rm -rf "$CHECK" "$1"
    echo "Die App aus dem ZIP hat keine gültige Signatur – ZIP verworfen." >&2
    exit 1
  fi
  rm -rf "$CHECK"
}

if [ -n "$RELEASE" ]; then
  VERSION="$(defaults read "$STAGE/Contents/Info" CFBundleShortVersionString)"
  ZIP="$ROOT/build/ScriptX-$VERSION.zip"
  rm -f "$ZIP"
  if [ "$SIGN" = - ]; then
    pack "$ZIP"
    unregister_copies
    echo "Nicht notarisiert (ad hoc signiert), nur zum Testen: $ZIP"
    exit 0
  fi
  # Apple prüft ein Archiv; das Ergebnis wird an die App geheftet, darum danach neu packen.
  # notarytool meldet auch bei Ablehnung Erfolg (Status 0) – maßgeblich ist, ob sich das Ergebnis anheften lässt.
  UPLOAD="$ROOT/build/notarize.zip"
  rm -f "$UPLOAD"
  ditto -c -k --keepParent "$STAGE" "$UPLOAD"
  xcrun notarytool submit "$UPLOAD" --keychain-profile "$NOTARY_PROFILE" --wait
  rm -f "$UPLOAD"
  xcrun stapler staple "$STAGE"
  spctl --assess --type execute --verbose "$STAGE"
  pack "$ZIP"
  unregister_copies
  echo "Fertig: $ZIP"
  exit 0
fi

# Nach /Applications installieren (Anmeldeobjekt, andere Programme finden ScriptX nur dort). Nie eine fremde App ersetzen.
if [ -e "$APP" ] && [ "$(defaults read "$APP/Contents/Info" CFBundleIdentifier 2>/dev/null)" != local.scriptx.mac ]; then
  echo "$APP gehört nicht zu diesem Projekt – nicht ersetzt. Gebaut: $STAGE" >&2
  exit 1
fi
pkill -x ScriptX 2>/dev/null && sleep 1 || true
rm -rf "$APP"
ditto "$STAGE" "$APP"
unregister_copies
"$LSREGISTER" -f "$APP"
pluginkit -a "$APP/Contents/PlugIns/ScriptXWidget.appex"

echo "Fertig: $APP und $ROOT/build/scriptx"

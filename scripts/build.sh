#!/bin/bash
# Construit T-ranslate.app (Apple Silicon + Intel) et son zip dans dist/, ou dans $DIST.
set -euo pipefail
cd "$(dirname "$0")/.."
source config.sh
VERSION="${VERSION:-$(cat VERSION)}"
UPDATE_REPOSITORY="${TEST_REPOSITORY:-$UPDATE_REPOSITORY}"
DIST="${DIST:-dist}"
APP="$DIST/T-ranslate.app"

# Remplacer l'app pendant qu'elle tourne lui fait perdre l'autorisation d'enregistrement de l'écran.
if pgrep -f "$PWD/$APP/Contents/MacOS/T-ranslate" >/dev/null; then
  echo "T-ranslate est ouverte : quittez-la avant de la reconstruire."; exit 1
fi
rm -rf "$DIST" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
bins=()
for arch in arm64 x86_64; do
  args=(-c release --product TRanslate --triple "$arch-apple-macosx15.0" --scratch-path ".build/$arch")
  swift build "${args[@]}"
  bins+=("$(swift build "${args[@]}" --show-bin-path)/TRanslate")
done
lipo -create "${bins[@]}" -output "$APP/Contents/MacOS/T-ranslate"
[ -f Resources/AppIcon.icns ] || swift scripts/make-icon.swift Resources/AppIcon.icns
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

P="$APP/Contents/Info.plist"
cat > "$P" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleName</key><string>T-ranslate</string>
<key>CFBundleExecutable</key><string>T-ranslate</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>fr</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$(date +%Y%m%d.%H%M%S)</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>TRUpdateRepository</key><string>$UPDATE_REPOSITORY</string>
</dict></plist>
PLIST
if [ -n "${TEST_API:-}" ]; then # tests locaux uniquement
  plutil -insert TRUpdateAPI -string "$TEST_API" "$P"
  plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$P"
fi
plutil -lint -s "$P"
codesign --force --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"
ditto -c -k --keepParent "$APP" "$DIST/T-ranslate.zip"
echo "OK : $APP $VERSION ($(lipo -archs "$APP/Contents/MacOS/T-ranslate"))"

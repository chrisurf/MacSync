#!/usr/bin/env bash
# Builds "build/Alpine Sync.app" (Apple Silicon): SwiftUI menu bar app plus
# the Rust binary alpinesync. Signs with $CODESIGN_IDENTITY (Developer ID) if set,
# otherwise ad-hoc.
#
# Usage: scripts/build-app.sh   (or: make app)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/^version *= *"\(.*\)"/\1/p' Cargo.toml | head -1)
# Same form as `alpinesync --version`, so app and daemon can be compared.
COMMIT=$(git describe --always --dirty --abbrev=10 2>/dev/null || echo unknown)
COMMIT_DATE=$(git log -1 --format=%cs 2>/dev/null || true)
BUNDLE_ID=com.alpineperspective.alpinesync
COMPANY="Alpine Perspective GmbH"
OUT=build
APP="$OUT/Alpine Sync.app"
TARGET=aarch64-apple-darwin

echo "==> alpinesync $VERSION ($COMMIT, Rust, $TARGET)"
cargo build --release --locked -p macsync-cli --target "$TARGET"

echo "==> Alpine Sync (Swift)"
swift build -c release --arch arm64 --package-path app
# The output directory depends on the Swift version (.build/arm64-apple-macosx
# or .build/out/Products): ask instead of guessing a stale copy.
SWIFT_BIN=$(swift build -c release --arch arm64 --package-path app --show-bin-path)

echo "==> $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$SWIFT_BIN/AlpineSync" "$APP/Contents/MacOS/AlpineSync"
# Helpers: the place for bundled command line tools.
cp "target/$TARGET/release/alpinesync" "$APP/Contents/Helpers/alpinesync"
cp scripts/connect.sh "$APP/Contents/Resources/alpinesync-connect"
cp app/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Accent colour of the brand (violet, see Brand.swift) for AppKit controls
# such as list selections; macOS uses it unless the user picked an accent.
if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool app/Resources/Assets.xcassets --compile "$APP/Contents/Resources" --platform macosx \
    --minimum-deployment-target 14.0 --output-partial-info-plist "$OUT/assets-info.plist" >/dev/null
  ACCENT='<key>NSAccentColorName</key><string>AccentColor</string>'
else
  echo "note: actool (Xcode) not found – the app uses the system accent colour"
  ACCENT=''
fi

cat >"$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>Alpine Sync</string>
  <key>CFBundleDisplayName</key><string>Alpine Sync</string>
  <key>CFBundleExecutable</key><string>AlpineSync</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  $ACCENT
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>AlpineSyncCommit</key><string>$COMMIT</string>
  <key>AlpineSyncCommitDate</key><string>$COMMIT_DATE</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>de</string>
  <key>CFBundleLocalizations</key><array><string>de</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>© $(date +%Y) $COMPANY · alpineperspective.com</string>
  <key>NSLocalNetworkUsageDescription</key>
  <string>Alpine Sync synchronisiert deine Dateien direkt mit deinem anderen Mac im lokalen Netzwerk.</string>
  <key>NSBonjourServices</key>
  <array>
    <string>_alpinesync._tcp</string>
    <string>_alpinesync-pair._tcp</string>
  </array>
</dict>
</plist>
EOF
plutil -lint "$APP/Contents/Info.plist" >/dev/null

if [ -n "${CODESIGN_IDENTITY:-}" ]; then
  echo "==> signing with $CODESIGN_IDENTITY"
  sign=(codesign --force --timestamp --options runtime --sign "$CODESIGN_IDENTITY")
else
  echo "==> ad-hoc signing (no CODESIGN_IDENTITY)"
  sign=(codesign --force --sign -)
fi
# Inner executables first, then the bundle.
"${sign[@]}" --identifier "$BUNDLE_ID.cli" "$APP/Contents/Helpers/alpinesync"
"${sign[@]}" "$APP"
codesign --verify --strict "$APP"

echo "built $APP ($VERSION)"

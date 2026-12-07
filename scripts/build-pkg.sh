#!/usr/bin/env bash
# Builds build/AlpineSync-<version>-arm64.pkg, which installs "Alpine Sync.app"
# into /Applications and replaces earlier versions: MacSync.app (up to 0.5
# beta) and RepoSync.app (0.2.0). Their configuration and data are taken over
# when the new app starts (`alpinesync migrate`, ADR-0013). Signs with
# $INSTALLER_IDENTITY ("Developer ID Installer: …") if set; notarises if
# $NOTARY_PROFILE (xcrun notarytool keychain profile) is set.
#
# Usage: scripts/build-pkg.sh   (or: make pkg; builds the app first)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/^version *= *"\(.*\)"/\1/p' Cargo.toml | head -1)
BUNDLE_ID=com.alpineperspective.alpinesync
OUT=build
APP_NAME="Alpine Sync.app"
PKG="$OUT/AlpineSync-$VERSION-arm64.pkg"

[ -d "$OUT/$APP_NAME" ] || scripts/build-app.sh

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/root" "$stage/scripts"
cp -R "$OUT/$APP_NAME" "$stage/root/"

# Always install to /Applications, even if another copy exists elsewhere.
pkgbuild --analyze --root "$stage/root" "$stage/component.plist" >/dev/null
plutil -replace BundleIsRelocatable -bool NO "$stage/component.plist"

# Quit the running app and its daemon – also of an earlier version – before
# replacing it: the migration only moves data no daemon writes any more.
# The old app bundles go; configuration and data stay where they are until
# the new app takes them over on its first start.
cat >"$stage/scripts/preinstall" <<'EOF'
#!/bin/sh
for app in AlpineSync MacSync RepoSync; do pkill -x "$app" 2>/dev/null || true; done
sleep 1
# Daemons started outside the app (Terminal): end them cleanly (SIGINT).
for bin in alpinesync macsync reposync; do pkill -INT -x "$bin" 2>/dev/null || true; done
sleep 2
rm -rf /Applications/MacSync.app /Applications/RepoSync.app
pkgutil --forget com.alpineperspective.macsync >/dev/null 2>&1 || true
pkgutil --forget com.chrisurf.reposync >/dev/null 2>&1 || true
exit 0
EOF
cat >"$stage/scripts/postinstall" <<'EOF'
#!/bin/sh
user=$(stat -f %Su /dev/console)
if [ -n "$user" ] && [ "$user" != root ]; then
  sudo -u "$user" open -g "/Applications/Alpine Sync.app" 2>/dev/null || true
fi
exit 0
EOF
chmod +x "$stage/scripts/preinstall" "$stage/scripts/postinstall"

pkgbuild --root "$stage/root" --component-plist "$stage/component.plist" \
  --scripts "$stage/scripts" --install-location /Applications \
  --identifier "$BUNDLE_ID" --version "$VERSION" "$stage/AlpineSync.pkg"

sign=()
[ -n "${INSTALLER_IDENTITY:-}" ] && sign=(--sign "$INSTALLER_IDENTITY")
productbuild --package "$stage/AlpineSync.pkg" ${sign[@]+"${sign[@]}"} "$PKG"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$PKG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$PKG"
fi

shasum -a 256 "$PKG" | tee "$PKG.sha256"
echo "built $PKG"

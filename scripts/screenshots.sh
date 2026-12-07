#!/usr/bin/env bash
# Renders the README screenshots (docs/images/) from neutral demo data:
# two paired daemons on this Mac, demo files, the menu bar app in demo mode.
# Never touches the real configuration (explicit --config / ALPINESYNC_CONFIG).
#
# Usage: scripts/screenshots.sh   (or: make screenshots; needs make app first)
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=docs/images
MS="$PWD/target/aarch64-apple-darwin/release/alpinesync"
APP="$PWD/build/Alpine Sync.app/Contents/MacOS/AlpineSync"
[ -x "$MS" ] && [ -x "$APP" ] || { echo "build first: make app"; exit 1; }
mkdir -p "$OUT"

# Short path: Unix sockets allow ~100 characters.
T=$(mktemp -d /tmp/msdemo.XXXX)
pids=()
cleanup() {
  for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done
  pkill -f "$T" 2>/dev/null || true
  rm -rf "$T"
}
trap cleanup EXIT

a() { "$MS" --config "$T/a.toml" "$@"; }
b() { "$MS" --config "$T/b.toml" "$@"; }
a init --root "$T/a/AlpineSync" --state-dir "$T/sa" --listen 0.0.0.0:48700 --name "MacBook Air" >/dev/null
b init --root "$T/b/AlpineSync" --state-dir "$T/sb" --listen 0.0.0.0:48710 --name "MacBook Pro" >/dev/null

a pair listen --json >"$T/pair" 2>&1 & pids+=($!)
code=
for _ in $(seq 1 50); do
  code=$(sed -n 's/.*"code":"\([0-9]*\)".*/\1/p' "$T/pair")
  [ -n "$code" ] && break
  sleep 0.2
done
ALPINESYNC_PAIR_CODE="$code" b pair connect 127.0.0.1:48701 >/dev/null

# Demo content on the "MacBook Air".
R="$T/a/AlpineSync"
mkdir -p "$R/Projekte/website/src" "$R/Projekte/app/Sources" "$R/Notizen" "$R/Dokumente" "$R/Fotos"
echo "<h1>Hallo</h1>" >"$R/Projekte/website/index.html"
echo "body { font-family: system-ui }" >"$R/Projekte/website/src/style.css"
echo 'print("Alpine Sync")' >"$R/Projekte/app/Sources/main.swift"
for p in website app; do
  (cd "$R/Projekte/$p" && git init -q && git add . && git -c user.name=Demo -c user.email=demo@example.com commit -qm init)
done
printf '# Ideen\n- Urlaub planen\n' >"$R/Notizen/Ideen.md"
printf '# Einkauf\n- Kaffee\n' >"$R/Notizen/Einkauf.md"
printf '# Protokoll\n' >"$R/Notizen/Protokoll.md"
head -c 2400000 /dev/urandom >"$R/Fotos/Strand.jpg"
head -c 1800000 /dev/urandom >"$R/Fotos/Berge.jpg"
head -c 180000 /dev/urandom >"$R/Dokumente/Mietvertrag.pdf"

ALPINESYNC_LOG=warn a daemon >"$T/a.log" 2>&1 & pids+=($!)
ALPINESYNC_LOG=warn b daemon >"$T/b.log" 2>&1 & pids+=($!)
for _ in $(seq 1 30); do [ -f "$T/b/AlpineSync/Dokumente/Mietvertrag.pdf" ] && break; sleep 1; done
sleep 3

# Pending changes: the MacBook Pro pauses, the MacBook Air keeps working.
b pause >/dev/null
printf '# Ideen\n- Urlaub planen\n- Alpine Sync testen\n' >"$R/Notizen/Ideen.md"
printf '# Meeting\n- Release 0.3.0\n' >"$R/Notizen/Meeting.md"
rm "$R/Notizen/Protokoll.md"
head -c 3100000 /dev/urandom >"$R/Fotos/Wald.jpg"
sleep 4

shot() { # shot <file> [folder]
  rm -f "$OUT/$1"
  ALPINESYNC_SNAPSHOT="$PWD/$OUT/$1" ALPINESYNC_CONFIG="$T/b.toml" "$APP" --manager ${2:+"$2"} >/dev/null 2>&1 &
  local pid=$!
  for _ in $(seq 1 20); do [ -f "$OUT/$1" ] && break; sleep 0.5; done
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  echo "wrote $OUT/$1"
}
shot manager.png
shot manager-folder.png Notizen

# The menu of the menu bar icon (rendered in a window of its own).
rm -f "$OUT/menu.png"
ALPINESYNC_SNAPSHOT="$PWD/$OUT/menu.png" ALPINESYNC_CONFIG="$T/b.toml" "$APP" --menu >/dev/null 2>&1 &
pid=$!
for _ in $(seq 1 20); do [ -f "$OUT/menu.png" ] && break; sleep 0.5; done
kill "$pid" 2>/dev/null || true
wait "$pid" 2>/dev/null || true
echo "wrote $OUT/menu.png"

# Menu bar states and the app icon.
{
  echo 'import AppKit'
  echo 'import SwiftUI'
  # Brand colours (the syncing badge is violet).
  sed -n '/^enum Brand/,/^}/p' app/Sources/AlpineSync/Brand.swift
  # SyncState without its title texts (only the cases are needed).
  sed -n '/^enum SyncState/,/^}/p' app/Sources/AlpineSync/AppModel.swift | sed -n '1,2p'
  echo '}'
  sed -n '/^enum MenuIcon/,$p' app/Sources/AlpineSync/MenuIcon.swift
  cat app/Icon/render-menubar.swift
} >"$T/menubar.swift"
swift "$T/menubar.swift" "$OUT/menubar.png"
sips -Z 256 app/Resources/AppIcon.png --out "$OUT/app-icon.png" >/dev/null
echo "wrote $OUT/menubar.png, $OUT/app-icon.png"

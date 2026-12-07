# Betrieb

## Installation

```sh
cargo build --release
install -m 755 target/release/alpinesync /usr/local/bin/alpinesync
```

Voraussetzungen: macOS (APFS) oder Linux, `git` im `PATH`. Auf macOS beim
ersten Start die Berechtigung „Lokales Netzwerk“ erlauben und bei Bedarf
dem Binary *Festplattenvollzugriff* geben (Dokumente-Ordner).

## Einrichtung

```sh
# beide Macs
alpinesync init --root ~/Code --name "MacBook Pro"

# Mac A: Code anzeigen               Mac B: Code eingeben
alpinesync pair listen                 alpinesync pair connect 192.168.1.20:47124 123456
```

Beim Pairing wird gewarnt, wenn CPU-Architektur oder Root-Pfad abweichen
(native Module in `node_modules`, absolute Pfade in virtualenvs).
Ein neues Pairing ersetzt das alte; `alpinesync unpair <device>` widerruft den
Zugriff sofort.

Dienst:

```sh
alpinesync service install     # LaunchAgent bzw. systemd-User-Unit
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.alpineperspective.alpinesync.daemon.plist
```

Erst-Sync grosser Datenmengen: beide Macs per Thunderbolt-Kabel
(Thunderbolt Bridge) oder Ethernet verbinden und `[peer] address` auf die
Bridge-Adresse setzen.

## Konfiguration (`~/.config/alpinesync/config.toml`)

```toml
device_name = "MacBook Pro"
root = "/Users/chris/Code"
# state_dir = "~/Library/Application Support/AlpineSync"
listen = "0.0.0.0:47123"      # Verbindungen werden nur aus dem LAN angenommen
pair_port = 47124
# pair_name = "MacBook Pro"   # beim Koppeln angezeigt; Standard: Gerätename ohne Besitzer
mode = "two-way"              # two-way | mirror-send | mirror-receive

[peer]
# address = "mac-b.local:47123"   # sonst Bonjour bzw. Adresse vom Pairing
discovery = true
hide_in_unknown_networks = false  # true: in fremden Netzen kein Port, keine Ankündigung

[sync]
quiet_ms = 400                # Ruhezeit nach dem letzten Ereignis
max_quiet_ms = 5000           # Ruhezeit bei Bursts (npm install)
max_wait_s = 30               # spätestens dann erfassen
anti_entropy_s = 60           # Root-Vergleich mit dem Peer
rescan_interval_s = 600       # Stat-Rescan gegen verpasste Ereignisse (0 = aus)
verify_interval_h = 24        # vollständiges Neu-Hashen
fsck_after_apply = true
strip_quarantine = false      # com.apple.quarantine beim Empfang entfernen
default_excludes = true       # .DS_Store, .Spotlight-V100, .Trashes, .fseventsd …
excludes = []                 # z. B. ["**/target", "Scratch/*.tmp"]
# Dateien, die jeder Mac selbst neu schreibt: auf beiden geändert, gewinnt
# die zuletzt geänderte Fassung statt eines Konflikts; die andere kommt in
# den Alpine-Sync-Papierkorb. `*` bleibt in einem Ordner, `**` geht darüber.
newer_wins = ["**/.obsidian/workspace.json", "**/.obsidian/workspace-mobile.json",
              "**/.obsidian/plugins/*/data.json"]
# Build- und Paketordner je Sprache (App: Einstellungen → Ordner).
# false (Standard) = nicht abgleichen; vorhandene Kopien bleiben erhalten.
sync_build_node = false       # node_modules, .next, .nuxt, .svelte-kit, .turbo, .parcel-cache
sync_build_python = false     # .venv, venv/env mit pyvenv.cfg, __pycache__, .mypy_cache, …
sync_build_rust = false       # target neben Cargo.toml
sync_build_swift = false      # .build neben Package.swift, DerivedData, Pods neben Podfile
sync_build_go = false         # vendor neben go.mod
sync_build_terraform = false  # .terraform, .terragrunt-cache (Lock- und State-Dateien bleiben)
sync_git = true               # .git-Ordner (aus: nur der Arbeitsbereich)
tombstone_ttl_days = 30
trash_retention_days = 7       # Alpine-Sync-Papierkorb: höchstens so viele Tage …
trash_max_gb = 1               # … und so viele GB (älteste zuerst, 0 = unbegrenzt), was zuerst greift
journal_retention_days = 7            # Protokoll (alpinesync log), auch in den Einstellungen
```

Konfigurationsänderungen werden beim Neustart des Daemons übernommen.

## Befehle

| Befehl | Zweck |
| --- | --- |
| `alpinesync status [unit] [--json]` | Zustand, Root-Hashes beider Seiten, Konflikte |
| `alpinesync diff [unit]` | Trockenlauf: abweichende Pfade und geplante Aktion mit Grund |
| `alpinesync sync [units…] [--dry-run]` | sofort synchronisieren |
| `alpinesync overwrite <pfad> [--from-peer]` | Stand dieses Macs auf dem anderen durchsetzen (`--from-peer`: umgekehrt). Ersetzte und entfernte Fassungen 14 Tage im Alpine-Sync-Papierkorb des geänderten Macs; offene Konflikte im Bereich gelöst. App: Rechtsklick im Manager |
| `alpinesync first <pfad>` | Ordner/Datei als Nächstes synchronisieren (beide Macs; braucht den Daemon) |
| `alpinesync diag [--minutes 60] [--local] [--json] [--out datei]` | Diagnose: Ereignisse beider Macs auf einer Zeitachse (Scans, Übernahmen, langsame Anfragen, Wartezeit auf den Index, Verbindungen). App: Menü → „Diagnose beider Macs sichern“ legt die letzten 2 h auf den Schreibtisch. Rohdaten je Mac: `events.jsonl` im Zustandsordner (2 × 8 MB, bleibt auf den beiden Macs) |
| `alpinesync verify [unit]` | vollständiges Neu-Hashen, meldet „stille“ Änderungen |
| `alpinesync conflicts [--all]` | Konflikte inkl. Speicherort der fremden Version |
| `alpinesync resolve <id> --keep local\|remote\|both` | Konflikt lösen |
| `alpinesync log [--unit u] [--since 1h] [--json]` | Journal |
| `alpinesync pause [unit]` / `resume [unit]` | anhalten / fortsetzen |
| `alpinesync prefer <unit> local\|remote\|newer\|none` | „dieser Mac gewinnt“; `newer`: die zuletzt geänderte Fassung gewinnt |
| `alpinesync trash list` / `trash empty` / `restore <pfad> [--to ziel]` | Papierkorb anzeigen, leeren, wiederherstellen |
| `alpinesync peers` / `unpair <device>` | Peers verwalten |

Läuft ein Daemon, gehen ändernde Befehle über seinen Steuer-Socket; sonst
werden sie direkt ausgeführt.

## Zustände einer Einheit

| Zustand | Bedeutung |
| --- | --- |
| `in sync` | Root-Hashes beider Seiten gleich |
| `waiting for quiet` | lokale Änderungen, Ruhe-Gate noch zu |
| `differs` | Roots unterschiedlich, Abgleich folgt |
| `conflict` | mindestens ein offener Konflikt |
| `paused` | pausiert |
| `waiting: …` | Anwendung verschoben (Git arbeitet, nicht erfasste lokale Änderung) |

## Fehlerbehebung

| Symptom | Ursache / Abhilfe |
| --- | --- |
| `peer … not reachable` | Peer-Daemon läuft nicht, Firewall, Gäste-WLAN mit Client-Isolation → `[peer] address` setzen |
| Einheit bleibt `waiting: index.lock exists` | ein Git-Befehl hängt oder ist abgestürzt; `.git/index.lock` prüfen |
| Konflikt `git-state` | auf beiden Macs wurde im selben Repo committet: Objekte sind vereinigt, `git log --all`/`git merge <hash>` nutzen, dann `resolve --keep local` oder `remote` |
| Datei versehentlich überschrieben | `alpinesync trash list`, `alpinesync restore <tx>/<pfad>` |
| Datenbank beschädigt | Daemon stoppen, `alpinesync.db*` löschen, starten: Neuaufbau per Scan; abweichende Stände werden als Konflikte gemeldet, nie überschrieben |
| Ausführliche Logs | `ALPINESYNC_LOG=alpinesync=debug alpinesync daemon` |

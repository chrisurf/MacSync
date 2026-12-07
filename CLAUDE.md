# Alpine Sync – Hinweise für Claude Code

## Tests laufen lokal, nicht in GitHub Actions

Die GitHub-Workflows (`ci.yml`, `deps.yml`, `release.yml`) starten nicht mehr
automatisch, nur noch von Hand („Run workflow“). Grund: das Budget für Actions.
Getestet wird lokal mit Claude Code. Deshalb vor **jedem Commit, Push und PR**:

```sh
make check            # cargo fmt --check, clippy -D warnings, alle Tests, cargo deny
(cd app && swift build)   # wenn die App (Swift) geändert wurde
```

- `make check` muss grün sein; ein roter Test wird behoben, nicht übergangen.
- `cargo deny` fehlt? `brew install cargo-deny` (oder `make tools`).
- Linux baut niemand mehr mit: macOS-spezifischer Code (`libc::proc_*`,
  `std::os::macos`) trotzdem hinter `#[cfg(target_os = "macos")]` halten.
- Im PR unter „Geprüft“ eintragen, was lokal lief (Anzahl Tests, clippy, deny).
- Paket für beide Macs: `make pkg`, Kopie nach `~/Desktop/`.

Dependabot ist ebenfalls aus (`open-pull-requests-limit: 0`); Updates gebündelt
mit `make update-deps`.

# Wartung: Abhängigkeiten, Toolchain, Sicherheitsmeldungen

Ziel: jederzeit wissen, *womit* Alpine Sync gebaut wird, und Updates sowie
Sicherheitsmeldungen schnell und kontrolliert einspielen.

## Was festgelegt ist

| Was | Wo | Wirkung |
| --- | --- | --- |
| Rust-Compiler | `rust-toolchain.toml` (`channel = "1.99.1"`) | beide Macs und CI bauen mit identischem Compiler; rustup lädt ihn automatisch |
| Bibliotheken (Crates) | `Cargo.lock` | exakte Versionen aller direkten und transitiven Abhängigkeiten; `make build` verwendet `--locked` |
| Erlaubte Lizenzen, Quellen, Sicherheitsregeln | `deny.toml` | `make audit` / CI schlagen fehl bei RustSec-Meldungen, gezogenen (yanked) Crates, fremden Registries, unzulässigen Lizenzen |
| Build-Version | im Binary (`alpinesync --version`) | Paketversion + Git-Commit; beide Macs zeigen sich im Handshake ihre Version (`make status`) |

## Automatisch (GitHub)

**Seit 0.5.0 laufen keine Workflows mehr automatisch** (Budget für GitHub
Actions): `ci.yml`, `deps.yml` und `release.yml` haben nur noch
`workflow_dispatch`, die übrigen Auslöser sind auskommentiert. Getestet wird
lokal mit Claude Code (`make check`, siehe `CLAUDE.md`). Die Punkte unten
beschreiben den Zustand, wenn die Auslöser wieder eingeschaltet sind.

1. **Dependabot** (`.github/dependabot.yml`): **abgeschaltet**
   (`open-pull-requests-limit: 0`), seit 0.5.0. Updates kommen von Hand
   (`make update-deps`, siehe unten) gebündelt in den Feature-Branch, statt
   als einzelne PRs gegen `main`, die mit dem Branch auseinanderlaufen.
   Wieder einschalten: Limits auf 10 (Crates) bzw. 5 (Actions) setzen – dann
   jeden Montag ein gesammelter Minor-/Patch-PR, je ein PR pro Major-Update
   und einer für die GitHub Actions.
2. **Workflow „Dependencies“** (`.github/workflows/deps.yml`): montags und bei
   jeder Änderung an `Cargo.toml`/`Cargo.lock`/`deny.toml`/`rust-toolchain.toml`
   * `cargo deny check` (RustSec-Datenbank, Lizenzen, Quellen) – **schlägt
     fehl** bei bekannten Schwachstellen,
   * Bericht über neue Rust-Version und verfügbare Crate-Updates in der
     Job-Zusammenfassung.
3. **Einmalig im Repository aktivieren** (Settings → Code security):
   *Dependency graph*, *Dependabot alerts* und *Dependabot security updates*.
   Dann öffnet GitHub für Sicherheitsmeldungen sofort einen eigenen PR,
   unabhängig vom Wochenrhythmus.

Neue Rust-Versionen aktualisiert Dependabot nicht. Der Workflow meldet sie;
das Update ist ein Einzeiler (`make update-toolchain`, siehe unten).

## Manuell (lokal)

```sh
make outdated          # neue Rust-Version? Crate-Updates? Sicherheitsmeldungen?
make update-deps       # Cargo.lock auf neueste kompatible Versionen, danach lint+test
make update-toolchain  # neueste stabile Rust-Version pinnen, danach lint+test
make audit             # cargo deny check (vorher einmal: make tools)
make check             # lint + test + audit – Pflicht vor jedem Push (keine CI)
```

Danach committen, pushen, auf beiden Macs `make update`.

## Reaktion auf eine Sicherheitsmeldung

1. Dependabot-Sicherheits-PR bzw. roter „Dependencies“-Workflow zeigt die
   RUSTSEC-ID und den betroffenen Crate.
2. Gibt es eine gepatchte Version: PR mergen (oder `make update-deps`).
3. Gibt es keine: prüfen, ob Alpine Sync den betroffenen Code nutzt. Wenn nicht,
   die ID mit Begründung in `deny.toml` unter `[advisories] ignore` eintragen;
   wenn doch, Crate ersetzen (Beispiel: [ADR-0009](adr/0009-postcard-statt-bincode.md)).
4. Auf beiden Macs `make update` und Daemons neu starten.

## Versionsstand prüfen

```sh
make version   # Repo-Commit, installierte Version, gepinnte Rust-Version
make doctor    # zusätzlich: ist das Repo hinter origin? ist das installierte Binary aktuell?
make status    # zeigt die Version des Peers und warnt bei unterschiedlichen Builds
```

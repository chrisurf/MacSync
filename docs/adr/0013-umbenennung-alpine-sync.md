# ADR-0013: Umbenennung MacSync → Alpine Sync

- Status: angenommen · Datum: 2026-12-07

## Kontext
Alpine Perspective veröffentlicht seine Apps als Familie mit gemeinsamem
Auftritt: Alpine Finder, Alpine Mail, Alpine Accounting, Alpine Voice Server.
MacSync wird Teil davon – mit Namen, Icon und Farben der Familie und Alpine
Perspective als Herausgeber. Bestehende Installationen auf beiden Macs
dürfen dabei nichts verlieren: Kopplung, Datenbank, offene Konflikte samt
Ablage, Papierkorb, Einstellungen.

## Entscheidung
Ab 0.5.0 heisst alles, was Nutzer und Betriebssystem sehen, **Alpine Sync**:

| Was | bis 0.5 Beta | ab 0.5.0 |
| --- | --- | --- |
| App | `MacSync.app`, `com.alpineperspective.macsync` | `Alpine Sync.app`, `com.alpineperspective.alpinesync` |
| Installer | `MacSync-<version>-arm64.pkg` | `AlpineSync-<version>-arm64.pkg` |
| Werkzeug | `macsync`, `macsync-connect` | `alpinesync`, `alpinesync-connect` |
| Konfiguration | `~/.config/macsync/` | `~/.config/alpinesync/` |
| Zustand | `~/Library/Application Support/MacSync/` | `…/AlpineSync/` |
| Datenbank | `macsync.db` | `alpinesync.db` |
| Logs der App | `~/Library/Logs/MacSync/` | `~/Library/Logs/AlpineSync/` |
| Privatordner im Sync-Ordner | `.macsync/` | `.alpinesync/` |
| Umgebungsvariablen | `MACSYNC_*` | `ALPINESYNC_*` (die alten gelten weiter) |
| Bonjour | `_macsync._tcp`, `_macsync-pair._tcp` | `_alpinesync._tcp`, `_alpinesync-pair._tcp` |
| Noise-Prologue | `macsync/4` | `alpinesync/4` |
| LaunchAgent | `com.alpineperspective.macsync.daemon` | `com.alpineperspective.alpinesync.daemon` |

Icon und Farben folgen der Familie: dunkles Navy-Quadrat mit violettem
Schimmer, Linienzeichnung im Markenverlauf Grün → Türkis → Violett, Berggrat
mit Datenpunkt; hier umschlossen von zwei Pfeilen im Kreis. Quelle ist
`app/Icon/app-icon.svg`, `swift app/Icon/make-icon.swift` erzeugt alle
Grössen. Die Menüleiste zeigt dasselbe Motiv einfarbig. Akzentfarbe der App
ist das Violett der Familie (`Brand.swift`).

**Nicht** umbenannt werden:
- Repository und Crates (`macsync-core`, `macsync-engine`, …): intern, ohne
  Wirkung für Nutzer; das Repository wird später gesondert umgezogen.
- Kennungen in Hashes und Kryptografie (`macsync-pair-v2`, `macsync-mdns-v1`,
  `macsync-network-v1`, wie schon `reposync-entry-v1` usw.): Sie sind Teil des
  Datenformats. Eine Änderung machte etwa die gespeicherten vertrauten Netze
  ungültig.

## Übernahme bestehender Installationen
`alpinesync migrate` läuft beim Start der App und vor jedem Befehl – nur für
die Standard-Installation (nicht bei `--config` auf eine andere Datei oder
gesetztem `ALPINESYNC_CONFIG`/`MACSYNC_CONFIG`):

- **verschiebt, kopiert nie:** Konfiguration, Zustand (Schlüssel, Datenbank,
  Konfliktablage, Telemetrie) und Logs ziehen per `rename` um (selber Datenträger,
  atomar) – nur wenn am Ziel nichts liegt oder ein leerer Ordner;
- **wartet auf den alten Daemon:** antwortet unter dem alten Ort noch ein
  Daemon, wird nichts verschoben (bis zu 10 s Wartezeit, sonst beim nächsten
  Start);
- benennt `macsync.db` (mit WAL-Dateien, die Datenbank zuletzt) in
  `alpinesync.db` um;
- schreibt die absoluten Pfade in der Datenbank um (Konfliktablage,
  Papierkorb-Einträge), damit offene Konflikte lösbar bleiben;
- ein `state_dir` in der Konfiguration, das auf den alten Ort zeigt, folgt;
- der Daemon benennt `.macsync/` im Sync-Ordner in `.alpinesync/` um, mit
  Papierkorb und Staging; `.macsync/` bleibt dauerhaft ausgeschlossen;
- protokolliert alles in `migration.log` im Zustandsordner.

Die App übernimmt ihre Einstellungen (Fenstergrössen, Mitteilungen) aus der
alten Domäne `com.alpineperspective.macsync` und meldet sich neu für den Start
bei der Anmeldung an. Der Installer beendet die alte App und ihren Daemon und
entfernt `MacSync.app`; Daten bleiben liegen, bis die neue App sie übernimmt.

Geprüft an einer Kopie der echten Daten: 2,3 GB Zustand, 2 419 Konfliktpfade,
64 559 Papierkorb-Einträge, Kopplung erhalten.

## Konsequenzen
- Beide Macs müssen gleichzeitig aktualisiert werden: Der neue Prologue und
  die neuen Bonjour-Namen verhindern bewusst eine Verbindung mit MacSync –
  sonst synchronisierte ein alter Mac den neuen Privatordner `.alpinesync/`
  als normale Daten.
- macOS fragt die neue App erneut nach dem Zugriff aufs lokale Netzwerk und
  nach Mitteilungen (neue Bundle-ID).
- Ein LaunchAgent der alten Version wird gemeldet, nicht automatisch ersetzt
  (`alpinesync service install`).

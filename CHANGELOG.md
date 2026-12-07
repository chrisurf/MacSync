# Changelog

## 0.6.0 (in Arbeit)

**Gestaltung wie Alpine Finder** (ADR-0014): Alpine Sync sieht jetzt aus wie
die anderen Apps von Alpine Perspective – aufgebaut wie VS Code, in Navy und
Violett, mit den Lucide-Icons von Alpine Finder.

### App
- Ein Hauptfenster statt vier: Aktivitätsleiste mit Synchronisations-Manager
  (⌘M), Konflikte (⌘K, mit Zähler), Ordnerabgleich (⌘O) und Einstellungen
  (⌘,); eigene Titelleiste mit Suche (⌘F); Tabs mit Akzentlinie; violette
  Statusleiste mit Zustand, anderem Mac, Konflikten, Fortschritt und Version.
- Menü der Menüleiste neu: Zustand mit Pausieren/Fortsetzen, anderer Mac,
  Sync-Ordner, Hinweise und alle Befehle mit Icons und Kurzbefehlen.
- Farben, Schrift und Abstände als Tokens wie in Alpine Finder, hell und
  dunkel; Tabellen mit ruhigem Kopf statt grauer Systemleiste.
- Lucide-Icons überall statt SF Symbols; der Ordnerabgleich zeigt Zustände als
  farbige Symbole statt Emojis.
- Einstellungen als Ansicht mit Seitenleiste (Allgemein, Synchronisation,
  Ordner, Gerät); Einrichtung und Dateivergleich im selben Theme.

## 0.5.0 (2026-12-07)

**MacSync heisst jetzt Alpine Sync** – Teil der App-Familie von Alpine
Perspective (Herausgeber), mit neuem Icon, Menüleisten-Symbol und den
Farben der Familie. Der Installer `AlpineSync-0.5.0-arm64.pkg` ersetzt
`MacSync.app`; beim ersten Start übernimmt Alpine Sync Konfiguration,
Kopplung, Datenbank, offene Konflikte samt Ablage, Papierkorb, Logs und
Einstellungen (verschieben statt kopieren, nie überschreibend, protokolliert
in `migration.log`). Werkzeug `alpinesync`, Orte `~/.config/alpinesync`,
`~/Library/Application Support/AlpineSync`, `.alpinesync` im Sync-Ordner;
`MACSYNC_*`-Variablen gelten weiter. Siehe ADR-0013.

**Beide Macs auf 0.5.0 aktualisieren:** Das Netzwerkprotokoll ist neu
(Version 3). Eine bestehende Kopplung bleibt gültig; ein Mac mit 0.4 und einer
mit 0.5 verbinden sich nicht miteinander.

### Sicherheit
- Fremde im Netz (Café, Hotel, Firmen-WLAN) bekommen keine Antwort mehr:
  Noise KK statt XX, beide Macs kennen den Schlüssel des anderen aus der
  Kopplung. Der Port ist nur offen, solange ein Mac gekoppelt ist
- Verbindungsflut begrenzt: höchstens 4 Verbindungen im Handshake (die
  älteste weicht, damit der eigene Mac durchkommt), 3 s Handshake, nach
  5 Fehlschlägen 60 s Sperre je Adresse, höchstens 8 gekoppelte Verbindungen
- Bonjour zeigt keine feste Geräte-ID mehr, sondern eine stündlich
  wechselnde, die nur der gekoppelte Mac zuordnen kann; Hostname neutral
- Kopplung: Daten (Name, Pfad, Version) verschlüsselt statt nur
  signiert; beide Macs zeigen danach vier gleiche Wörter, die App speichert
  erst nach „Ja, stimmt überein“. Ein Fremder mit falschen Codes beendet das
  Kopplungsfenster nicht mehr (3 Versuche je Adresse, 10 insgesamt). Beim
  Koppeln wird nur ein kurzer Name angekündigt („MacBook Pro“, einstellbar
  unter Einstellungen → Gerät). `pair connect` liest den Code aus
  `ALPINESYNC_PAIR_CODE` oder stdin statt aus der Befehlszeile
- Neu (Standard aus): „In unbekannten Netzen unsichtbar“ – in Netzen, in
  denen der andere Mac nie erreicht wurde, kein offener Port und keine
  Ankündigung; „Diesem Netz vertrauen“ im Menü
- Alpine Sync schreibt und löscht nur innerhalb des Sync-Ordners: nichts unter
  einem Symlink, keine Einträge, die nicht angefragt wurden
- Git-Aufrufe von Alpine Sync führen kein `core.fsmonitor` und keine Hooks
  aus einer synchronisierten `.git/config` aus. Ändert der andere Mac
  `.git/config` oder einen Hook, zeigt der Manager ein Schild am Repository
- Geräteschlüssel: wird nicht geladen, wenn andere ihn lesen können oder
  er manipuliert ist; nicht mehr in Time Machine; State-Verzeichnis 0700;
  Schlüssel werden im Speicher genullt

### Geändert
- Manager, Rechtsklick: „Diesen Stand auf … übertragen“ und „Stand von …
  übernehmen“ für Ordner, Repositorys und Dateien – der gewählte Mac gilt,
  der andere übernimmt genau diesen Stand (abweichende Dateien ersetzt, nur
  dort vorhandene entfernt, beides in dessen Alpine-Sync-Papierkorb), offene
  Konflikte darin sind damit gelöst. Geht von beiden Macs aus
  (`alpinesync overwrite <pfad> [--from-peer]`). Neuer Peer-Befehl `Win`
- Manager: „Git-Hinweis ausblenden“ entfernt das orange Zeichen einer
  geänderten `.git/config`; eine spätere Änderung zeigt es wieder
- Einstellungen → Ordner: Build- und Paketordner je Sprache abschaltbar
  (Node.js, Python, Rust, Swift/Xcode, Go, Terraform), Standard: nicht
  synchronisiert – sie lassen sich auf jedem Mac neu installieren oder bauen.
  Mehrdeutige Namen nur mit Projektdatei (`target` neben `Cargo.toml`,
  `vendor` neben `go.mod`). Git-Ordner eigener Schalter, Standard an.
  Ausschließen löscht nie: die Dateien bleiben auf beiden Macs, sie werden
  nur nicht mehr abgeglichen, auch nicht von einem Mac, der sie noch
  synchronisiert
- Manager: Ordner über Repositorys zeigen deren Änderungen (vorher
  „Synchron“ oben, „Änderungen“ eine Ebene tiefer)
- Ändert sich eine Datei auf dem anderen Mac während der Übertragung (Build
  schreibt neu), wird nur sie ausgelassen und der Rest übernommen; sie folgt
  2 s später. In `.git` bleibt das Repository zusammen
- Index-Zugriffe in Abschnitten von 5 000 Einträgen: Status und Anfragen
  des anderen Macs warten nicht mehr auf große Scans
- Daemon öffnet den Port vor dem Start-Scan (vorher bis zu einer Minute
  unerreichbar); Bonjour bevorzugt IPv4 (verschenkte ~10 s mit
  „No route to host“ auf IPv6-Link-Local)
- Diagnose für beide Macs: jeder Daemon schreibt Ereignisse mit Dauer
  (Scan, Übernahme mit Phasen, langsame Anfragen von App und anderem Mac,
  Wartezeit und Haltezeit der Index-Sperre mit Codestelle, Verbindungen und
  Abweisungen, Zustand jede Minute) nach `events.jsonl`. `alpinesync diag` und
  Menü „Diagnose beider Macs sichern“ holen die Ereignisse des anderen Macs
  über die gekoppelte Verbindung dazu (neuer Befehl `Diag`, ohne Index-Zugriff,
  ältere Builds antworten mit Fehler) und zeigen beide auf einer Zeitachse
  mit ausgeglichenem Uhrversatz. Analyse und Plan: docs/analyse-robustheit.md
- Synchronisations-Manager arbeitet wie ein Dateimanager: Liste und Baum
  kommen direkt von der Platte und stehen sofort – auch ohne laufende
  Synchronisation oder Verbindung, mit allen Ordnern und Dateien (auch
  neuen, noch nicht erfassten). Der Status folgt in zwei Schritten (erst
  dieser Mac, dann der andere) mit „Status wird geladen …“; nur dort
  Vorhandenes erscheint ausgegraut. Hinweise und Fehler in einer schmalen
  Leiste statt anstelle der Liste. Doppelklick/↩/⌘↓ öffnet Dateien mit dem
  Standardprogramm, ⌘↑ geht nach oben, neu: „Pfad kopieren“
- IPC `browse` mit `path` (relativ zum Sync-Ordner) und `local`; wartet nie
  auf den anderen Mac
- Nur noch eine Alpine Sync gleichzeitig: eine zweite Kopie holt die laufende
  nach vorn und beendet sich. Liegt die gestartete App nicht in „Programme“,
  fragt sie, ob die installierte geöffnet werden soll (mit beiden Versionen)
- Versionen sichtbar: Menü und Manager-Fußzeile zeigen „Alpine Sync 0.5.0
  (0309498)“. Läuft nach einem Update noch die alte
  Synchronisation, ersetzt die App sie von selbst durch die neue. Builds mit
  demselben Protokoll arbeiten ohne Hinweis zusammen
- Manager: läuft die Synchronisation nicht, startet „Synchronisation
  starten“ sie direkt aus der Hinweisleiste
- Ordnerabgleich: statt Aktions-Markierung je Zeile zwei Spalten mit
  Häkchen „Kopieren“ und „Verschieben“ (bei „in ALT neuer“/„unklar“ heißt
  „Kopieren“: ALT-Fassung übernehmen). Das Häkchen im Spaltenkopf wählt alle
  sichtbaren Zeilen (keine/einige/alle), Leertaste setzt „Kopieren“ für die
  Auswahl. Dateien in einem gewählten Ordner zeigen „mit Ordner“, gewählte
  Einträge ab 1 GB sind orange markiert

- Protokoll (`alpinesync log`, „Protokoll anzeigen“) wird standardmässig 7
  statt 90 Tage aufbewahrt; einstellbar unter Einstellungen →
  Synchronisation → „Protokoll aufbewahren“ (gilt sofort, ältere Einträge
  werden gelöscht). Bestehende Konfigurationen behalten ihren Wert
  (`journal_retention_days` in `[sync]`)
- Manager: der Status des anderen Mac kommt über eine eigene Verbindung und
  wartet nicht mehr hinter einer laufenden Übertragung („Status wird
  geladen …“ hing im WLAN oft lange)
- Neu: Rechtsklick → „Als Nächstes synchronisieren“ zieht Ordner oder
  Dateien vor; ihr Repository kommt direkt nach dem, das gerade übertragen
  wird, auf beiden Macs. Ein blauer Pfeil markiert, was vorgezogen ist.
  Auf der Befehlszeile: `alpinesync first <pfad>`
- Große Übertragungen laufen über bis zu 4 Verbindungen gleichzeitig (je
  32 MB ausstehend eine weitere); kleine bleiben bei einer. Bricht eine
  zusätzliche Verbindung ab, übernehmen die anderen ihren Teil
- Manager: In einem unbekannten Netz erklärt die Hinweisleiste, warum die
  Macs sich nicht finden, mit Knopf „Diesem Netz vertrauen“
- Obsidian-Fensterlayout (`.obsidian/workspace.json`) und
  Plugin-Einstellungen (`.obsidian/plugins/*/data.json`) werden nicht mehr
  zum Konflikt: jeder Mac schreibt sie bei jedem Klick neu, deshalb gewinnt
  bei Änderungen auf beiden Macs die zuletzt geänderte Fassung, die andere
  kommt in den Alpine-Sync-Papierkorb. Liste in der Config: `newer_wins`
  (Globs wie `excludes`). Für einen ganzen Ordner: `alpinesync prefer <ordner>
  newer`. Offene Konflikte dieser Dateien erledigen sich beim nächsten
  Abgleich
- Alpine-Sync-Papierkorb begrenzt nach Alter **und** Größe, was zuerst greift:
  Standard 7 Tage (bisher 14) und höchstens 1 GB, darüber gehen die
  ältesten Fassungen zuerst (`trash_retention_days`, `trash_max_gb`, 0 =
  unbegrenzt; beides unter Einstellungen → Synchronisation). Aufgeräumt wird
  direkt nach jedem Abgleich, nicht nur stündlich – ein wiederholt
  gerendertes Projekt füllte die Platte sonst binnen Stunden (41,5 GB).
  Passt ein Abgleich nicht auf die Platte, gehen ebenfalls zuerst die
  ältesten Fassungen. Neu: „Papierkorb leeren …“ in den Einstellungen und
  `alpinesync trash empty`. Eine Config mit `trash_retention_days = 14` behält
  die 14 Tage, bis man sie ändert; die Größengrenze gilt sofort
- Jedes Fenster nennt im Titel den Mac („Alpine Sync – Konflikte · MacBook
  Pro M3 CH“), damit Screenshots beider Macs auseinanderzuhalten sind
- Manager, pausiert: Hinweis „Synchronisation pausiert“ mit Knopf
  „Fortsetzen“ statt „anderer Mac nicht erreichbar“ – ein pausierter Mac
  fragt den anderen nicht ab

### Abhängigkeiten
- Alle Crates aktualisiert (statt der Dependabot-PRs #9, #10, #15): u. a.
  rusqlite 0.41 mit SQLite 3.54.1 (behebt RUSTSEC-2026-0459, nicht
  initialisierter Speicher bei fremder `-wal`-Datei), sysinfo 0.40, snow
  0.10.3 mit curve25519-dalek 5.1; `pin-project-lite` 0.2.17 war gezogen
  (yanked). `filetime` entfällt, Zeitstempel setzt jetzt die Standardbibliothek
- RUSTSEC-2026-0620 (curve25519-dalek 4.1.3 über spake2) in `deny.toml`
  begründet ausgenommen: betrifft nur das AVX-512-Backend, das 4.x nur mit
  Nightly-Compiler baut
- Dependabot-Versions-PRs abgeschaltet (`open-pull-requests-limit: 0`);
  Updates kommen gebündelt mit `make update-deps`

### Behoben
- Commit auf einem Mac, während auf dem anderen etwas gestaged war (ein
  Editor oder Plugin staged Dateien, die ein zweites Sync-Werkzeug schon
  gebracht hat): der ganze Git-Zustand blieb als Konflikt hängen, obwohl
  der andere Mac nur zurücklag. Jetzt bestimmen die Refs die Richtung, der
  Index folgt; der zurückliegende Mac übernimmt den Commit sofort und legt
  seinen bisherigen Index einmal in der Konfliktablage ab (`index-…`).
  Ein schon gespeicherter Git-Zustand-Konflikt erledigt sich damit von
  selbst. Wartet der Git-Zustand auf die Commits, geht es nach 2 s weiter
  statt erst mit der nächsten Runde
- Ordner, der auf diesem Mac keinen Platz hat, blieb stumm „nicht
  abgeglichen“: der Grund stand nur im Protokoll. Jetzt zeigen Menü
  („⚠︎ Photos: zu wenig Speicher – nötig 141 GB, frei 15 GB …“), eine
  Mitteilung und `alpinesync status` (Zustand `no space`) an, wie viel fehlt.
  Sobald Platz frei ist, geht es von selbst weiter
- `.git/gk/config` (GitLens/GitKraken schreibt dort bei jedem Zugriff
  Zeitstempel) wurde zum Konflikt, sobald das Repo auf beiden Macs offen
  war. Jetzt wie `FETCH_HEAD` flüchtig: eine Seite gewinnt, ohne Rückfrage
- Speicherplatz-Prüfung zählte auch Inhalte, die dieser Mac schon hat und
  nur klont (eine kopierte Datei, ein Ordner aus einem anderen
  Sync-Ordner): der Ordner blieb „zu wenig Speicher“, obwohl nichts zu
  übertragen war. Jetzt zählt nur, was über das Netz kommt
- App blieb nach dem Start bei „Startet …“ stehen, sobald der Status
  größer als 64 KB war (viele Ordner): die Ausgabe des Hilfsprogramms wurde
  erst nach seinem Ende gelesen, es wartete aber auf den Leser. Ausgabe wird
  jetzt während des Laufs gelesen
- Alte Fassung, von einem anderen Werkzeug zurückgeschrieben, ist kein
  Konflikt mehr: Jede Datei merkt sich ihre letzten Inhalte. Schreibt ein
  zweites Sync-Programm (etwa ein Obsidian-Plugin) oder eine Wiederherstellung
  auf einem Mac eine frühere Fassung mit ihrer alten Zeit zurück, während der
  andere Mac schon weiter ist, gewinnt die neuere Fassung auf beiden Macs.
  Eine alte Fassung mit neuer Zeit (`git reset`, bewusstes Zurückholen) bleibt
  eine echte Änderung. **Protokoll 4:** beide Macs gleichzeitig aktualisieren.
- Zeitreise in Git wird nicht verteilt: Wer in einem Repository einen
  älteren Commit auscheckt (`git checkout <commit>`), um in die Vergangenheit
  zu schauen, dreht damit nicht mehr den anderen Mac zurück. Alpine Sync hält das
  Repository an – nichts wird verteilt, nichts hineingeschrieben – und zeigt
  das im Menü und im Synchronisations-Manager („Alter Stand ausgecheckt“).
  Sobald wieder ein Branch ausgecheckt ist, geht es ohne Konflikt weiter.
  `git reset` auf einem Branch bleibt eine echte Änderung und wird verteilt;
  Repositories, die immer auf einem Commit stehen (Submodule), laufen wie
  bisher.
- Git-Zustand heilt sich selbst: Haben beide Macs HEAD oder Branches
  geschrieben (etwa `git pull` auf beiden, dann ein Commit auf einem), ist
  aber der eine Stand nur ein Vorgänger des anderen, übernimmt Alpine Sync den
  neueren ohne Konflikt. Fehlen die neuen Commits noch, wartet der Git-Zustand
  auf den nächsten Abgleich. Echte Verzweigungen bleiben ein Konflikt.
- Ein neuer Ordner, den der andere Mac gerade erst zu holen beginnt, steht
  im Synchronisations-Manager nicht mehr als „Wird hier gelöscht“. Gelöscht
  heißt nur noch, was der andere Mac wirklich gelöscht hat.
- Menü zeigt klar, ob die Synchronisation läuft, pausiert oder gestoppt ist
  (eigene erste Zeile), und darunter, was gerade passiert. „Wird
  synchronisiert …“ erscheint nur noch, während Alpine Sync wirklich erfasst oder
  abgleicht; Ordner, die nur noch nicht abgeglichen sind, werden als solche
  gezählt, einzeln pausierte Ordner eigens genannt. Vorher stand dort
  dauerhaft „Wird synchronisiert …“, sobald irgendein Ordner abwich
- Git-Repositories in einem nicht synchronisierten Build-Ordner (z. B.
  `.build/checkouts/…`), die schon vorher bekannt waren, werden vergessen
  (Dateien bleiben). Sie wurden halb behandelt und galten für immer als
  „nicht synchron“
- Verschobene oder umbenannte Ordner und Repositories werden nicht neu
  übertragen: Der andere Mac nimmt den Inhalt aus seinem Alpine-Sync-Papierkorb
  (APFS-Klon), statt ihn erneut zu laden. 2 GB dauern Sekunden statt Minuten
- Git-Repositories in einem verschobenen Ordner werden sofort als gelöscht
  erfasst. macOS meldet beim Verschieben nur den Ordner selbst; die Repos
  darin blieben bis zur Nachkontrolle (bis zu 10 Minuten) auf dem anderen Mac
  stehen und mit ihnen der alte Ordner
- Gelöschte Dateien kommen nicht zurück, wenn der andere Mac sie mit gleichem
  Inhalt unabhängig selbst angelegt hatte. Eine Löschung merkt sich, was sie
  gelöscht hat, und gewinnt gegen eine identische Kopie; gegen eine andere
  Fassung gewinnt weiter die Änderung
- Keine Endlosschleife mehr bei Einheiten, die nicht abgleichbar sind (offene
  Konflikte): Ein Mac meldet dem anderen nur noch Abgleiche, die etwas
  geändert haben. Das spart Rechenzeit auf beiden Macs
- Ein auf einem Mac gelöschter Ordner wird auf dem anderen als Ganzes
  gelöscht, auch mit Build-Ordnern (`target`, `node_modules`, …), `.DS_Store`
  und anderem, was nie synchronisiert wird – alles in den Alpine-Sync-Papierkorb.
  Vorher blieb er mit diesen Resten stehen. Neue, noch nicht übertragene
  Arbeit darin bleibt erhalten
- Ein Build-Ordner bleibt einer, wenn seine Projektdatei gelöscht wird
  (`target/CACHEDIR.TAG`, `.build/workspace-state.json`, `Pods/Manifest.lock`,
  `vendor/modules.txt`). Vorher galt `target` ohne `Cargo.toml` als normaler
  Ordner und wurde zum anderen Mac übertragen
- Ein verschobenes oder gelöschtes Repository blieb als `.git/objects` stehen
  und ließ sich nicht mehr löschen: MacSyncs eigene `index.lock` hielt `.git`
  belegt, und `git fsck` auf dem Rest („not a git repository“) holte die
  Objekte aus dem Papierkorb zurück – auf beiden Macs im Wechsel. Leere Ordner
  werden nach dem Freigeben der Sperre entfernt; ohne `.git/HEAD` gilt das
  Repository als entfernt, nicht als beschädigt
- Ausschluss per Muster (`excludes = ["**/target"]`) wertete die Dateien im
  ausgeschlossenen Ordner beim nächsten Scan als gelöscht und hätte sie auf
  dem anderen Mac gelöscht; jetzt werden sie nur vergessen
- Träge Synchronisation in Ordnern mit sehr vielen gelöschten Dateien (z. B.
  nach `cargo clean`): Scan, Prüfbaum und Planung laden nur noch vorhandene
  Dateien, gelöschte Einträge nur Pfad für Pfad. Eine Änderung in einem
  Ordner mit 400 000 gelöschten Einträgen: Scan 0,8 → 0,2 s, Übernahme auf
  dem anderen Mac 1,3 → 0,35 s
- Sender blockierte minutenlang: tauchte ein Ordner (z. B. `target`) nur auf
  einem Mac auf, tauschten beide den ganzen Teilbaum samt Hunderttausender
  gelöschter Einträge aus und hielten dabei die Datenbank gesperrt – der
  andere Mac bekam keine Antwort („too many connections“), die App keinen
  Status. Jetzt werden nur einzelne Pfade abgeglichen (gleiches Protokoll):
  2,1 s → 0,11 s im Test mit 400 000 gelöschten Einträgen
- Nach einem Update hing die alte Synchronisation teils minutenlang weiter
  („Daemon antwortet nicht“, „läuft noch mit …“): sie beendet sich jetzt nach
  höchstens 2 s; eine unterbrochene Übernahme wird beim nächsten Start
  abgeschlossen
- Konflikt lösen in einem sehr großen Ordner (Hunderttausende Einträge, z. B.
  nach `cargo clean`) dauerte Sekunden bis Minuten: Alpine Sync erfasst dabei nur
  noch die betroffenen Dateien statt den ganzen Ordner zweimal zu scannen

- Daemon antwortete nach dem Start mit großer Datenbank minutenlang nicht
  („Der Daemon antwortet nicht“, „Startet …“): Jede Statusabfrage zählte
  alle Einträge neu und hielt dabei die Datenbank fest; die App fragte jede
  Sekunde nach und startete bei Zeitüberschreitung zusätzlich
  `alpinesync status`, sodass sich Hunderte Anfragen stauten. Jetzt: Zählung
  zwischengespeichert und im Hintergrund auf eigener Verbindung, höchstens
  16 gleichzeitige Anfragen am Steuer-Socket (darüber sofort „busy“), die
  App fragt erst nach, wenn die vorige Antwort da ist
- Ersetzte der andere Mac einen Ordner durch einen Symlink, löschte Alpine Sync
  die alten Dateien am Ziel des Symlinks, also außerhalb des Sync-Ordners
- Git-Beispiel-Hooks (`*.sample`) erzeugen keine Protokollwarnungen mehr
- Synchronisations-Manager „hing“ und zeigte „0 Einträge · alles synchron“
  mit „Die Daten konnten nicht geöffnet werden, da sie nicht das korrekte
  Format haben“: eine Zeitüberschreitung der Daemon-Anfrage wurde als
  kaputtes JSON gemeldet und ersetzte die Liste. Jetzt: „Der Daemon
  antwortet nicht (Zeitüberschreitung)“, die Liste bleibt
- Fortschritt: steht die Übertragung, heisst es „Übertragung angehalten –
  anderer Mac antwortet nicht“ statt einer absurden Restzeit („noch ca.
  29'055h 5min“)
- Synchronisations-Manager: Git-Repositories direkt in einem Ordner (z. B.
  `chrisurf/Alpine Sync`) fehlten in der Liste und im Baum; zu sehen waren nur
  die losen Dateien daneben, eine Ebene tiefer stimmte es. Synchronisiert
  wurden sie trotzdem. Ursache: Präfix `chrisurf//` beim Suchen der Einheiten

## 0.4.0 – Duplikate finden, Ordnerabgleich (2026-10-27)

### Hinzugefügt
- `macsync dupes <Ordner> [<Ordner2>]` (`make dupes DIR=…`): findet Ordner und
  Dateien gleichen Namens und sagt, welche Kopie aktuell ist – `IDENTICAL`,
  `NEWER` (die ältere kann weg) oder `DIVERGED` (erst zusammenführen), mit
  Kopier-Zeitpunkt und Änderungen danach. Nur lesend; Inhalte per Hash, nur
  wo Name und Grösse passen; iCloud-Platzhalter werden nicht geladen.
  Ausgabe als Text oder `--json`. Siehe [docs/duplicates.md](docs/duplicates.md)
- `macsync dupes ALT NEU`: zwei Ordner werden als ältere und neuere Kopie
  verglichen (über den relativen Pfad) – pro Hauptordner eine Zeile: ✅
  identisch, 🚮 kann weg, 🟧 prüfen, 🟥 nur in ALT, ➕ nur in NEU. `-v` geht
  in die Unterordner, die nicht weg können, `-vv` nennt die Dateien.
  Verschobene Dateien werden per Hash erkannt. Die Reihenfolge wird an den
  geänderten Dateien geprüft; passt sie nicht, gibt es eine Warnung.
  Die bisherige Duplikatsuche über zwei Ordner: `--within`
- `macsync dupes ALT NEU --files` listet auch die identischen Dateien, mit
  `suggested` (wohin eine fehlende Datei gehört, wenn ihr Ordner in NEU
  verschoben wurde) und `path_new` (andere Schreibweise in NEU)
- `macsync dupes ALT NEU --apply PLAN.json`: führt einen Plan aus – kopieren,
  verschieben, ersetzen oder beide Fassungen behalten (`name (ALT
  JJJJ-MM-TT).ext`). Nie überschreiben: Kopien über eine temporäre Datei,
  per BLAKE3 bestätigt, mit Datum, Rechten und erweiterten Attributen;
  Ersetztes und Verschobenes kommt in den macOS-Papierkorb. Geänderte Dateien
  werden übersprungen. Eine JSON-Zeile je Aktion für die App. Siehe
  [docs/reconcile.md](docs/reconcile.md)
- **Ordnerabgleich** (Menü → Ordnerabgleich …, ⌘O): ALT links, NEU rechts in
  einem gemeinsamen Baum mit den Zuständen aus `macsync dupes`, Warnung bei
  vertauschter Reihenfolge, Filter „Nur Offenes“. Aktionen sammeln sich in
  einem Plan („Vorschläge“, „Ausführen …“), danach neuer Vergleich
- `--apply` meldet vorab die Größe jeder Aktion und beim Kopieren den
  Fortschritt (auch innerhalb großer Dateien); SIGTERM/Ctrl-C bricht nach
  spätestens 1 MB sauber ab, die halbe Kopie wird entfernt. Neue Aktion
  `trash_old`: ALT-Datei oder -Ordner in den Papierkorb, nur wenn NEU von
  jeder Datei eine identische Kopie hat (BLAKE3). Ordnerkopien lassen
  Wiederherstellbares aus (`node_modules`, `.venv`, Caches), `.git` nie
- Cloud-Platzhalter (Google Drive, iCloud): `--apply … --probe` prüft vorab,
  ob die Cloud liefert; liefert sie nicht, nennt der Fehler die Datei
  (`code: cloud_unavailable`) und weitere Cloud-Aktionen werden nicht
  versucht. Die App führt dann nicht aus und erklärt, was zu tun ist
- Ordner aus der Cloud werden vor dem Kopieren mit 16 parallelen Lesern
  geladen: Google Drive braucht pro Datei 1–2 s unabhängig von der Größe,
  nacheinander dauerte ein Repo mit 2 000 Dateien eine Stunde, jetzt gut
  zwei Minuten
- **Dateivergleich**: Textdateien zeilenweise wie in VS Code (nebeneinander
  oder untereinander, Änderungen innerhalb der Zeile, nächste/vorige
  Änderung), Bilder und PDFs nebeneinander
- **Konfliktansicht** (Menü → Konflikte …, ⌘K; im Manager über die rote
  Konflikt-Schaltfläche oder „Konflikt ansehen …“; Klick auf die Mitteilung;
  `open -a MacSync --args --conflicts`): alle offenen Konflikte über alle
  Ordner in einer Liste, nach Ordner und Art filterbar, mit Erklärung in
  Klartext und beiden Fassungen nebeneinander (Größe, Änderungsdatum, „neuer“,
  Öffnen, Im Finder zeigen, Vergleichen mit FileMerge). Lösen pro Konflikt
  oder gesammelt für eine Auswahl (⌘A); „Erledigt“ zeigt die Historie.
  Siehe [docs/sync-manager.md](docs/sync-manager.md#7-konflikte)
- `macsync resolve` nimmt mehrere IDs oder `--all [--unit <Ordner>]`; jede
  Einheit wird dabei nur einmal erfasst statt einmal pro Konflikt. IPC
  `conflicts` und `resolve-many`

### Behoben
- Ein unlesbarer Startordner (z. B. Google Drive ohne Festplattenvollzugriff)
  galt als leer – und der andere Ordner damit als „enthält alles“. Jetzt
  bricht `dupes` mit Fehlermeldung und Hinweis auf die Berechtigung ab;
  unlesbare Unterordner gelten nie als löschbar
- **Umbenennen nur der Gross-/Kleinschreibung** (`agent` → `Agent`) auf
  APFS: kam beim anderen Mac als `case-collision`-Konflikt plus Löschen in
  den Papierkorb an und wurde erst in einer weiteren Runde neu übertragen.
  Jetzt wird die Datei bzw. der Ordner dort in einem Schritt umbenannt –
  ohne Konflikt, ohne Löschen, ohne erneute Übertragung; Inhaltsänderungen
  im selben Zug werden übernommen
- **Hauptordner bzw. Repository umbenannt** (`obsidian` → `Obsidian`): Der
  alte Name blieb als zweiter Ordner bestehen, der dieselben Dateien mit
  eigenen Versionsvektoren erfasste – Hunderte Konflikte, im Manager
  `obsidian` und `Obsidian` nebeneinander. Jetzt wird der Ordner
  umbenannt (Historie bleibt), der andere Mac zieht die Schreibweise nach.
  Solche Doppel aus älteren Versionen werden beim Start entfernt, ihre
  Konflikte geschlossen; Dateien bleiben unberührt. Ist ein Ordner auf
  beiden Macs unterschiedlich geschrieben, wartet MacSync, statt hin und
  her umzubenennen – auf einem Mac angleichen genügt
- Echte Kollision der Schreibweise (`todo.md` und `TODO.md` unabhängig
  angelegt): „Version des anderen Macs übernehmen“ übernahm den Inhalt, aber
  nicht dessen Schreibweise. Jetzt wird auch umbenannt
- `make app` packte mit neueren Swift-Versionen eine veraltete App ein
  (Ausgabeordner `.build/out/Products` statt `.build/arm64-apple-macosx`);
  der Pfad wird jetzt von `swift build --show-bin-path` erfragt

## 0.3.0 – MacSync, Synchronisations-Manager (2026-10-26)

### Umbenennung RepoSync → MacSync (ADR-0011)
- Alles heisst jetzt MacSync: Werkzeug `macsync` / `macsync-connect`, Crates
  `macsync-*`, Konfiguration `~/.config/macsync/`, Zustand
  `~/Library/Application Support/MacSync/` mit `macsync.db`, Privatordner
  `.macsync/`, Umgebungsvariablen `MACSYNC_*`, Bonjour `_macsync._tcp`,
  LaunchAgent `com.alpineperspective.macsync.daemon`
- Bestehende Installationen werden automatisch übernommen (`macsync migrate`,
  läuft vor jedem Befehl und beim App-Start); Kopplung bleibt erhalten
- Protokollversion 2: **beide Macs aktualisieren** – 0.3.0 verbindet sich
  nicht mit älteren Versionen
- README neu mit Screenshots; `make screenshots` erzeugt sie mit Demo-Daten
- `open -a MacSync --args --manager [Ordner]` öffnet den Manager direkt

### Geändert
- Die App heisst **MacSync** (`MacSync.app`, Installer
  `MacSync-<version>-arm64.pkg`, Bundle-ID `com.alpineperspective.macsync`).
  Der Installer entfernt `RepoSync.app` aus 0.2.0; Konfiguration, Kopplung und
  das CLI `reposync` bleiben unverändert
- Menüleisten-Symbol: Synchronisationspfeile plus farbiger Zustandspunkt –
  grün ✓ synchron, blau … überträgt, orange ❙❙ pausiert, orange ! anderer Mac
  nicht erreichbar, rot ! Konflikt, rot ✕ gestoppt
- Bereits eingerichtete Macs starten MacSync beim ersten Start künftig bei der
  Anmeldung (abschaltbar in den Einstellungen)

### Hinzugefügt
- **Synchronisations-Manager** (Menü → Synchronisations-Manager …, ⌘M):
  Verzeichnisansicht mit dem Zustand jeder Datei auf beiden Macs (synchron,
  wird gesendet/geholt, wird gelöscht, Konflikt), Filter „Nicht synchron“,
  Suche; Aktionen Jetzt synchronisieren, Pausieren (Hauptordner), Konflikt
  lösen, Im Finder zeigen, In den Papierkorb; links ein ein-/ausblendbarer,
  in der Breite verstellbarer Verzeichnisbaum mit Markierung geänderter
  Ordner (docs/sync-manager.md)
- **Fortschritt**: Prozent, Dateien, Bytes, aktuelle Datei, Geschwindigkeit
  und Restzeit im Menü und im Manager; der sendende Mac zeigt „Sende an …“
- Das Menüleisten-Symbol dreht sich während der Synchronisation
- Gelöschte Hauptordner verschwinden aus dem Manager, sobald beide Macs die
  Löschung kennen (vorher erschienen sie wegen der 30 Tage aufbewahrten
  Löschvermerke weiter als „vorhanden · synchron“); bis dahin „Wird auf …
  gelöscht“ bzw. „Wird hier gelöscht“
- `reposync browse [VERZEICHNIS] [--json]`, IPC `browse`; `status` liefert
  `transfer`, `served_bytes`, `served_ms`
- App-Icon (`app/Resources/AppIcon.icns`, erzeugt von `app/Icon/make-icon.swift`)
- Entwickler-Angabe: Alpine Perspective GmbH, alpineperspective.com – im
  Fenster „Über MacSync“, in den Einstellungen und im Copyright der App

## 0.2.0 – Mac-App (2026-10-26)

### Hinzugefügt
- **RepoSync.app**: Menüleisten-App für Apple Silicon (macOS 14+) – Zustand,
  Verzeichnis und gekoppelter Mac auf einen Blick; Jetzt synchronisieren,
  Pausieren; Einstellungen (Bei Anmeldung starten, Mitteilungen bei
  Konflikten, Verzeichnis, Richtung, Gerätename, Kopplung, CLI installieren);
  Einrichtungsassistent ohne Terminal (ADR-0010)
- Installer `RepoSync-<version>-arm64.pkg`; `make app`, `make pkg`,
  `make install-app`
- Release-Pipeline: Merge auf `main` mit neuer Version erzeugt ein
  GitHub-Release mit dem Installer; jeder PR baut ihn als Artefakt
- `reposync discover`, `reposync pair … --json`; der wartende Mac meldet sich
  per Bonjour an, der andere findet ihn ohne Rechnernamen
- `reposync-connect` (`scripts/connect.sh`, `make connect`): verbindet zwei
  Macs in einem Schritt – Konfiguration, Bonjour-Suche, Pairing, Start;
  erkennt selbst, welcher Mac wartet und welcher sich verbindet
- `reposync-connect` fragt nach dem Verzeichnis, `--stop` / `make stop`,
  `make connect-help`, Kurzanleitung `MAKE-HELP.md`
- `make doctor` prüft, ob der C-Linker mit dem Standard-SDK funktioniert
- `Makefile` (doctor, install, update, version, sandbox, init, pair-*, run,
  status, lint, test, e2e, bench, audit, outdated, update-deps, update-toolchain)
- `scripts/doctor.sh` (Voraussetzungen, Versionen, Netzwerk, Firewall,
  Terminal.app) und `scripts/check-updates.sh`
- Gepinnte Toolchain (`rust-toolchain.toml`, Rust 1.99.1)
- Build-Version mit Git-Commit in `reposync --version`, im Handshake und in
  `status` (Warnung bei unterschiedlichen Builds)
- Dependabot (Crates, GitHub Actions), Workflow „Dependencies“ mit
  `cargo deny` (RustSec, Lizenzen, Quellen), `deny.toml`
- Hinweis im Log, wenn macOS den Zugriff aufs lokale Netz blockiert
- Doku: Getting Started auf zwei Macs, Wartung

### Geändert
- Hostnamen werden bevorzugt per IPv4 aufgelöst (vorher scheiterte
  `pair connect` an IPv6-Link-Local-Adressen)
- Peer-Adresse ohne Host (`:47123`) wird abgewiesen
- Standard-Gerätename auf macOS ist der Computername
- Das macOS-Attribut `com.apple.provenance` wird nicht mehr synchronisiert
  (rechnerlokal; liess Dateien sonst dauerhaft als geändert erscheinen)
- `bincode` (nicht mehr gewartet, RUSTSEC-2025-0141) durch `postcard`
  ersetzt (ADR-0009); Binärformat inkompatibel zu früheren Dev-Builds
- CI nutzt die Make-Targets

## 0.1.0 – MVP (2026-10-20)

Erste funktionsfähige Version gemäss [Implementierungsplan](docs/implementation-plan.md).

### Hinzugefügt
- Datenmodell mit BLAKE3, Merkle-Baum je Einheit, Versionsvektoren, Tombstones
- Git-bewusste Erfassung: Ruhe-Gate, semantischer Index-Hash, Hardlink-Gruppen,
  xattrs, BSD-Flags (macOS), Symlinks, leere Ordner, verschachtelte Repos
- Empfängergesteuertes Protokoll mit Merkle-Abstieg, Bündelung, zstd,
  Bereichs-Transfer, lokaler Deduplizierung (Reflink/`clonefile`)
- Atomare Anwendung in Git-Reihenfolge mit eigenem `index.lock`,
  Transaktionsjournal, Crash-Recovery, Papierkorb, `fsck`-Sicherheitsnetz
- Konfliktklassen inkl. Git-Kohärenzgruppe, Case-Kollision, Ändern-vor-Löschen,
  Reflog-Merge, Konfliktspeicher, Auflösung `local | remote | both`
- Zweiweg-, Spiegel-Sender-, Spiegel-Empfänger-Modus, Richtungsvorgabe je Einheit
- Pairing per SPAKE2 (6-stelliger Code), Noise-XX-Transport, LAN-only, mDNS
- Daemon mit Watcher, adaptiver Ruhezeit, Anti-Entropie, Steuer-Socket
- CLI `reposync` mit allen im Konzept genannten Befehlen
- Tests: Unit, Property (VV, decide, Konvergenz), Integration mit echten
  Git-Repos, Netzwerk, E2E mit zwei Daemons, Benchmark; CI für Linux und macOS

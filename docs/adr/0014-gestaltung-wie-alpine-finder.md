# ADR-0014: Gestaltung wie Alpine Finder

- Status: angenommen · Datum: 2026-12-07

## Kontext
Alpine Sync trägt seit 0.5.0 Namen, Icon und Akzentfarbe der App-Familie von
Alpine Perspective (ADR-0013). Die Fenster sahen aber weiter wie eine
Standard-Mac-App aus: graue Flächen, SF Symbols, Systemmenü, vier getrennte
Fenster. Alpine Finder zeigt, wie die Familie aussieht: aufgebaut wie VS Code,
Navy und Violett, Lucide-Linienicons, 13-pt-Schrift.

## Entscheidung
Ab 0.6.0 folgt die App dem Theme „Alpine“ von Alpine Finder
(`src/shared/themes.ts` dort):

- **Ein Hauptfenster** statt vier: eigene Titelleiste mit Suche (⌘F),
  Aktivitätsleiste links (Manager ⌘M, Konflikte ⌘K mit Zähler, Ordnerabgleich
  ⌘O, Einstellungen ⌘, unten), Tabs mit Akzentlinie, violette Statusleiste
  (Zustand, anderer Mac, Konflikte, Fortschritt, Version). Die Modelle bleiben
  in ihren Haltern (`ManagerWindow`, `ConflictsWindow`, `ReconcileWindow`) und
  werden beim Schließen des Fensters gestoppt.
- **Farben und Schrift** als Tokens wie in Alpine Finder (`Theme.swift`:
  `bg`, `bgSidebar`, `bgPane`, `text2`, `border`, `statusbarBg` …), hell und
  dunkel nach macOS. Tabellen bekommen einen eigenen Kopf
  (`ThemedHeaderView`) statt der grauen Systemleiste.
- **Icons:** Lucide in derselben Version wie Alpine Finder, erzeugt mit
  `node app/Icon/make-lucide.mjs <lucide-react>` nach `LucideIcons.swift`
  (ISC-Lizenz, Vermerk in der Datei). Die Emojis des Ordnerabgleichs werden in
  der App zu Symbolen mit Zustandsfarbe; die Befehlszeile behält sie.
- **Menüleiste:** ein eigenes Menü-Panel (`MenuBarExtra` im Fensterstil) mit
  Zustand, anderem Mac, Hinweisen und Befehlen samt Kurzbefehlen.
- Einrichtung und Dateivergleich bleiben eigene Fenster, im selben Theme.

## Konsequenzen
- Ein Fenster statt vier: Manager, Konflikte und Ordnerabgleich teilen sich
  Platz und Position; Wechsel über die Aktivitätsleiste oder die Kurzbefehle.
- Die Einstellungen sind kein eigenes Systemfenster mehr, sondern eine Ansicht.
- Neue Icons: in `make-lucide.mjs` eintragen und das Skript erneut laufen
  lassen, nicht von Hand in `LucideIcons.swift`.

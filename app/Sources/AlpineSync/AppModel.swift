import AppKit
import Foundation
import ServiceManagement
import UserNotifications

/// Status as reported by `alpinesync status --json` / the daemon socket.
struct Status: Decodable {
    struct Peer: Decodable {
        var address: String?
        var device: String?
        var name: String?
        var paired: String?
    }

    struct Unit: Decodable {
        var name: String
        var state: String
        var conflicts: Int
        var lastSync: String?
        var paused: Bool
        var oldCommit: String?
        /// Set while the last pull did not fit on this Mac's disk.
        struct NoSpace: Decodable, Equatable {
            var need: Int64
            var free: Int64
        }

        var noSpace: NoSpace?
    }

    var daemon: Bool?
    var paused: Bool?
    var name: String?
    var device: String?
    var mode: String?
    var root: String?
    var peer: Peer?
    var peerOnline: Bool?
    var peerLastContact: String?
    var peerError: String?
    var peerVersion: String?
    struct Network: Decodable {
        var known: Bool
        var hidden: Bool
        var hideUnknown: Bool
    }

    var network: Network?
    /// Units the user put first, with the path chosen in the manager.
    struct Priority: Decodable {
        var unit: String
        var path: String
    }

    var priority: [Priority]?
    struct Transfer: Decodable {
        var unit: String
        var filesTotal: Int64
        var filesDone: Int64
        var bytesTotal: Int64
        var bytesDone: Int64
        var startedMs: Int64
        var current: String
    }

    var units: [Unit]
    var version: String?
    /// The daemon is capturing or pulling right now / has work due.
    var busy: Bool?
    var queued: Int?
    /// Content transfer in progress (this Mac receives).
    var transfer: Transfer?
    /// Bytes served to the other Mac so far, and when the last ones went out.
    var servedBytes: Int64?
    var servedMs: Int64?
    /// The Alpine Sync trash on this Mac (previous versions).
    struct Trash: Decodable {
        var folders: Int
        var bytes: Int64
    }

    var trash: Trash?

    var conflicts: Int { units.reduce(0) { $0 + $1.conflicts } }
    var lastSync: Date? {
        units.compactMap { $0.lastSync.flatMap(Status.parseDate) }.max()
    }

    static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}

/// What is moving right now, for the progress display.
struct Activity: Equatable {
    enum Direction { case receiving, sending }
    var direction: Direction
    var unit: String = ""
    var current: String = ""
    var filesDone: Int64 = 0
    var filesTotal: Int64 = 0
    var bytesDone: Int64 = 0
    var bytesTotal: Int64 = 0
    /// Bytes per second (smoothed).
    var rate: Double = 0
    /// No byte arrived for a while: the other Mac does not answer.
    var stalled = false

    var fraction: Double? {
        bytesTotal > 0 ? min(1, Double(bytesDone) / Double(bytesTotal)) : (filesTotal > 0 ? Double(filesDone) / Double(filesTotal) : nil)
    }

    var remaining: TimeInterval? {
        guard direction == .receiving, !stalled, rate > 0, bytesTotal > bytesDone else { return nil }
        let t = Double(bytesTotal - bytesDone) / rate
        // A decaying rate yields absurd estimates ("noch ca. 29'055h").
        return t < 100 * 3600 ? t : nil
    }

    static let stalledText = "Übertragung angehalten – anderer Mac antwortet nicht"

    static func bytes(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }

    static func duration(_ t: TimeInterval) -> String {
        if t < 60 { return "unter 1 Min." }
        let f = DateComponentsFormatter()
        f.allowedUnits = t < 3600 ? [.minute] : [.hour, .minute]
        f.unitsStyle = .abbreviated
        return f.string(from: t) ?? ""
    }

    /// One line for the menu.
    func summary(peer: String) -> String {
        switch direction {
        case .sending:
            return "Sende an \(peer)" + (rate > 0 ? " · \(Activity.bytes(Int64(rate)))/s" : "")
        case .receiving:
            var s = "Empfange"
            if let f = fraction { s += " \(Int(f * 100)) %" }
            if stalled { return s + " · " + Activity.stalledText }
            if let r = remaining { s += " · noch ca. \(Activity.duration(r))" }
            return s
        }
    }
}

extension Status.Unit {
    /// What is missing on this disk, or `nil` while the unit fits.
    var noSpaceLine: String? {
        guard let n = noSpace else { return nil }
        return "\(name): zu wenig Speicher auf diesem Mac – nötig \(Activity.bytes(n.need)), frei \(Activity.bytes(n.free)). "
            + "Bitte \(Activity.bytes(max(0, n.need - n.free))) freigeben, dann geht es von selbst weiter."
    }
}

enum SyncState: Equatable {
    case notConfigured, starting, stopped(String), paused, conflict(Int), offline, syncing, pending(Int), inSync

    var title: String {
        switch self {
        case .notConfigured: return "Nicht eingerichtet"
        case .starting: return "Startet …"
        case .stopped: return "Synchronisation gestoppt"
        case .paused: return "Pausiert"
        case .conflict(let n): return n == 1 ? "1 Konflikt" : "\(n) Konflikte"
        case .offline: return "Anderer Mac nicht erreichbar"
        case .syncing: return "Wird synchronisiert …"
        case .pending(let n): return n == 1 ? "1 Ordner noch nicht abgeglichen" : "\(n) Ordner noch nicht abgeglichen"
        case .inSync: return "Synchron"
        }
    }
}

extension SyncState {
    var isPending: Bool {
        if case .pending = self { return true }
        return false
    }

    /// Whether the background synchronisation runs at all.
    var runLine: String {
        switch self {
        case .notConfigured: return "Nicht eingerichtet"
        case .starting: return "Synchronisation startet …"
        case .stopped: return "■ Synchronisation gestoppt"
        case .paused: return "❙❙ Synchronisation pausiert"
        default: return "▶︎ Synchronisation läuft"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var status: Status?
    @Published private(set) var state: SyncState = .starting
    @Published private(set) var activity: Activity?
    /// Frame of the turning menu bar arrows while syncing.
    @Published private(set) var spinFrame = 0
    private var spinTimer: Timer?
    private var lastSample: (bytes: Int64, served: Int64, at: Date)?
    private var rate: Double = 0
    /// Last time the received byte count grew (stall detection).
    private var progressAt: Date?
    @Published var lastError: String?
    /// Version of the bundled helper (what a (re)started daemon runs) and of
    /// the running daemon, as `alpinesync --version` prints them.
    @Published private(set) var helperVersion: String?
    @Published private(set) var daemonVersion: String?
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    let daemon = DaemonProcess()
    private var timer: Timer?
    private var refreshing = false
    private var lastConflicts = 0
    /// Units already reported as not fitting on the disk.
    private var reportedNoSpace: Set<String> = []

    var isConfigured: Bool { FileManager.default.fileExists(atPath: Paths.config.path) }
    var config: ConfigFile? { ConfigFile.load() }

    func launch() {
        Task { helperVersion = await Task.detached { Version.helper(Paths.binary) }.value }
        LegacyDefaults.migrate()
        CLI.migrate()
        if isConfigured {
            daemon.start()
            // Already set up (CLI or RepoSync 0.2.0): start at login like
            // the setup assistant would – once; the user can turn it off.
            // Not for test/demo setups with their own configuration.
            let standard = Env.value("CONFIG") == nil
            if standard, !UserDefaults.standard.bool(forKey: "offeredLaunchAtLogin") {
                UserDefaults.standard.set(true, forKey: "offeredLaunchAtLogin")
                setLaunchAtLogin(true)
            }
        } else if Env.value("RECONCILE") == nil {
            SetupWindow.shared.show()
        }
        // `open -a "Alpine Sync" --args --manager [Ordner]` opens the sync manager directly.
        let args = CommandLine.arguments
        if isConfigured, let i = args.firstIndex(of: "--manager") {
            let path = args.indices.contains(i + 1) && !args[i + 1].hasPrefix("-") ? args[i + 1] : nil
            ManagerWindow.shared.show(path: path)
        }
        // `open -a "Alpine Sync" --args --conflicts [id]` opens the conflict view.
        if isConfigured, let i = args.firstIndex(of: "--conflicts") {
            ConflictsWindow.shared.show(select: args.indices.contains(i + 1) ? Int64(args[i + 1]) : nil)
        }
        // `open -a "Alpine Sync" --args --settings` opens the settings.
        if args.contains("--settings") {
            Workbench.shared.show(.settings)
            if let snapshot = Env.value("SNAPSHOT") { Workbench.shared.snapshot(to: snapshot, after: 2) }
        }
        // Screenshots only: the menu of the menu bar icon in a window of its own.
        if args.contains("--menu"), let snapshot = Env.value("SNAPSHOT") {
            MenuPanel.snapshot(to: snapshot)
        }
        // ALPINESYNC_RECONCILE="ALT|NEU" opens the folder reconcile and compares
        // (screenshots with ALPINESYNC_SNAPSHOT, see ReconcileWindow).
        if let r = Env.value("RECONCILE") {
            let parts = r.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            ReconcileWindow.shared.show(old: parts.first.flatMap { $0.isEmpty ? nil : $0 },
                                        new: parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in await AppModel.shared.refresh() }
        }
        Task { await refresh() }
    }

    func quit() {
        daemon.stop()
        // An open sheet (e.g. the result of a reconcile) would block terminating.
        for w in NSApp.windows { if let s = w.attachedSheet { w.endSheet(s) } }
        NSApp.terminate(nil)
    }

    // MARK: status

    func refresh() async {
        guard isConfigured else {
            status = nil
            state = .notConfigured
            return
        }
        // The timer fires every second; a slow answer must not start a second
        // request next to it (they would pile up in the daemon).
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let running = daemon.isRunning
        let answer: Result<Any?, Error> = await Task.detached { Result { try IPC.call(["cmd": "status"]) } }.value
        if case .failure = answer, status != nil {
            // The daemon runs but is busy: keep the last status instead of
            // asking again through the command line (that would wait for the
            // same daemon).
            return
        }
        let fromDaemon: Any? = try? answer.get()
        var s: Status?
        if let obj = fromDaemon {
            s = decode(obj)
        } else if case .success = answer, let out = try? await CLI.run(["status", "--json"]) {
            // No daemon socket: read the state directly.
            s = try? Self.decoder.decode(Status.self, from: Data(out.utf8))
        }
        status = s
        daemonVersion = fromDaemon != nil ? s?.version : nil
        replaceOutdatedDaemon()
        activity = fromDaemon != nil ? measure(s) : nil
        state = Self.state(s, daemonRunning: fromDaemon != nil, starting: running, exit: daemon.lastExit)
        if activity != nil, state == .inSync || state == .offline || state.isPending { state = .syncing }
        updateSpin()
        notifyConflicts(s?.conflicts ?? 0)
        notifyNoSpace(s?.units ?? [])
    }

    /// Current transfer with a smoothed rate from consecutive samples.
    private func measure(_ s: Status?) -> Activity? {
        let now = Date()
        let served = s?.servedBytes ?? 0
        let received = s?.transfer?.bytesDone ?? 0
        defer { lastSample = (received, served, now) }
        let dt = lastSample.map { now.timeIntervalSince($0.at) } ?? 0
        if let t = s?.transfer {
            var a = Activity(direction: .receiving, unit: t.unit, current: t.current, filesDone: t.filesDone,
                             filesTotal: t.filesTotal, bytesDone: t.bytesDone, bytesTotal: t.bytesTotal)
            if let last = lastSample, dt > 0, received >= last.bytes {
                rate = rate == 0 ? Double(received - last.bytes) / dt : 0.7 * rate + 0.3 * Double(received - last.bytes) / dt
            } else {
                let elapsed = now.timeIntervalSince1970 - Double(t.startedMs) / 1000
                rate = elapsed > 0 ? Double(t.bytesDone) / elapsed : 0
            }
            a.rate = rate
            if lastSample == nil || received != lastSample?.bytes { progressAt = now }
            a.stalled = now.timeIntervalSince(progressAt ?? now) >= 10
            return a
        }
        progressAt = nil
        // Sending: the other Mac fetched data from us within the last 3 s.
        if let ms = s?.servedMs, ms > 0, now.timeIntervalSince1970 - Double(ms) / 1000 < 3 {
            var a = Activity(direction: .sending)
            if let last = lastSample, dt > 0, served >= last.served {
                rate = 0.5 * rate + 0.5 * Double(served - last.served) / dt
            }
            a.rate = rate
            return a
        }
        rate = 0
        return nil
    }

    private func updateSpin() {
        let spinning = state == .syncing
        if spinning, spinTimer == nil {
            spinTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                Task { @MainActor in AppModel.shared.spinFrame = (AppModel.shared.spinFrame + 1) % MenuIcon.frames }
            }
        } else if !spinning, let t = spinTimer {
            t.invalidate()
            spinTimer = nil
            spinFrame = 0
        }
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    private func decode(_ obj: Any) -> Status? {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
        return try? Self.decoder.decode(Status.self, from: data)
    }

    private static func state(_ s: Status?, daemonRunning: Bool, starting: Bool, exit: String?) -> SyncState {
        guard daemonRunning, let s else {
            if starting { return .starting }
            return .stopped(exit ?? "")
        }
        if s.paused == true { return .paused }
        if s.conflicts > 0 { return .conflict(s.conflicts) }
        if s.peer == nil { return .notConfigured }
        if s.peerOnline != true { return .offline }
        // A unit that differs is not yet work in progress: the daemon says
        // whether it is capturing or pulling (older daemons do not).
        let open = s.units.filter { !$0.paused && $0.oldCommit == nil && $0.state != "in sync" && $0.state != "paused" }.count
        guard let busy = s.busy else { return open > 0 ? .syncing : .inSync }
        if busy || (s.queued ?? 0) > 0 { return .syncing }
        return open > 0 ? .pending(open) : .inSync
    }

    // MARK: actions

    func syncNow() { send(["cmd": "sync", "units": NSNull(), "dry_run": false], timeout: 3600) }
    func pause() { send(["cmd": "pause", "unit": NSNull()]) }
    func resume() { send(["cmd": "resume", "unit": NSNull()]) }

    private func send(_ req: [String: Any], timeout: Int = 30) {
        Task {
            do {
                _ = try await Task.detached { try IPC.call(req, timeout: timeout) }.value
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
            await refresh()
        }
    }

    /// "Alpine Sync 0.5.0 (0309498)".
    var versionLine: String {
        "Alpine Sync " + (helperVersion.map(Version.short) ?? Version.bundle() ?? "")
    }

    /// Build of the daemon that was last replaced, so a daemon that keeps
    /// coming back (started from the Terminal) is not restarted in a loop.
    private var replacedDaemon: String?

    /// After an update the old daemon may still be running: replace it with
    /// the app's helper, without asking – also one not started by this app.
    private func replaceOutdatedDaemon() {
        guard let d = daemonVersion, let h = helperVersion, d != h, replacedDaemon != d else { return }
        replacedDaemon = d
        if daemon.isRunning {
            restartDaemon()
            return
        }
        Task {
            let stopped = await Task.detached { IPC.stopDaemon() }.value
            if !stopped { lastError = "Die laufende Synchronisation ließ sich nicht beenden." }
            daemon.start()
            await refresh()
        }
    }

    func startSync() {
        daemon.start()
        Task { await refresh() }
    }

    func restartDaemon() {
        daemon.restart()
        Task { await refresh() }
    }

    /// Changes a top-level config value and restarts the daemon to apply it.
    func setConfig(_ key: String, _ value: String) {
        guard var c = config else { return }
        c.set(key, value)
        do {
            try c.save()
            restartDaemon()
        } catch {
            lastError = "Konfiguration nicht gespeichert: \(error.localizedDescription)"
        }
    }

    /// Changes an integer in a config table (e.g. `[sync]`) and restarts the daemon.
    func setConfig(_ key: String, _ value: Int, in section: String) {
        guard var c = config else { return }
        c.set(key, value, in: section)
        saveAndRestart(c)
    }

    func setConfig(_ key: String, _ value: Bool, in section: String) {
        guard var c = config else { return }
        c.set(key, value, in: section)
        saveAndRestart(c)
    }

    /// Remove every previous version from the Alpine Sync trash, after asking.
    func emptyTrash() {
        let size = status?.trash.map { Activity.bytes($0.bytes) }
        let alert = NSAlert()
        alert.messageText = "Alpine-Sync-Papierkorb leeren?"
        alert.informativeText = "Alle früheren Fassungen\(size.map { " (\($0))" } ?? "") werden endgültig gelöscht und lassen sich nicht mehr wiederherstellen. Deine aktuellen Dateien bleiben unberührt."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Abbrechen")
        alert.addButton(withTitle: "Endgültig löschen").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        send(["cmd": "empty-trash"], timeout: 300)
    }

    /// Remember the current network: Alpine Sync listens here again although it
    /// hides in unknown networks.
    func trustNetwork() { send(["cmd": "trust-network"]) }

    /// Several booleans of `[sync]` at once, one daemon restart.
    func setSyncFlags(_ flags: [String: Bool]) {
        guard var c = config else { return }
        for (k, v) in flags { c.set(k, v, in: "sync") }
        saveAndRestart(c)
    }

    private func saveAndRestart(_ c: ConfigFile) {
        do {
            try c.save()
            objectWillChange.send()
            restartDaemon()
        } catch {
            lastError = "Konfiguration nicht gespeichert: \(error.localizedDescription)"
        }
    }

    func unpair() async {
        guard let device = status?.peer?.device else { return }
        daemon.stop()
        do {
            _ = try await CLI.run(["unpair", device])
        } catch {
            lastError = error.localizedDescription
        }
        daemon.start()
        await refresh()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            lastError = "Anmeldeobjekt: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openLog() {
        NSWorkspace.shared.open(Paths.logFile)
    }

    /// Events of both Macs of the last two hours on one time line
    /// (`alpinesync diag`), as a file on the Desktop, shown in the Finder.
    func saveDiagnosis() {
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "")
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        let file = desktop.appendingPathComponent("AlpineSync-Diagnose-\(stamp).txt")
        Task {
            do {
                _ = try await CLI.run(["diag", "--minutes", "120", "--out", file.path])
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } catch {
                lastError = "Diagnose nicht gesichert: \(error.localizedDescription)"
            }
        }
    }

    func openRoot() {
        guard let root = status?.root ?? config?.string("root") else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: Paths.expand(root)))
    }

    /// Symlink ~/.local/bin/alpinesync → the binary inside the app.
    func installCommandLineTool() -> String {
        guard let bin = Paths.binary else { return "alpinesync nicht gefunden" }
        let dir = Paths.home.appendingPathComponent(".local/bin")
        let link = dir.appendingPathComponent("alpinesync")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil
                || FileManager.default.fileExists(atPath: link.path) {
                try FileManager.default.removeItem(at: link)
            }
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: bin)
            return "Installiert: ~/.local/bin/alpinesync"
        } catch {
            return "Fehler: \(error.localizedDescription)"
        }
    }

    // MARK: notifications

    private func notifyConflicts(_ n: Int) {
        defer { lastConflicts = n }
        guard n > lastConflicts, UserDefaults.standard.object(forKey: "notifyConflicts") as? Bool ?? true else { return }
        let content = UNMutableNotificationContent()
        content.title = "Alpine Sync: Konflikt"
        content.body = (n == 1 ? "Eine Datei wurde auf beiden Macs geändert." : "\(n) Dateien wurden auf beiden Macs geändert.")
            + " Klicken zum Anzeigen und Lösen."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "conflicts", content: content, trigger: nil))
    }

    /// Once per unit and episode: a folder from the other Mac does not fit
    /// on this disk, so nothing of it arrives until space is freed.
    private func notifyNoSpace(_ units: [Status.Unit]) {
        let now = Set(units.filter { $0.noSpace != nil }.map(\.name))
        defer { reportedNoSpace = now }
        for u in units where !reportedNoSpace.contains(u.name) {
            guard let line = u.noSpaceLine else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Alpine Sync: Kein Speicherplatz"
            content.body = line
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "nospace-\(u.name)", content: content, trigger: nil))
        }
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
}

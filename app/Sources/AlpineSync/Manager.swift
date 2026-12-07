import AppKit
import SwiftUI

/// One item of the daemon's `browse` answer (state on both Macs).
struct SyncItem: Decodable, Hashable {
    var name: String
    var unit: String
    var path: String
    var kind: String
    var isUnit: Bool
    var size: Int64?
    var mtimeMs: Int64?
    var local: String
    var remote: String
    var state: String
    var paused: Bool
    var conflictId: Int64?
    /// The other Mac changed `.git/config` or a hook of this repository.
    struct GitNotice: Decodable, Hashable {
        var path: String
        var atMs: Int64
    }

    var gitNotice: GitNotice?

    var isSynced: Bool { state == "synced" }
}

struct BrowseResult: Decodable {
    var online: Bool
    var peer: String?
    /// Unit of the listed directory; `nil` for the sync root.
    var unit: String?
    /// The items carry the other Mac's state.
    var remote: Bool?
    var items: [SyncItem]
}

/// One file or folder as the file system lists it.
struct DiskEntry: Hashable, Sendable {
    var name: String
    var kind: String
    var size: Int64?
    var mtime: Date?
    /// A folder with `.git` inside: a sync unit of its own.
    var isRepo: Bool
    /// Folder with sub-folders (disclosure arrow in the tree).
    var hasFolders = false
}

/// Directory listings straight from disk: instant, independent of the daemon.
enum Disk {
    /// Never shown – the same names the scanner skips (crates/fs/src/exclude.rs).
    static let hidden: Set<String> = [
        ".alpinesync", ".macsync", ".DS_Store", "Icon\r", ".Spotlight-V100", ".Trashes", ".fseventsd",
        ".TemporaryItems", ".DocumentRevisions-V100",
    ]

    /// `nil` if the folder does not exist (here).
    static func list(_ dir: URL) -> [DiskEntry]? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else {
            return nil
        }
        return urls.compactMap { u in
            let name = u.lastPathComponent
            guard !hidden.contains(name), let v = try? u.resourceValues(forKeys: Set(keys)) else { return nil }
            let kind = v.isSymbolicLink == true ? "symlink" : (v.isDirectory == true ? "dir" : "file")
            return DiskEntry(name: name, kind: kind, size: kind == "file" ? v.fileSize.map(Int64.init) : nil,
                             mtime: v.contentModificationDate,
                             isRepo: kind == "dir" && FileManager.default.fileExists(atPath: u.appendingPathComponent(".git").path))
        }
    }

    /// Sub-folders for the tree, each with whether it has sub-folders itself.
    static func folders(_ dir: URL) -> [DiskEntry] {
        (list(dir) ?? []).filter { $0.kind == "dir" }.map { e in
            var e = e
            e.hasFolders = hasFolders(dir.appendingPathComponent(e.name))
            return e
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func hasFolders(_ dir: URL) -> Bool {
        guard let it = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsSubdirectoryDescendants]) else { return false }
        for case let u as URL in it where !hidden.contains(u.lastPathComponent) {
            if (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return true }
        }
        return false
    }

    /// Unit of a root-relative folder as the daemon would resolve it: the
    /// deepest repository on the way, else the top-level folder.
    static func unit(of path: String, root: URL) -> String? {
        let parts = path.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return nil }
        for n in stride(from: parts.count, to: 1, by: -1) {
            let p = parts.prefix(n).joined(separator: "/")
            if FileManager.default.fileExists(atPath: root.appendingPathComponent(p).appendingPathComponent(".git").path) {
                return p
            }
        }
        return parts[0]
    }
}

/// One row of the manager: the disk entry merged with the daemon's state.
struct ManagerRow: Identifiable, Hashable {
    var id: String { name }
    var name: String
    /// Relative to the sync root.
    var path: String
    var kind: String
    /// Exists on this Mac (from the file system, not the database).
    var onDisk: Bool
    var size: Int64?
    var mtime: Date?
    var isUnit: Bool
    /// Unit for sync actions (from the daemon, or derived from the folders).
    var unit: String
    /// The daemon's view; `nil`: not loaded (yet) or not known to the daemon.
    var item: SyncItem?

    var isDir: Bool { kind == "dir" }
    var paused: Bool { item?.paused ?? false }
}

@MainActor
final class ManagerModel: ObservableObject {
    enum Filter: String, CaseIterable { case all = "Alle", pending = "Nicht synchron" }

    /// How far the status of the current folder has arrived.
    enum Phase: Equatable {
        /// Nothing from the daemon yet.
        case loading
        /// This Mac's state (fast step); the other Mac's state follows.
        case local
        /// Complete; `remote`: with the other Mac's state.
        case done(remote: Bool)
        case noDaemon
        case failed
    }

    /// Root-relative folder shown (`""` = the sync root).
    @Published private(set) var path = ""
    @Published private(set) var rows: [ManagerRow] = []
    /// The disk listing of `path` has arrived.
    @Published private(set) var listed = false
    /// `path` exists on this Mac.
    @Published private(set) var exists = true
    @Published private(set) var phase: Phase = .loading
    @Published private(set) var online = false
    @Published private(set) var peerName = "anderer Mac"
    @Published var error: String?
    @Published var filter: Filter = .all
    @Published var search = ""
    @Published var selection = Set<ManagerRow.ID>()
    /// Folder tree on the left (root = the sync root), read from disk.
    let tree: TreeNode
    @Published var treeSelection: String? = ""

    let rootURL: URL
    private var disk: [DiskEntry]?
    /// Unit of `path` derived from the folders (until the daemon tells).
    private var diskUnit: String?
    private var status: BrowseResult?
    /// Bumped on navigation: late answers for another folder are dropped.
    private var generation = 0
    private var diskTask: Task<Void, Never>?
    private var statusTask: Task<Void, Never>?
    private var timer: Timer?
    private var openedAt = Date()
    private var reportedOpen = false

    init() {
        rootURL = URL(fileURLWithPath: Paths.expand(AppModel.shared.config?.string("root") ?? "~"))
        tree = TreeNode(title: rootURL.lastPathComponent, path: "", isUnit: false, root: rootURL)
    }

    var shown: [ManagerRow] {
        rows.filter { row in
            (filter == .all || isPending(row))
                && (search.isEmpty || row.name.localizedCaseInsensitiveContains(search))
        }
    }

    var selected: [ManagerRow] { rows.filter { selection.contains($0.id) } }

    /// The other Mac's state is loaded.
    var remoteKnown: Bool { phase == .done(remote: true) }
    var statusLoading: Bool { phase == .loading || phase == .local }
    var peerUnreachable: Bool { phase == .done(remote: false) }

    func isPending(_ row: ManagerRow) -> Bool {
        guard let i = row.item else { return !row.onDisk }
        return !row.onDisk || i.paused || i.conflictId != nil || (remoteKnown && !i.isSynced)
    }

    /// Breadcrumb: (title, path) from the root down to here.
    var crumbs: [(title: String, path: String)] {
        var out = [(rootURL.lastPathComponent, "")]
        var acc = ""
        for part in path.split(separator: "/") {
            acc = acc.isEmpty ? String(part) : acc + "/" + part
            out.append((String(part), acc))
        }
        return out
    }

    func url(_ path: String) -> URL { path.isEmpty ? rootURL : rootURL.appendingPathComponent(path) }

    func start(path: String?) {
        tree.expanded = true
        openedAt = Date()
        go(path ?? "")
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            Task { @MainActor in ManagerWindow.shared.model?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        diskTask?.cancel()
        statusTask?.cancel()
    }

    /// Opens a root-relative folder such as `Projekte/website/src`.
    func go(_ newPath: String) {
        let p = newPath.split(separator: "/").filter { $0 != "." && !$0.isEmpty }.joined(separator: "/")
        generation += 1
        diskTask?.cancel()
        statusTask?.cancel()
        diskTask = nil
        statusTask = nil
        path = p
        disk = nil
        diskUnit = nil
        status = nil
        listed = false
        exists = true
        phase = .loading
        error = nil
        selection = []
        rows = []
        treeSelection = p
        Task { await revealInTree() }
        refresh()
    }

    /// Re-reads disk and status; a step still running for this folder is not
    /// started twice.
    func refresh() {
        if diskTask == nil { diskTask = Task { await loadDisk() } }
        if statusTask == nil { statusTask = Task { await loadStatus() } }
    }

    private func loadDisk() async {
        let g = generation, p = path, dir = url(p), root = rootURL
        defer { if g == generation { diskTask = nil } }
        let (entries, unit) = await Task.detached { (Disk.list(dir), Disk.unit(of: p, root: root)) }.value
        guard g == generation else { return }
        disk = entries ?? []
        diskUnit = unit
        exists = entries != nil
        listed = true
        rebuild()
        if !reportedOpen, Env.value("SNAPSHOT") != nil {
            reportedOpen = true
            let ms = Int(Date().timeIntervalSince(openedAt) * 1000)
            FileHandle.standardError.write(Data("manager: list visible after \(ms) ms (\(rows.count) rows)\n".utf8))
        }
        if let node = tree.node(p), node.children != nil { await node.load() }
    }

    /// Status in two steps: this Mac (fast, no network), then the other Mac
    /// (only over an open connection; the daemon never waits for it).
    private func loadStatus() async {
        let g = generation, p = path
        defer { if g == generation { statusTask = nil } }
        var step = "local"
        do {
            if !remoteKnown {
                guard let r = try await Self.fetch(path: p, local: true, timeout: 5) else {
                    if g == generation { noDaemon() }
                    return
                }
                guard g == generation else { return }
                if phase == .loading || phase == .noDaemon || phase == .failed { apply(r, phase: .local) }
            }
            step = "remote"
            guard let r = try await Self.fetch(path: p, local: false, timeout: 20) else {
                if g == generation { noDaemon() }
                return
            }
            guard g == generation else { return }
            apply(r, phase: .done(remote: r.remote ?? r.online))
            error = nil
        } catch {
            guard g == generation, !(error is CancellationError) else { return }
            if step == "remote" {
                self.error = "Status des anderen Mac nicht geladen: " + error.localizedDescription
                if phase == .local { phase = .done(remote: false) }
            } else {
                self.error = error.localizedDescription
                if status == nil { phase = .failed }
            }
        }
    }

    private func noDaemon() {
        status = nil
        phase = .noDaemon
        error = nil
        rebuild()
    }

    private func apply(_ r: BrowseResult, phase: Phase) {
        status = r
        self.phase = phase
        online = r.online
        peerName = r.peer ?? "anderer Mac"
        rebuild()
    }

    /// One folder from the daemon; `nil` if the daemon does not run.
    static func fetch(path: String, local: Bool, timeout: Int) async throws -> BrowseResult? {
        let req: [String: Any] = ["cmd": "browse", "path": path, "local": local]
        guard let obj = try await Task.detached(operation: { try IPC.call(req, timeout: timeout) }).value else { return nil }
        let data = try JSONSerialization.data(withJSONObject: obj)
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return try d.decode(BrowseResult.self, from: data)
    }

    /// Merges the disk listing with the daemon's items (by name). Items the
    /// daemon knows but the disk does not (only on the other Mac, deleted)
    /// are appended.
    private func rebuild() {
        guard let disk else { return }
        var byName = [String: SyncItem]()
        for i in status?.items ?? [] where byName[i.name] == nil && !Disk.hidden.contains(i.name) { byName[i.name] = i }
        let dirUnit = status?.unit ?? diskUnit
        let join = { (name: String) in self.path.isEmpty ? name : self.path + "/" + name }
        var out: [ManagerRow] = []
        for e in disk {
            let item = byName.removeValue(forKey: e.name)
            let isUnit = item?.isUnit ?? (e.kind == "dir" && (path.isEmpty || e.isRepo))
            let unit = item?.unit ?? (isUnit ? join(e.name) : (dirUnit ?? "."))
            out.append(ManagerRow(name: e.name, path: join(e.name), kind: e.kind, onDisk: true, size: e.size,
                                  mtime: e.mtime, isUnit: isUnit, unit: unit, item: item))
        }
        for i in byName.values {
            out.append(ManagerRow(name: i.name, path: join(i.name), kind: i.kind, onDisk: false, size: i.size,
                                  mtime: i.mtimeMs.map { Date(timeIntervalSince1970: Double($0) / 1000) },
                                  isUnit: i.isUnit, unit: i.unit, item: i))
        }
        out.sort { a, b in
            a.isDir != b.isDir ? a.isDir : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        if out != rows { rows = out }
        let ids = Set(out.map(\.id))
        if !selection.isSubset(of: ids) { selection.formIntersection(ids) }
        tree.node(path)?.setStates(from: out, known: remoteKnown)
    }

    /// Expands the tree down to the current folder (loading as needed).
    func revealInTree() async {
        var node = tree
        for c in crumbs.dropFirst() {
            if node.children == nil { await node.load() }
            node.expanded = true
            guard let next = node.children?.first(where: { $0.id == c.path }) else { return }
            node = next
        }
    }

    func open(_ row: ManagerRow) {
        if row.isDir {
            go(row.path)
        } else if row.onDisk {
            NSWorkspace.shared.open(url(row.path))
        }
    }

    func openSelection() {
        let sel = selected
        if sel.count == 1, let r = sel.first { open(r) } else { sel.filter { !$0.isDir && $0.onDisk }.forEach(open) }
    }

    func up() {
        guard crumbs.count > 1 else { return }
        go(crumbs[crumbs.count - 2].path)
    }

    // MARK: actions

    func syncNow(_ rows: [ManagerRow]) {
        var units = Array(Set(rows.map(\.unit)))
        if units.isEmpty, let u = status?.unit ?? diskUnit { units = [u] }
        send(["cmd": "rescan"]) { [weak self] in
            self?.send(["cmd": "sync", "units": units, "dry_run": false])
        }
    }

    /// Synchronise these next, ahead of everything else (both directions).
    func putFirst(_ rows: [ManagerRow]) {
        for r in rows {
            send(["cmd": "prioritize", "path": r.path])
        }
    }

    /// `here`: this Mac's state of the rows replaces the other Mac's;
    /// otherwise the other Mac's state replaces this one. Asks first; the
    /// replaced versions stay in the Alpine Sync trash of the Mac that changes.
    func overwrite(_ rows: [ManagerRow], here: Bool) {
        guard !rows.isEmpty else { return }
        let names = rows.count == 1 ? "„\(rows[0].name)“" : "\(rows.count) Einträge"
        let alert = NSAlert()
        if here {
            alert.messageText = "\(names) auf \(peerName) überschreiben?"
            alert.informativeText = "Der Stand dieses Macs gilt: Abweichende Dateien auf \(peerName) werden ersetzt, Dateien, die es nur dort gibt, entfernt. Die bisherigen Fassungen bleiben bis zu \(Paths.trashKeepText) im Alpine-Sync-Papierkorb auf \(peerName). Offene Konflikte darin werden zugunsten dieses Macs gelöst."
            alert.addButton(withTitle: "Auf \(peerName) überschreiben")
        } else {
            alert.messageText = "\(names) von \(peerName) übernehmen?"
            alert.informativeText = "Der Stand von \(peerName) gilt: Abweichende Dateien auf diesem Mac werden ersetzt, Dateien, die es nur hier gibt, entfernt. Die bisherigen Fassungen bleiben bis zu \(Paths.trashKeepText) im Alpine-Sync-Papierkorb auf diesem Mac. Offene Konflikte darin werden zugunsten von \(peerName) gelöst."
            alert.addButton(withTitle: "Von \(peerName) übernehmen")
        }
        alert.addButton(withTitle: "Abbrechen")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        for r in rows {
            send(["cmd": "win", "path": r.path, "here": here])
        }
    }

    func dismissGitNotice(_ row: ManagerRow) {
        send(["cmd": "dismiss-git-notice", "unit": row.unit])
    }

    func setPaused(_ row: ManagerRow, _ paused: Bool) {
        send(["cmd": paused ? "pause" : "resume", "unit": row.unit])
    }

    func resolve(_ row: ManagerRow, keep choice: String) {
        guard let id = row.item?.conflictId else { return }
        send(["cmd": "resolve", "id": id, "choice": choice])
    }

    func reveal(_ rows: [ManagerRow]) {
        let urls = rows.filter(\.onDisk).map { url($0.path) }
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    func copyPath(_ rows: [ManagerRow]) {
        let paths = (rows.isEmpty ? [url(path)] : rows.map { url($0.path) }).map(\.path)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    func trash(_ rows: [ManagerRow]) {
        let targets = rows.filter(\.onDisk)
        guard !targets.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = targets.count == 1
            ? "„\(targets[0].name)“ in den Papierkorb legen?"
            : "\(targets.count) Objekte in den Papierkorb legen?"
        alert.informativeText = "Sie werden auch auf \(peerName) gelöscht. Dort landen sie im Alpine-Sync-Papierkorb (bis zu \(Paths.trashKeepText) wiederherstellbar)."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "In den Papierkorb")
        alert.addButton(withTitle: "Abbrechen")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        NSWorkspace.shared.recycle(targets.map { url($0.path) }) { [weak self] _, err in
            Task { @MainActor in
                if let err { self?.error = err.localizedDescription }
                self?.send(["cmd": "rescan"])
            }
        }
    }

    private func send(_ req: [String: Any], then: (() -> Void)? = nil) {
        Task {
            do {
                let running = try await Task.detached(operation: { try IPC.call(req, timeout: 3600) != nil || IPC.isListening() }).value
                error = running ? nil : "Die Synchronisation läuft nicht – „Synchronisation starten“ im Menü."
            } catch {
                self.error = error.localizedDescription
            }
            then?()
            refresh()
        }
    }
}

// MARK: - folder tree

/// A folder in the tree on the left; sub-folders are read from disk when
/// expanded, the status dots come from the listing of the folder.
@MainActor
final class TreeNode: ObservableObject, Identifiable {
    /// Root-relative path.
    let id: String
    @Published var title: String
    @Published var isUnit: Bool
    @Published var hasFolders = true
    @Published var state = "synced"
    @Published var paused = false
    /// `nil` = not loaded yet.
    @Published private(set) var children: [TreeNode]?
    @Published var expanded = false {
        didSet { if expanded && children == nil { Task { await load() } } }
    }
    let root: URL

    init(title: String, path: String, isUnit: Bool, root: URL) {
        self.id = path
        self.title = title
        self.isUnit = isUnit
        self.root = root
    }

    func load() async {
        let dir = id.isEmpty ? root : root.appendingPathComponent(id)
        let folders = await Task.detached { Disk.folders(dir) }.value
        let old = Dictionary(uniqueKeysWithValues: (children ?? []).map { ($0.id, $0) })
        let next = folders.map { f -> TreeNode in
            let p = id.isEmpty ? f.name : id + "/" + f.name
            let n = old[p] ?? TreeNode(title: f.name, path: p, isUnit: id.isEmpty || f.isRepo, root: root)
            n.hasFolders = f.hasFolders
            return n
        }
        if next.map(\.id) != children?.map(\.id) { children = next }
        hasFolders = !next.isEmpty
    }

    /// Status dots of the sub-folders from the rows of this folder.
    func setStates(from rows: [ManagerRow], known: Bool) {
        let byName = Dictionary(rows.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        for c in children ?? [] {
            guard let i = byName[c.title]?.item else { continue }
            let s = i.conflictId != nil ? "conflict" : (known ? i.state : "synced")
            if c.state != s { c.state = s }
            if c.paused != i.paused { c.paused = i.paused }
            if c.isUnit != i.isUnit { c.isUnit = i.isUnit }
        }
    }

    func node(_ id: String) -> TreeNode? {
        if self.id == id { return self }
        guard id.hasPrefix(self.id) else { return nil }
        for c in children ?? [] { if let n = c.node(id) { return n } }
        return nil
    }
}


// MARK: - folder tree

private struct FolderTree: View {
    @ObservedObject var model: ManagerModel

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader("Sync-Ordner")
            List(selection: Binding(
                get: { model.treeSelection },
                set: { id in
                    guard let id, id != model.treeSelection else { return }
                    model.go(id)
                })) {
                TreeRow(node: model.tree)
            }
            .listStyle(.sidebar)
            .environment(\.defaultMinListRowHeight, 26)
            .paneBackground(Theme.bgSidebar)
        }
        .background(Theme.bgSidebar)
    }
}

private struct TreeRow: View {
    @ObservedObject var node: TreeNode

    var body: some View {
        if !node.hasFolders || node.children?.isEmpty == true {
            label
        } else {
            DisclosureGroup(isExpanded: $node.expanded) {
                ForEach(node.children ?? []) { TreeRow(node: $0) }
            } label: {
                label
            }
        }
    }

    private var label: some View {
        HStack(spacing: 8) {
            Glyph(node.id.isEmpty ? .hardDrive : .folder).foregroundStyle(node.id.isEmpty ? Theme.text2 : Theme.folder)
            Text(node.title).lineLimit(1).foregroundStyle(Theme.text)
            Spacer(minLength: 4)
            if node.paused {
                Glyph(.circlePause, size: 12).foregroundStyle(Theme.warn)
            } else if node.state != "synced" {
                Circle().fill(dot).frame(width: 6, height: 6).help(node.state)
            }
        }
        .font(Theme.font)
        .tag(node.id)
    }

    private var dot: Color {
        switch node.state {
        case "conflict": return Theme.danger
        case "delete-on-peer", "delete-here": return Theme.warn
        case "unknown": return Theme.text3
        default: return Theme.accent
        }
    }
}

/// Draggable vertical divider that sets the width of the view on its left.
struct SplitDivider: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    @State private var start: Double?

    var body: some View {
        Rectangle()
            .fill(Theme.border)
            .frame(width: 1)
            .padding(.horizontal, 3) // wider grab area
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { g in
                        let base = start ?? width
                        start = base
                        width = min(range.upperBound, max(range.lowerBound, base + g.translation.width))
                    }
                    .onEnded { _ in start = nil }
            )
            .padding(.horizontal, -3)
    }
}

// MARK: - view

extension ManagerModel {
    /// Entries and how far their state is known – for the status bar.
    var footerText: String {
        guard listed else { return "Ordner wird gelesen …" }
        let n = rows.count
        var s = n == 1 ? "1 Eintrag" : "\(n) Einträge"
        switch phase {
        case .loading, .local: s += " · Status wird geladen …"
        case .noDaemon: s += " · Synchronisation läuft nicht"
        case .failed: s += " · Status nicht verfügbar"
        case .done(remote: false): s += " · Status des anderen Mac unbekannt"
        case .done(remote: true):
            let pending = rows.filter { r in r.item.map { !$0.isSynced } ?? !r.onDisk }.count
            s += pending > 0 ? " · \(pending) nicht synchron" : " · alles synchron"
        }
        return s
    }
}

struct ManagerView: View {
    @ObservedObject var model: ManagerModel
    @ObservedObject var app = AppModel.shared
    @AppStorage("managerShowTree") private var showTree = true
    /// About a fifth of the default window, like the Finder sidebar.
    @AppStorage("managerTreeWidth") private var treeWidth = 240.0

    var body: some View {
        HStack(spacing: 0) {
            if showTree {
                FolderTree(model: model)
                    .frame(width: treeWidth)
                SplitDivider(width: $treeWidth, range: 160...460)
            }
            VStack(spacing: 0) {
                TabStrip(tabs: [.init(id: "folder", icon: model.path.isEmpty ? .hardDrive : .folderOpen,
                                      title: model.crumbs.last?.title ?? "")],
                         active: "folder")
                toolbar
                hints
                table
            }
            .frame(minWidth: 560)
            .background(Theme.bgPane)
        }
    }

    /// Navigation like in Alpine Finder: sidebar, up, path; on the right the
    /// filter and the actions for the selection.
    private var toolbar: some View {
        let sel = model.selected
        return HStack(spacing: 2) {
            Button { withAnimation { showTree.toggle() } } label: { Glyph(.panelLeft) }
                .buttonStyle(IconButtonStyle(on: showTree))
                .help(showTree ? "Verzeichnisbaum ausblenden (⌃⌘S)" : "Verzeichnisbaum einblenden (⌃⌘S)")
                .keyboardShortcut("s", modifiers: [.command, .control])
            Button { model.up() } label: { Glyph(.arrowUp) }
                .buttonStyle(.icon)
                .disabled(model.crumbs.count < 2)
                .help("Übergeordneter Ordner (⌘↑)")
                .keyboardShortcut(.upArrow, modifiers: .command)
            // ⌘↓ opens the selection, like in the Finder.
            Button("") { model.openSelection() }
                .keyboardShortcut(.downArrow, modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0)
            HStack(spacing: 2) {
                ForEach(Array(model.crumbs.enumerated()), id: \.offset) { i, c in
                    if i > 0 { Glyph(.chevronRight, size: 12).foregroundStyle(Theme.text3) }
                    Button(c.title) { model.go(c.path) }
                        .buttonStyle(.plain)
                        .foregroundStyle(i == model.crumbs.count - 1 ? Theme.text : Theme.text2)
                        .fontWeight(i == model.crumbs.count - 1 ? .medium : .regular)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 4)
                }
            }
            .padding(.leading, 4)
            Spacer(minLength: 8)
            if let n = app.status?.conflicts, n > 0 {
                Button { Workbench.shared.open(.conflicts) } label: {
                    Label(n == 1 ? "1 Konflikt" : "\(n) Konflikte", icon: .triangleAlert).foregroundStyle(Theme.danger)
                }
                .buttonStyle(.icon)
                .help("Alle Konflikte anzeigen und lösen (⌘K)")
            }
            Segmented(selection: $model.filter, options: ManagerModel.Filter.allCases.map { ($0, $0.rawValue) })
                .padding(.horizontal, 4)
            if sel.count == 1, let r = sel.first, r.isUnit {
                Button { model.setPaused(r, !r.paused) } label: { Glyph(r.paused ? .play : .pause) }
                    .buttonStyle(.icon)
                    .help(r.paused ? "„\(r.name)“ fortsetzen" : "„\(r.name)“ pausieren")
            }
            Button { model.reveal(sel) } label: { Glyph(.externalLink) }
                .buttonStyle(.icon)
                .disabled(!sel.contains(where: \.onDisk))
                .help("Im Finder zeigen")
            Button { model.syncNow(sel.isEmpty ? model.rows : sel) } label: { Glyph(.folderSync) }
                .buttonStyle(.icon)
                .keyboardShortcut("s", modifiers: [.command])
                .help(sel.isEmpty ? "Diesen Ordner jetzt synchronisieren (⌘S)" : "Auswahl jetzt synchronisieren (⌘S)")
            Button { model.refresh() } label: { Glyph(.rotateCw) }
                .buttonStyle(.icon)
                .help("Neu laden")
        }
        .padding(.horizontal, 8)
        .frame(height: 38)
        .background(Theme.bgPane)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// Slim notes above the list; they never replace it.
    @ViewBuilder
    private var hints: some View {
        if let e = model.error {
            HintBar(text: e, icon: .triangleAlert, color: Theme.warn)
        }
        if model.phase == .noDaemon {
            HintBar(text: "Synchronisation läuft nicht – Dateien ohne Status", icon: .circleStop, color: Theme.text3,
                    action: ("Synchronisation starten", {
                        app.startSync()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.refresh() }
                    }))
        } else if app.status?.network?.hidden == true {
            // Hidden in an unknown network: the peer can't reach this Mac,
            // so say why and offer the fix right here.
            HintBar(text: "Unbekanntes Netz – Alpine Sync ist hier unsichtbar, die Macs finden sich nicht. Vertraust du diesem Netz?",
                    icon: .shieldAlert, color: Theme.warn,
                    action: ("Diesem Netz vertrauen", {
                        app.trustNetwork()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { model.refresh() }
                    }))
        } else if app.status?.paused == true {
            // Paused: this Mac neither captures nor asks the other one, so
            // "not reachable" would point to the wrong cause.
            HintBar(text: "Synchronisation pausiert – Änderungen dieses Mac gehen nicht hinaus, \(model.peerName) wird nicht abgefragt",
                    icon: .circlePause, color: Theme.warn,
                    action: ("Fortsetzen", {
                        app.resume()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.refresh() }
                    }))
        } else if model.peerUnreachable {
            HintBar(text: "\(model.peerName) nicht erreichbar – Status des anderen Mac unbekannt",
                    icon: .wifiOff, color: Theme.warn)
        }
    }

    private var table: some View {
        Table(model.shown, selection: $model.selection) {
            TableColumn("Name") { row in
                HStack(spacing: 8) {
                    Glyph(icon(row)).foregroundStyle(row.isDir ? Theme.folder : Theme.text3)
                    Text(row.name).lineLimit(1).foregroundStyle(Theme.text)
                }
                .opacity(row.onDisk ? 1 : 0.5)
                .help(row.onDisk ? row.path : "Nicht auf diesem Mac")
            }
            .width(min: 160, ideal: 240)
            TableColumn("Dieser Mac") { row in
                if row.onDisk {
                    let newer = model.remoteKnown && (row.item?.state == "to-peer" || row.item?.state == "delete-on-peer")
                    PresenceCell(presence: "present", newer: newer)
                } else {
                    PresenceCell(presence: row.item?.local == "deleted" || row.item?.local == "present" ? "deleted" : "missing",
                                 newer: model.remoteKnown && row.item?.state == "delete-on-peer")
                }
            }
            .width(min: 90, ideal: 110)
            TableColumn(model.peerName) { row in remoteCell(row) }
                .width(min: 90, ideal: 130)
            TableColumn("Status") { row in
                StateCell(row: row, phase: model.phase, peer: model.peerName, first: isFirst(row))
            }
            .width(min: 150, ideal: 190)
            TableColumn("Größe") { row in
                Text(row.size.map { Activity.bytes($0) } ?? "–").foregroundStyle(Theme.text3).monospacedDigit()
            }
            .width(min: 60, ideal: 80)
            TableColumn("Geändert") { row in
                Text(row.mtime.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "–")
                    .foregroundStyle(Theme.text3)
            }
            .width(min: 110, ideal: 140)
        }
        .themedTable(key: model.peerName)
        .contextMenu(forSelectionType: ManagerRow.ID.self) { ids in
            menu(for: model.rows.filter { ids.contains($0.id) })
        } primaryAction: { ids in
            let rows = model.rows.filter { ids.contains($0.id) }
            if rows.count == 1, let r = rows.first { model.open(r) } else { rows.filter { !$0.isDir }.forEach(model.open) }
        }
        .onKeyPress(.return) {
            model.openSelection()
            return .handled
        }
        .overlay {
            if model.listed, model.shown.isEmpty {
                VStack(spacing: 8) {
                    if !model.search.isEmpty {
                        Empty(icon: .search, text: "Keine Treffer")
                    } else if model.filter == .pending {
                        if model.remoteKnown {
                            Empty(icon: .circleCheck, text: "Hier ist alles synchron", color: Theme.ok)
                        } else {
                            Empty(icon: .circleDashed, text: "Keine bekannten Abweichungen")
                        }
                    } else if !model.exists {
                        Empty(icon: .folder, text: "Ordner nicht auf diesem Mac")
                    } else {
                        Empty(icon: .folderOpen, text: "Leer")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func remoteCell(_ row: ManagerRow) -> some View {
        switch model.phase {
        case .loading, .local:
            Text("…").foregroundStyle(Theme.text3).help("Status wird geladen …")
        case .noDaemon, .failed:
            Text("–").foregroundStyle(Theme.text3)
        case .done(remote: false):
            PresenceCell(presence: "unknown", newer: false)
        case .done(remote: true):
            if let i = row.item {
                PresenceCell(presence: i.remote, newer: i.state == "from-peer" || i.state == "delete-here")
            } else {
                Text("–").foregroundStyle(Theme.text3)
            }
        }
    }

    /// Put first by the user and not synchronised yet: the chosen path, a
    /// queued unit, or a folder holding one.
    private func isFirst(_ row: ManagerRow) -> Bool {
        guard let q = app.status?.priority, !q.isEmpty else { return false }
        return q.contains { $0.path == row.path || $0.unit == row.path || $0.unit.hasPrefix(row.path + "/") }
    }

    @ViewBuilder
    private func menu(for rows: [ManagerRow]) -> some View {
        if rows.count == 1, let r = rows.first {
            if r.isDir || r.onDisk { Button("Öffnen") { model.open(r) } }
        }
        if !rows.isEmpty {
            Button("Im Finder zeigen") { model.reveal(rows) }.disabled(!rows.contains(where: \.onDisk))
            Button("Pfad kopieren") { model.copyPath(rows) }
            Divider()
        }
        if rows.count == 1, let r = rows.first {
            if let id = r.item?.conflictId {
                Button("Konflikt ansehen …") { ConflictsWindow.shared.show(select: id) }
                Menu("Konflikt lösen") {
                    Button("Meine Version behalten") { model.resolve(r, keep: "local") }
                    Button("Version von \(model.peerName) übernehmen") { model.resolve(r, keep: "remote") }
                    Button("Beide behalten") { model.resolve(r, keep: "both") }
                }
            }
            if r.isUnit {
                Button(r.paused ? "Fortsetzen" : "Pausieren") { model.setPaused(r, !r.paused) }
            }
            if r.item?.gitNotice != nil {
                Button("Git-Hinweis ausblenden") { model.dismissGitNotice(r) }
            }
        }
        if !rows.isEmpty {
            Divider()
            Button("Diesen Stand auf \(model.peerName) übertragen …") { model.overwrite(rows, here: true) }
                .help("Dieser Mac gilt: \(model.peerName) übernimmt genau diesen Stand (bisherige Fassungen dort in den Alpine-Sync-Papierkorb)")
            Button("Stand von \(model.peerName) übernehmen …") { model.overwrite(rows, here: false) }
                .help("\(model.peerName) gilt: dieser Mac übernimmt genau dessen Stand (bisherige Fassungen hier in den Alpine-Sync-Papierkorb)")
            Divider()
        }
        if !rows.isEmpty {
            Button("Jetzt synchronisieren") { model.syncNow(rows) }
            Button("Als Nächstes synchronisieren") { model.putFirst(rows) }
                .help("Kommt direkt nach dem Ordner, der gerade übertragen wird – auf beiden Macs")
            Divider()
            Button("In den Papierkorb …", role: .destructive) { model.trash(rows) }
                .disabled(!rows.contains(where: \.onDisk))
        }
    }

    private func icon(_ row: ManagerRow) -> Lucide {
        switch row.kind {
        case "dir": return row.isUnit && !row.path.contains("/") ? .folder : (row.isUnit ? .folderGit2 : .folder)
        case "symlink": return .fileSymlink
        default: return .file
        }
    }
}

/// Placeholder in an empty list: a large quiet icon and one line.
struct Empty: View {
    let icon: Lucide
    let text: String
    var color: Color = Theme.text3

    var body: some View {
        VStack(spacing: 8) {
            Glyph(icon, size: 28, stroke: 1.5).foregroundStyle(color.opacity(0.8))
            Text(text).foregroundStyle(color == Theme.text3 ? Theme.text2 : color)
        }
    }
}

private struct PresenceCell: View {
    let presence: String
    /// This side holds the newer state (version or deletion).
    let newer: Bool

    var body: some View {
        switch presence {
        case "present":
            Label(newer ? "neuer" : "vorhanden", icon: newer ? .circleDot : .check)
                .foregroundStyle(newer ? Theme.accent : Theme.ok)
        case "deleted":
            Label("gelöscht", icon: .trash2).foregroundStyle(newer ? Theme.accent : Theme.text3)
        case "missing":
            Label("fehlt", icon: .minus).foregroundStyle(Theme.text3)
        default:
            Label("unbekannt", icon: .circleQuestionMark).foregroundStyle(Theme.text3)
        }
    }
}

private struct StateCell: View {
    let row: ManagerRow
    let phase: ManagerModel.Phase
    let peer: String
    var first = false

    var body: some View {
        if let d = describe() {
            HStack(spacing: 6) {
                if first {
                    Glyph(.arrowUpToLine).foregroundStyle(Theme.accent)
                        .help("Vorgezogen: wird als Nächstes synchronisiert")
                }
                Label(d.text, icon: d.icon).foregroundStyle(d.color).lineLimit(1)
                    .help(longText ?? d.text)
                if let n = row.item?.gitNotice {
                    Glyph(.shieldAlert).foregroundStyle(Theme.warn)
                        .help(gitNoticeText(n))
                }
            }
        } else if phase == .loading || phase == .local {
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text("Status wird geladen …").foregroundStyle(Theme.text3).lineLimit(1)
            }
        } else {
            Text("–").foregroundStyle(Theme.text3).help(phase == .noDaemon ? "Synchronisation läuft nicht" : "Kein Status")
        }
    }

    private func gitNoticeText(_ n: SyncItem.GitNotice) -> String {
        let when = Date(timeIntervalSince1970: Double(n.atMs) / 1000).formatted(date: .abbreviated, time: .shortened)
        let what = n.path == ".git/config" ? "die Git-Konfiguration (.git/config)" : "den Git-Hook \(n.path)"
        return "\(peer) hat \(what) dieses Repositorys geändert (\(when)). Alpine Sync führt daraus nichts aus; Git selbst schon – prüfe die Änderung, wenn du sie nicht erwartet hast."
    }

    /// Spelled out with the name of the other Mac (tooltip).
    private var longText: String? {
        guard let i = row.item else { return "Neu oder von der Synchronisation ausgeschlossen" }
        switch i.state {
        case "to-peer": return "Diese Version wird an \(peer) gesendet"
        case "from-peer": return "Die neuere Version wird von \(peer) geholt"
        case "delete-on-peer": return "Hier gelöscht – wird auch auf \(peer) gelöscht"
        case "delete-here": return "Auf \(peer) gelöscht – wird auch hier gelöscht"
        case "old-commit": return "Hier ist ein älterer Commit ausgecheckt. Er wird nicht verteilt, bis wieder ein Branch ausgecheckt ist."
        default: return nil
        }
    }

    /// `nil`: nothing known (yet).
    private func describe() -> (text: String, icon: Lucide, color: Color)? {
        let known = phase == .done(remote: true)
        guard let i = row.item else {
            // Not in the daemon's database: new since the last scan, or excluded.
            switch phase {
            case .local, .done: return ("Noch nicht erfasst", .circleDashed, Theme.text3)
            default: return nil
            }
        }
        if i.conflictId != nil || i.state == "conflict" { return ("Konflikt", .triangleAlert, Theme.danger) }
        if i.paused && !(known && i.isSynced) { return ("Pausiert", .circlePause, Theme.warn) }
        if !known {
            guard case .done = phase else { return nil }
            if !row.onDisk { return ("Hier gelöscht", .trash2, Theme.text3) }
            return ("Status unbekannt", .circleQuestionMark, Theme.text3)
        }
        switch i.state {
        case "synced": return ("Synchron", .circleCheck, Theme.ok)
        case "to-peer": return ("Wird gesendet", .circleArrowRight, Theme.accent)
        case "from-peer" where !row.onDisk: return ("Nur auf \(peer)", .circleArrowLeft, Theme.accent)
        case "from-peer": return ("Wird geholt", .circleArrowLeft, Theme.accent)
        case "delete-on-peer": return ("Wird dort gelöscht", .trash2, Theme.warn)
        case "delete-here": return ("Wird hier gelöscht", .trash2, Theme.warn)
        case "differs": return ("Änderungen", .refreshCw, Theme.accent)
        case "old-commit": return ("Alter Stand ausgecheckt", .history, Theme.warn)
        default: return ("Unbekannt", .circleQuestionMark, Theme.text3)
        }
    }
}

/// Holder of the manager's model; the view lives in the main window.
@MainActor
final class ManagerWindow: NSObject, ObservableObject {
    static let shared = ManagerWindow()
    @Published private(set) var model: ManagerModel?

    func show(path: String? = nil) {
        if let m = model {
            if let path { m.go(path) }
            Workbench.shared.show(.files)
            return
        }
        let m = ManagerModel()
        model = m
        m.start(path: path)
        Workbench.shared.show(.files)
        // Documentation screenshots: ALPINESYNC_SNAPSHOT=/path.png renders the
        // window once the listing has loaded (after ALPINESYNC_SNAPSHOT_DELAY
        // seconds, default 4).
        let env = ProcessInfo.processInfo.environment
        if let path = env["ALPINESYNC_SNAPSHOT"] {
            Workbench.shared.snapshot(to: path, after: env["ALPINESYNC_SNAPSHOT_DELAY"].flatMap(Double.init) ?? 4)
        }
    }

    /// The main window closes: stop polling.
    func close() {
        model?.stop()
        model = nil
    }

    /// Renders a view hierarchy (incl. title bar) at 2x via its layers.
    static func snapshot(_ view: NSView, to url: URL) {
        let scale: CGFloat = 2
        let size = view.bounds.size
        view.wantsLayer = true
        guard let layer = view.layer,
              let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        layer.render(in: ctx)
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

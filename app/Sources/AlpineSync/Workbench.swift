import AppKit
import SwiftUI

/// The views of the main window, one per button of the activity bar.
enum WorkbenchSection: String, CaseIterable {
    case files, conflicts, reconcile, settings

    var title: String {
        switch self {
        case .files: return "Synchronisations-Manager"
        case .conflicts: return "Konflikte"
        case .reconcile: return "Ordnerabgleich"
        case .settings: return "Einstellungen"
        }
    }

    var icon: Lucide {
        switch self {
        case .files: return .files
        case .conflicts: return .triangleAlert
        case .reconcile: return .gitCompareArrows
        case .settings: return .settings
        }
    }

    var key: KeyEquivalent {
        switch self {
        case .files: return "m"
        case .conflicts: return "k"
        case .reconcile: return "o"
        case .settings: return ","
        }
    }

    var shortcut: String {
        switch self {
        case .files: return "⌘M"
        case .conflicts: return "⌘K"
        case .reconcile: return "⌘O"
        case .settings: return "⌘,"
        }
    }
}

/// The main window, built like Alpine Finder and VS Code: title bar with
/// search, activity bar on the left, the chosen view, coloured status bar.
/// Manager, conflicts, folder reconcile and settings share it; each keeps
/// its model in its own holder (`ManagerWindow` …), created on first use and
/// released when the window closes.
@MainActor
final class Workbench: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = Workbench()
    @Published var section: WorkbenchSection = .files
    private(set) var window: NSWindow?

    func show(_ s: WorkbenchSection) {
        section = s
        let new = window == nil
        if new { create() }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Not the search field: the cursor would sit there from the start.
        if new { DispatchQueue.main.async { self.window?.makeFirstResponder(nil) } }
    }

    /// Opens a view and starts its model if needed.
    func open(_ s: WorkbenchSection) {
        switch s {
        case .files: ManagerWindow.shared.show()
        case .conflicts: ConflictsWindow.shared.show()
        case .reconcile: ReconcileWindow.shared.show()
        case .settings: show(.settings)
        }
    }

    private func create() {
        let host = NSHostingController(rootView: WorkbenchView(bench: self).environmentObject(AppModel.shared).tint(Brand.accent))
        host.sizingOptions = [.minSize]
        let w = NSWindow(contentViewController: host)
        w.title = Paths.windowTitle("Alpine Sync")
        w.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        Chrome.apply(w)
        w.setContentSize(NSSize(width: 1200, height: 720))
        w.isReleasedWhenClosed = false
        w.delegate = self
        if Env.value("SNAPSHOT") == nil { w.setFrameAutosaveName("AlpineSyncWorkbench") }
        w.center()
        window = w
    }

    func windowWillClose(_ notification: Notification) {
        ManagerWindow.shared.close()
        ConflictsWindow.shared.close()
        ReconcileWindow.shared.close()
        window = nil
    }

    /// Screenshot of the window (title bar included) after `delay` seconds,
    /// for the documentation (ALPINESYNC_SNAPSHOT).
    func snapshot(to path: String, after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let w = self?.window, let frame = w.contentView?.superview else { return }
            ManagerWindow.snapshot(frame, to: URL(fileURLWithPath: path))
        }
    }
}

struct WorkbenchView: View {
    @ObservedObject var bench: Workbench
    @ObservedObject var app = AppModel.shared
    @ObservedObject var manager = ManagerWindow.shared
    @ObservedObject var conflicts = ConflictsWindow.shared
    @ObservedObject var reconcile = ReconcileWindow.shared

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            HStack(spacing: 0) {
                ActivityBar(bench: bench, conflicts: app.status?.conflicts ?? 0)
                Hairline(vertical: true)
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            WorkbenchStatusBar(bench: bench, app: app, manager: manager.model, conflicts: conflicts.model)
        }
        .font(Theme.font)
        .foregroundStyle(Theme.text)
        .background(Theme.bgPane)
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 940, minHeight: 520)
    }

    @ViewBuilder
    private var content: some View {
        switch bench.section {
        case .files:
            if let m = manager.model { ManagerView(model: m) } else { Starting() }
        case .conflicts:
            if let m = conflicts.model { ConflictsView(model: m) } else { Starting() }
        case .reconcile:
            if let m = reconcile.model { ReconcileView(model: m) } else { Starting() }
        case .settings:
            SettingsView()
        }
    }

    private var titleBar: some View {
        TitleBar {
            TitleBrand(subtitle: bench.section.title)
        } center: {
            search.frame(width: 360)
        } trailing: {
            SyncControls(app: app)
        }
    }

    @ViewBuilder
    private var search: some View {
        switch bench.section {
        case .files:
            if let m = manager.model { ManagerSearch(model: m) }
        case .conflicts:
            if let m = conflicts.model { ConflictsSearch(model: m) }
        default:
            EmptyView()
        }
    }

    private struct Starting: View {
        var body: some View {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct ManagerSearch: View {
    @ObservedObject var model: ManagerModel
    var body: some View { SearchField(placeholder: "In diesem Ordner suchen …", text: $model.search) }
}

private struct ConflictsSearch: View {
    @ObservedObject var model: ConflictsModel
    var body: some View { SearchField(placeholder: "Konflikte suchen …", text: $model.search) }
}

/// Pause, resume, sync now: the same in every view.
private struct SyncControls: View {
    @ObservedObject var app: AppModel

    var body: some View {
        HStack(spacing: 2) {
            switch app.state {
            case .notConfigured:
                Button("Einrichten …") { SetupWindow.shared.show() }.buttonStyle(.appPrimary).controlSize(.small)
            case .stopped:
                Button { app.startSync() } label: { Label("Starten", icon: .play) }
                    .buttonStyle(.icon).help("Synchronisation starten")
            case .paused:
                Button { app.resume() } label: { Glyph(.play) }
                    .buttonStyle(IconButtonStyle(on: true)).help("Fortsetzen")
            default:
                Button { app.syncNow() } label: { Glyph(.refreshCw) }
                    .buttonStyle(.icon).help("Jetzt synchronisieren")
                Button { app.pause() } label: { Glyph(.pause) }
                    .buttonStyle(.icon).help("Pausieren")
            }
        }
    }
}

/// The narrow bar on the left: one button per view, the open one marked
/// with the accent line at the edge; settings at the bottom.
private struct ActivityBar: View {
    @ObservedObject var bench: Workbench
    let conflicts: Int

    var body: some View {
        VStack(spacing: 2) {
            item(.files)
            item(.conflicts, badge: conflicts)
            item(.reconcile)
            Spacer()
            item(.settings)
        }
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(width: 44)
        .background(Theme.bg)
    }

    private func item(_ s: WorkbenchSection, badge: Int = 0) -> some View {
        ActivityButton(icon: s.icon, on: bench.section == s, badge: badge,
                       help: "\(s.title) (\(s.shortcut))") { bench.open(s) }
            .keyboardShortcut(s.key, modifiers: .command)
    }
}

private struct ActivityButton: View {
    let icon: Lucide
    let on: Bool
    let badge: Int
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Glyph(icon, size: 20, stroke: 1.75)
                .foregroundStyle(on || hover ? Theme.text : Theme.text3)
                .frame(width: 44, height: 40)
                .overlay(alignment: .leading) {
                    if on { RoundedRectangle(cornerRadius: 1).fill(Theme.accent).frame(width: 2).padding(.vertical, 8) }
                }
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text(badge > 99 ? "99+" : "\(badge)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Capsule().fill(Theme.danger))
                            .offset(x: -5, y: 4)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
    }
}

/// The violet bar at the bottom: state of the synchronisation, the other
/// Mac, conflicts, what the open view shows, the transfer, the version.
private struct WorkbenchStatusBar: View {
    @ObservedObject var bench: Workbench
    @ObservedObject var app: AppModel
    let manager: ManagerModel?
    let conflicts: ConflictsModel?

    var body: some View {
        StatusBar {
            if isConflictState {
                StatusItem(icon: stateIcon, text: app.state.title, help: "Konflikte anzeigen (⌘K)") { bench.open(.conflicts) }
            } else {
                StatusItem(icon: stateIcon, text: app.state.title, help: app.state.runLine)
            }
            if let peer = app.status?.peer?.name {
                StatusItem(icon: app.status?.peerOnline == true ? .laptop : .wifiOff,
                           text: "\(peer) · \(app.status?.peerOnline == true ? "verbunden" : "nicht erreichbar")")
            }
            if let n = app.status?.conflicts, n > 0, !isConflictState {
                StatusItem(icon: .triangleAlert, text: n == 1 ? "1 Konflikt" : "\(n) Konflikte",
                           help: "Konflikte anzeigen (⌘K)") { bench.open(.conflicts) }
            }
            if bench.section == .files, let manager {
                ManagerStatusItems(model: manager)
            }
            if bench.section == .conflicts, let conflicts {
                ConflictsStatusItems(model: conflicts)
            }
            Spacer(minLength: 8)
            if let a = app.activity {
                StatusItem(icon: a.direction == .receiving ? .cloudDownload : .arrowUp,
                           text: a.summary(peer: app.status?.peer?.name ?? "anderer Mac"))
                if a.direction == .receiving, let f = a.fraction { StatusProgress(value: f) }
            } else if let d = app.status?.lastSync {
                StatusItem(icon: .history, text: "zuletzt " + RelativeDateTimeFormatter().localizedString(for: d, relativeTo: Date()))
            }
            StatusItem(text: app.versionLine)
        }
    }

    /// The state already says „n Konflikte“.
    private var isConflictState: Bool {
        if case .conflict = app.state { return true }
        return false
    }

    private var stateIcon: Lucide {
        switch app.state {
        case .inSync, .pending: return .circleCheck
        case .syncing, .starting: return .refreshCw
        case .paused: return .circlePause
        case .offline: return .wifiOff
        case .conflict: return .triangleAlert
        case .stopped, .notConfigured: return .circleStop
        }
    }
}

private struct ManagerStatusItems: View {
    @ObservedObject var model: ManagerModel

    var body: some View {
        StatusItem(icon: .folder, text: model.footerText)
        if model.statusLoading { ProgressView().controlSize(.mini).tint(.white) }
    }
}

private struct ConflictsStatusItems: View {
    @ObservedObject var model: ConflictsModel

    var body: some View {
        if let b = model.busy {
            ProgressView().controlSize(.mini)
            StatusItem(text: b)
        } else if let n = model.notice {
            StatusItem(icon: .circleCheck, text: n)
        } else {
            let n = model.shown.count
            StatusItem(icon: .listFilter, text: n == 1 ? "1 Konflikt gezeigt" : "\(n) Konflikte gezeigt")
        }
    }
}

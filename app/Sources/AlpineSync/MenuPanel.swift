import AppKit
import SwiftUI

/// The menu of the menu bar icon, in the look of Alpine Finder: a raised
/// panel with the state on top, notes, the other Mac, then the commands as
/// rows with Lucide icons and their shortcuts.
struct MenuPanel: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Hairline()
            VStack(alignment: .leading, spacing: 6) {
                notes
                facts
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Hairline()
            commands.padding(.vertical, 5)
            Hairline()
            footer
        }
        .font(Theme.font)
        .foregroundStyle(Theme.text)
        .frame(width: 320)
        .background(Theme.bgElev)
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: MenuIcon.image(for: model.state, frame: model.spinFrame))
            VStack(alignment: .leading, spacing: 1) {
                Text(model.state.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if let line = subline {
                    Text(line).font(Theme.fontSmall).foregroundStyle(Theme.text3).lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            switch model.state {
            case .notConfigured:
                Button("Einrichten …") { run { SetupWindow.shared.show() } }.buttonStyle(.appPrimary).controlSize(.small)
            case .stopped:
                Button("Starten") { model.startSync() }.buttonStyle(.appPrimary).controlSize(.small)
            case .paused:
                Button { model.resume() } label: { Glyph(.play) }
                    .buttonStyle(IconButtonStyle(on: true)).help("Fortsetzen")
            default:
                Button { model.syncNow() } label: { Glyph(.refreshCw) }
                    .buttonStyle(.icon).help("Jetzt synchronisieren")
                Button { model.pause() } label: { Glyph(.pause) }
                    .buttonStyle(.icon).help("Pausieren")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.bg)
    }

    /// The second line: what runs and since when.
    private var subline: String? {
        if let a = model.activity { return a.summary(peer: model.status?.peer?.name ?? "anderer Mac") }
        switch model.state {
        case .notConfigured: return "Noch nicht eingerichtet"
        case .starting: return "Synchronisation startet …"
        case .stopped(let why): return why.isEmpty ? "Starten, um wieder abzugleichen" : why
        case .paused: return "Änderungen gehen nicht hinaus und kommen nicht herein"
        default:
            guard let d = model.status?.lastSync else { return "Synchronisation läuft" }
            return "Zuletzt synchronisiert " + RelativeDateTimeFormatter().localizedString(for: d, relativeTo: Date())
        }
    }

    // MARK: notes and facts

    @ViewBuilder
    private var notes: some View {
        if let a = model.activity, a.direction == .receiving, let f = a.fraction {
            ProgressView(value: f).tint(Theme.accent)
        }
        ForEach(oldCommits, id: \.self) { line in note(line, icon: .history, color: Theme.warn) }
        ForEach(noSpace, id: \.self) { line in note(line, icon: .hardDrive, color: Theme.danger) }
        if let n = pausedUnits, n > 0 {
            note(n == 1 ? "1 Ordner einzeln pausiert" : "\(n) Ordner einzeln pausiert", icon: .circlePause, color: Theme.warn)
        }
        if model.status?.network?.hidden == true {
            VStack(alignment: .leading, spacing: 6) {
                note("Fremdes Netz – Alpine Sync ist hier unsichtbar", icon: .shieldAlert, color: Theme.warn)
                Button("Diesem Netz vertrauen") { model.trustNetwork() }.buttonStyle(.app).controlSize(.small)
            }
        }
        if let e = model.lastError { note(e, icon: .triangleAlert, color: Theme.danger) }
    }

    private func note(_ text: String, icon: Lucide, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Glyph(icon, size: 13).foregroundStyle(color).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
            Text(text).font(Theme.fontSmall).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var facts: some View {
        if let peer = model.status?.peer?.name {
            let online = model.status?.peerOnline == true
            fact(icon: online ? .laptop : .wifiOff, title: peer,
                 value: online ? "verbunden" : "nicht erreichbar", color: online ? Theme.ok : Theme.warn)
        }
        if let root = model.status?.root {
            Button { run { model.openRoot() } } label: {
                fact(icon: .folder, title: Paths.display(root), value: nil, color: Theme.folder)
            }
            .buttonStyle(.plain)
            .help("Im Finder zeigen")
        }
    }

    private func fact(icon: Lucide, title: String, value: String?, color: Color) -> some View {
        HStack(spacing: 8) {
            Glyph(icon).foregroundStyle(color)
            Text(title).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if let value { Text(value).font(Theme.fontSmall).foregroundStyle(Theme.text3) }
        }
        .contentShape(Rectangle())
    }

    // MARK: commands

    @ViewBuilder
    private var commands: some View {
        if model.isConfigured {
            let n = model.status?.conflicts ?? 0
            MenuRow(icon: .files, title: "Synchronisations-Manager", shortcut: "⌘M") { run { ManagerWindow.shared.show() } }
                .keyboardShortcut("m")
            MenuRow(icon: .triangleAlert, title: "Konflikte", badge: n, shortcut: "⌘K") { run { ConflictsWindow.shared.show() } }
                .keyboardShortcut("k")
        }
        MenuRow(icon: .gitCompareArrows, title: "Ordnerabgleich", shortcut: "⌘O") { run { ReconcileWindow.shared.show() } }
            .keyboardShortcut("o")
        separator
        MenuRow(icon: .settings, title: "Einstellungen", shortcut: "⌘,") { run { Workbench.shared.show(.settings) } }
            .keyboardShortcut(",")
        MenuRow(icon: .scrollText, title: "Protokoll anzeigen") { run { model.openLog() } }
        MenuRow(icon: .activity, title: "Diagnose beider Macs sichern") { run { model.saveDiagnosis() } }
        MenuRow(icon: .info, title: "Über Alpine Sync") { run { About.show() } }
        separator
        MenuRow(icon: .power, title: "Alpine Sync beenden", shortcut: "⌘Q") { model.quit() }
            .keyboardShortcut("q")
    }

    private var separator: some View {
        Hairline().padding(.vertical, 5).padding(.horizontal, 12)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Text(model.versionLine).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 4)
            Text("Alpine Perspective").lineLimit(1)
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.text3)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(Theme.bg)
    }

    /// Closes the panel, then runs the command (a window should come to the
    /// front, not stay behind the panel).
    private func run(_ action: @escaping () -> Void) {
        NSApp.windows.first { $0.className.contains("MenuBarExtra") && $0.isVisible }?.orderOut(nil)
        DispatchQueue.main.async(execute: action)
    }

    /// Renders the panel into a PNG (documentation screenshots).
    static func snapshot(to path: String) {
        let host = NSHostingController(rootView: MenuPanel().environmentObject(AppModel.shared).tint(Brand.accent))
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.borderless]
        w.setFrameOrigin(NSPoint(x: 200, y: 200))
        w.orderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            w.setContentSize(host.view.fittingSize)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if let v = w.contentView?.superview { ManagerWindow.snapshot(v, to: URL(fileURLWithPath: path)) }
            }
        }
    }

    // MARK: derived

    private var pausedUnits: Int? {
        guard model.state != .paused else { return nil }
        return model.status?.units.filter(\.paused).count
    }

    /// Folders that do not fit on this disk: nothing of them arrives.
    private var noSpace: [String] {
        (model.status?.units ?? []).compactMap(\.noSpaceLine)
    }

    /// Repositories where an older commit is checked out: held back, not
    /// distributed until a branch is checked out again.
    private var oldCommits: [String] {
        (model.status?.units ?? []).compactMap { u in
            guard let c = u.oldCommit else { return nil }
            let name = u.name.split(separator: "/").last.map(String.init) ?? u.name
            return "\(name): alter Stand \(c.prefix(7)) ausgecheckt – wird nicht verteilt"
        }
    }
}

/// One command of the menu panel: icon, title, count, shortcut; highlighted
/// under the pointer.
private struct MenuRow: View {
    let icon: Lucide
    let title: String
    var badge = 0
    var shortcut: String?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Glyph(icon).foregroundStyle(hover ? Theme.text : Theme.text2)
                Text(title).lineLimit(1)
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Capsule().fill(Theme.danger))
                }
                Spacer(minLength: 8)
                if let shortcut { Text(shortcut).font(Theme.fontSmall).foregroundStyle(Theme.text3) }
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: Theme.radiusSm).fill(hover ? Theme.selection : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 5)
        .onHover { hover = $0 }
    }
}

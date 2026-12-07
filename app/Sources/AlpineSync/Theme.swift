import AppKit
import SwiftUI

// The look of Alpine Finder (its theme „Alpine“, src/shared/themes.ts there):
// built like VS Code – title bar, activity bar, sidebar with small capital
// headings, panes, a coloured status bar – with the navy and violet of
// Alpine Perspective and the Lucide line icons. Light and dark follow macOS.

/// Colour tokens, named as in Alpine Finder (`--bg`, `--text-2` …), for
/// AppKit (`ThemeNS`) and SwiftUI (`Theme`).
enum ThemeNS {
    /// Base: title bar, tab strip, activity bar.
    static let bg = tone(0xF1F1F6, 0x111220)
    /// Raised: menus, popovers, cards, dialogs.
    static let bgElev = tone(0xFFFFFF, 0x1B1C2E)
    static let bgSidebar = tone(0xEBEBF3, 0x0E0F1B)
    /// Lists and the main pane.
    static let bgPane = tone(0xFBFBFD, 0x15162A)
    static let bgPaneAlt = tone(0xF6F6FA, 0x17182D)
    static let bgHover = tone(rgba(46, 40, 110, 0.06), rgba(200, 190, 255, 0.07))
    static let bgSubtle = tone(rgba(46, 40, 110, 0.04), rgba(200, 190, 255, 0.045))
    static let bgInput = tone(0xFFFFFF, 0x0E0F1B)
    static let text = tone(0x1C1C22, 0xECECF4)
    static let text2 = tone(0x4E4E5C, 0xB8B8CC)
    static let text3 = tone(0x6E6E7C, 0x8E8EA4)
    static let border = tone(rgba(46, 40, 110, 0.11), rgba(200, 190, 255, 0.09))
    static let borderStrong = tone(rgba(46, 40, 110, 0.2), rgba(200, 190, 255, 0.18))
    static let selection = tone(rgba(106, 82, 229, 0.16), rgba(150, 125, 255, 0.24))
    static let folder = tone(0x7D68EA, 0xA38DFF)
    static let statusbarBg = tone(0x2E286E, 0x2A2460)
    static let statusbarText = tone(0xECECF8, 0xE6E3FF)
    static let ok = tone(0x209653, 0x30C86E)
    static let warn = tone(0xC47800, 0xFFB340)
    static let danger = tone(0xD73030, 0xFF635C)
    static let accentSoft = tone(rgba(106, 82, 229, 0.14), rgba(143, 123, 255, 0.18))

    private struct RGBA { let r, g, b, a: CGFloat }

    private static func rgba(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat) -> RGBA {
        RGBA(r: CGFloat(r) / 255, g: CGFloat(g) / 255, b: CGFloat(b) / 255, a: a)
    }

    private static func hex(_ v: UInt32) -> RGBA {
        RGBA(r: CGFloat((v >> 16) & 0xFF) / 255, g: CGFloat((v >> 8) & 0xFF) / 255, b: CGFloat(v & 0xFF) / 255, a: 1)
    }

    private static func tone(_ light: UInt32, _ dark: UInt32) -> NSColor { tone(hex(light), hex(dark)) }

    private static func tone(_ light: RGBA, _ dark: RGBA) -> NSColor {
        NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a)
        }
    }
}

enum Theme {
    static let bg = Color(nsColor: ThemeNS.bg)
    static let bgElev = Color(nsColor: ThemeNS.bgElev)
    static let bgSidebar = Color(nsColor: ThemeNS.bgSidebar)
    static let bgPane = Color(nsColor: ThemeNS.bgPane)
    static let bgPaneAlt = Color(nsColor: ThemeNS.bgPaneAlt)
    static let bgHover = Color(nsColor: ThemeNS.bgHover)
    static let bgSubtle = Color(nsColor: ThemeNS.bgSubtle)
    static let bgInput = Color(nsColor: ThemeNS.bgInput)
    static let text = Color(nsColor: ThemeNS.text)
    static let text2 = Color(nsColor: ThemeNS.text2)
    static let text3 = Color(nsColor: ThemeNS.text3)
    static let border = Color(nsColor: ThemeNS.border)
    static let borderStrong = Color(nsColor: ThemeNS.borderStrong)
    static let selection = Color(nsColor: ThemeNS.selection)
    static let folder = Color(nsColor: ThemeNS.folder)
    static let statusbarBg = Color(nsColor: ThemeNS.statusbarBg)
    static let statusbarText = Color(nsColor: ThemeNS.statusbarText)
    static let ok = Color(nsColor: ThemeNS.ok)
    static let warn = Color(nsColor: ThemeNS.warn)
    static let danger = Color(nsColor: ThemeNS.danger)
    static let accent = Brand.accent
    static let accentSoft = Color(nsColor: ThemeNS.accentSoft)

    static let radius: CGFloat = 8
    static let radiusSm: CGFloat = 5
    static let rowHeight: CGFloat = 24

    // MARK: type

    /// 13 pt like Alpine Finder; secondary text one step smaller.
    static let font = Font.system(size: 13)
    static let fontSmall = Font.system(size: 12)
    static let fontMono = Font.system(size: 12, design: .monospaced)
    /// Headings in the sidebar: 11 pt, semibold, capitals with tracking.
    static let fontSection = Font.system(size: 11, weight: .semibold)

}

// MARK: - icons

/// A Lucide icon as a template image (takes the foreground colour), cached
/// per icon, size and stroke.
@MainActor
enum LucideCache {
    private static var images: [String: NSImage] = [:]

    static func image(_ icon: Lucide, size: CGFloat, stroke: CGFloat) -> NSImage {
        let key = "\(icon.rawValue)-\(size)-\(stroke)"
        if let img = images[key] { return img }
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" \
            stroke="#000" stroke-width="\(stroke)" stroke-linecap="round" stroke-linejoin="round">\(icon.elements)</svg>
            """
        let img = NSImage(data: Data(svg.utf8)) ?? NSImage()
        img.size = NSSize(width: size, height: size)
        img.isTemplate = true
        images[key] = img
        return img
    }
}

/// A Lucide line icon, like `lucide-react` in Alpine Finder: 14 pt and a
/// stroke of 2 (on the 24-point grid) unless given.
struct Glyph: View {
    let icon: Lucide
    var size: CGFloat = 14
    var stroke: CGFloat = 2

    init(_ icon: Lucide, size: CGFloat = 14, stroke: CGFloat = 2) {
        self.icon = icon
        self.size = size
        self.stroke = stroke
    }

    var body: some View {
        Image(nsImage: LucideCache.image(icon, size: size, stroke: stroke))
            .renderingMode(.template)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension Label where Title == Text, Icon == Glyph {
    /// A label with a Lucide icon.
    init(_ title: String, icon: Lucide) {
        self.init { Text(title) } icon: { Glyph(icon) }
    }
}

// MARK: - buttons

/// Icon button of the tool bars: no frame, a soft surface on hover; `on`
/// marks a switch that is set (accent on a soft accent surface).
struct IconButtonStyle: ButtonStyle {
    var on = false
    var small = false

    func makeBody(configuration: Configuration) -> some View {
        IconButtonBody(configuration: configuration, on: on, small: small)
    }

    private struct IconButtonBody: View {
        let configuration: Configuration
        let on: Bool
        let small: Bool
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(Theme.font)
                .foregroundStyle(on ? Theme.accent : (hover && enabled ? Theme.text : Theme.text2))
                .padding(.horizontal, small ? 3 : 6)
                .frame(minWidth: small ? 22 : 28, minHeight: small ? 22 : 28)
                .background(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .fill(on ? Theme.accentSoft : (hover && enabled || configuration.isPressed ? Theme.bgHover : .clear)))
                .opacity(enabled ? 1 : 0.35)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

/// Text button as in Alpine Finder: `.normal` framed on the raised surface,
/// `.primary` in the accent, `.danger` with red text.
struct AppButtonStyle: ButtonStyle {
    enum Kind { case normal, primary, danger }
    var kind: Kind = .normal

    func makeBody(configuration: Configuration) -> some View {
        AppButtonBody(configuration: configuration, kind: kind)
    }

    private struct AppButtonBody: View {
        let configuration: Configuration
        let kind: Kind
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.controlSize) private var size

        var body: some View {
            let small = size == .small || size == .mini
            configuration.label
                .font(small ? Theme.fontSmall : Theme.font)
                .lineLimit(1)
                .foregroundStyle(kind == .primary ? Color.white : (kind == .danger ? Theme.danger : Theme.text))
                .padding(.horizontal, small ? 8 : 12)
                .frame(minHeight: small ? 22 : 28)
                .background(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .fill(kind == .primary ? Theme.accent : (hover ? Theme.bgHover : Theme.bgElev)))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                        .strokeBorder(kind == .primary ? Color.clear : Theme.borderStrong))
                .brightness(kind == .primary && (hover || configuration.isPressed) ? 0.06 : 0)
                .opacity(enabled ? 1 : 0.45)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

extension ButtonStyle where Self == AppButtonStyle {
    static var app: AppButtonStyle { AppButtonStyle() }
    static var appPrimary: AppButtonStyle { AppButtonStyle(kind: .primary) }
    static var appDanger: AppButtonStyle { AppButtonStyle(kind: .danger) }
}

extension ButtonStyle where Self == IconButtonStyle {
    static var icon: IconButtonStyle { IconButtonStyle() }
}

/// A row of options on a subtle surface, the chosen one raised (Alpine
/// Finder's `.btn-group`); replaces segmented pickers.
struct Segmented<T: Hashable>: View {
    @Binding var selection: T
    let options: [(value: T, title: String)]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { o in
                Button { selection = o.value } label: {
                    Text(o.title)
                        .font(Theme.fontSmall)
                        .foregroundStyle(selection == o.value ? Theme.text : Theme.text2)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.radiusSm - 1)
                                .fill(selection == o.value ? Theme.bgElev : .clear)
                                .shadow(color: .black.opacity(selection == o.value ? 0.12 : 0), radius: 1, y: 0.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(1)
        .background(RoundedRectangle(cornerRadius: Theme.radiusSm).fill(Theme.bgSubtle))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusSm).strokeBorder(Theme.border))
    }
}

/// Search field of the title bar: magnifier, placeholder, key hint.
struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    var shortcut: String? = "⌘F"
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Glyph(.search, size: 13).foregroundStyle(Theme.text3)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(Theme.font)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Glyph(.x, size: 12) }
                    .buttonStyle(IconButtonStyle(small: true))
            } else if let shortcut {
                Kbd(shortcut)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: Theme.radiusSm).fill(Theme.bgInput))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusSm).strokeBorder(focused ? Theme.accent.opacity(0.7) : Theme.border))
        .background {
            // ⌘F puts the cursor into the field.
            Button("") { focused = true }.keyboardShortcut("f").opacity(0).frame(width: 0, height: 0)
        }
    }
}

/// A key hint such as ⌘F.
struct Kbd: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Theme.text3)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.bgSubtle))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.border))
    }
}

// MARK: - structure

/// Heading of a sidebar section: small capitals in the quiet text colour.
struct SectionHeader: View {
    let title: String
    var trailing: String? = nil

    init(_ title: String, trailing: String? = nil) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(title.uppercased()).tracking(0.5)
            Spacer(minLength: 4)
            if let trailing { Text(trailing).monospacedDigit() }
        }
        .font(Theme.fontSection)
        .foregroundStyle(Theme.text3)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }
}

/// One entry of a sidebar: icon, title, optional count; selected with the
/// soft accent surface.
struct SidebarItem: View {
    let icon: Lucide
    let title: String
    var count: Int? = nil
    var selected = false
    var iconColor: Color? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Glyph(icon).foregroundStyle(iconColor ?? (selected ? Theme.accent : Theme.text3))
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if let count { Text("\(count)").monospacedDigit().foregroundStyle(Theme.text3).font(Theme.fontSmall) }
            }
            .font(Theme.font)
            .foregroundStyle(selected ? Theme.text : Theme.text2)
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: Theme.radiusSm)
                .fill(selected ? Theme.selection : (hover ? Theme.bgHover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .onHover { hover = $0 }
    }
}

/// The tab strip above a pane: one tab per open view, the active one on the
/// pane's surface with the accent line on top.
struct TabStrip<Trailing: View>: View {
    struct Tab: Identifiable {
        var id: String
        var icon: Lucide
        var title: String
    }

    let tabs: [Tab]
    var active: String
    var select: ((String) -> Void)? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { t in
                let on = t.id == active
                Button { select?(t.id) } label: {
                    HStack(spacing: 6) {
                        Glyph(t.icon).foregroundStyle(on ? Theme.folder : Theme.text3)
                        Text(t.title).lineLimit(1).truncationMode(.middle)
                    }
                    .font(Theme.font)
                    .foregroundStyle(on ? Theme.text : Theme.text3)
                    .padding(.horizontal, 14)
                    .frame(minWidth: 90, maxHeight: .infinity)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(on ? Theme.bgPane : .clear)
                    .overlay(alignment: .top) { Rectangle().fill(on ? Theme.accent : .clear).frame(height: 2) }
                    .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            trailing.padding(.horizontal, 8)
        }
        .frame(height: 34)
        .background(Theme.bg)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
}

extension TabStrip where Trailing == EmptyView {
    init(tabs: [Tab], active: String, select: ((String) -> Void)? = nil) {
        self.init(tabs: tabs, active: active, select: select) { EmptyView() }
    }
}

/// A thin line between areas.
struct Hairline: View {
    var vertical = false

    var body: some View {
        Rectangle().fill(Theme.border)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// A slim note above a list: icon in the note's colour, text, optional action.
struct HintBar: View {
    let text: String
    let icon: Lucide
    let color: Color
    var action: (title: String, run: () -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Glyph(icon).foregroundStyle(color)
            Text(text).foregroundStyle(Theme.text2).lineLimit(2)
            Spacer(minLength: 0)
            if let action {
                Button(action.title, action: action.run).buttonStyle(.app).controlSize(.small)
            }
        }
        .font(Theme.fontSmall)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(color.opacity(0.09))
        .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 2) }
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// A small coloured tag, e.g. „neuer“.
struct Tag: View {
    let text: String
    var color: Color = Theme.accent

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 4).fill(color.opacity(0.14)))
    }
}

/// A card on the raised surface (details, settings groups).
struct Card<Content: View>: View {
    var highlight = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.bgElev))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius)
                .strokeBorder(highlight ? Theme.accent.opacity(0.55) : Theme.border))
    }
}

// MARK: - status bar

/// The coloured bar at the bottom of a window, as in VS Code.
struct StatusBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 2) { content }
            .font(Theme.fontSmall)
            .foregroundStyle(Theme.statusbarText)
            .padding(.horizontal, 6)
            .frame(height: 24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.statusbarBg)
    }
}

/// One item of the status bar; with an action it reacts like a button.
struct StatusItem: View {
    var icon: Lucide?
    let text: String
    var help: String? = nil
    var action: (() -> Void)? = nil
    @State private var hover = false

    var body: some View {
        let label = HStack(spacing: 5) {
            if let icon { Glyph(icon, size: 13) }
            Text(text).lineLimit(1)
        }
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 3).fill(hover && action != nil ? Color.white.opacity(0.12) : .clear))
        .contentShape(Rectangle())
        .help(help ?? "")
        if let action {
            Button(action: action) { label }.buttonStyle(.plain).onHover { hover = $0 }
        } else {
            label
        }
    }
}

/// A thin progress bar for the status bar.
struct StatusProgress: View {
    let value: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25))
                Capsule().fill(Color.white.opacity(0.9)).frame(width: g.size.width * min(1, max(0, value)))
            }
        }
        .frame(width: 80, height: 4)
    }
}

// MARK: - window chrome

/// Drag area for the custom title bar: moves the window, a double click
/// zooms (as the system title bar would).
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

enum Chrome {
    /// Content under the title bar, which then only carries the traffic
    /// lights; the view draws its own 44 pt title bar (`TitleBar`).
    @MainActor
    static func apply(_ w: NSWindow) {
        w.styleMask.insert(.fullSizeContentView)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.backgroundColor = ThemeNS.bg
    }
}

/// The window's own title bar (44 pt): room for the traffic lights, then
/// the content; empty space moves the window.
struct TitleBar<Leading: View, Center: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var center: Center
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ZStack {
            WindowDragArea()
            HStack(spacing: 6) {
                leading
                Spacer(minLength: 8)
                trailing
            }
            .padding(.leading, 84)
            .padding(.trailing, 10)
            center
        }
        .frame(height: 44)
        .background(Theme.bg)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// The app's mark and name for title bars.
struct TitleBrand: View {
    var subtitle: String?

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 20, height: 20)
            Text("Alpine Sync").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text2)
            if let subtitle {
                Text(subtitle).font(Theme.font).foregroundStyle(Theme.text3).lineLimit(1)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - lists

extension View {
    /// Lists and tables on the pane surface instead of the system's.
    func paneBackground(_ color: Color = Theme.bgPane) -> some View {
        scrollContentBackground(.hidden).background(color)
    }

    /// A SwiftUI `Table` as in Alpine Finder: rows on the pane surface with
    /// the faint alternate line, the header quiet and small (11.5 pt, third
    /// text colour) instead of the system's grey bar.
    /// `key`: what changes column titles (e.g. the other Mac's name).
    func themedTable(key: AnyHashable = 0) -> some View {
        alternatingRowBackgrounds(.disabled).paneBackground().background(TableStyler(key: key))
    }
}

/// Finds the tables of its window (those with a header: SwiftUI `Table`, not
/// `List`) and gives them the theme: row colours and header cells.
private struct TableStyler: NSViewRepresentable {
    let key: AnyHashable

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        func apply() {
            guard let root = window?.contentView else { return }
            for t in Self.tables(in: root) where t.headerView != nil {
                TableStyler.style(t)
            }
        }

        private static func tables(in v: NSView) -> [NSTableView] {
            (v as? NSTableView).map { [$0] } ?? v.subviews.flatMap(tables)
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }

    /// Columns can change (another Mac's name): style again on updates.
    func updateNSView(_ v: Probe, context: Context) {
        DispatchQueue.main.async { v.apply() }
    }

    @MainActor
    static func style(_ t: NSTableView) {
        t.usesAlternatingRowBackgroundColors = false
        t.backgroundColor = .clear
        t.gridStyleMask = []
        if let h = t.headerView, !(h is ThemedHeaderView) {
            let themed = ThemedHeaderView(frame: h.frame)
            t.headerView = themed
        }
        t.headerView?.needsDisplay = true
    }
}

/// Header of a themed table: pane surface, small quiet titles, short
/// dividers, a line underneath. Draws the titles of SwiftUI's own header
/// cells (which SwiftUI keeps up to date) instead of letting them draw.
/// No cell subclass: AppKit copies cells bitwise, which breaks Swift fields.
final class ThemedHeaderView: NSTableHeaderView {
    override func draw(_ dirtyRect: NSRect) {
        ThemeNS.bgPane.setFill()
        bounds.fill()
        guard let t = tableView else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: ThemeNS.text3]
        let sort = t.sortDescriptors.first
        for (i, c) in t.tableColumns.enumerated() where !c.isHidden {
            let r = headerRect(ofColumn: i)
            guard r.intersects(dirtyRect) else { continue }
            ThemeNS.border.setFill()
            NSRect(x: r.maxX - 1, y: r.minY + 6, width: 1, height: max(0, r.height - 12)).fill()
            let text = NSAttributedString(string: c.headerCell.stringValue, attributes: attrs)
            let h = text.size().height
            let sorted = sort != nil && sort?.key == c.sortDescriptorPrototype?.key
            var tr = r.insetBy(dx: 8, dy: 0)
            if sorted { tr.size.width -= 14 }
            tr.origin.y = r.midY - h / 2
            tr.size.height = h
            text.draw(with: tr, options: [.truncatesLastVisibleLine, .usesLineFragmentOrigin])
            if sorted, let sort {
                c.headerCell.drawSortIndicator(withFrame: r, in: self, ascending: sort.ascending, priority: 0)
            }
        }
        ThemeNS.border.setFill()
        NSRect(x: bounds.minX, y: isFlipped ? bounds.maxY - 1 : bounds.minY, width: bounds.width, height: 1).fill()
    }
}

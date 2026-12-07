import AppKit
import SwiftUI

/// Colours of Alpine Perspective, as in Alpine Finder, Alpine Mail and the
/// Alpine Voice Server: navy surfaces, violet as the accent, and the brand
/// gradient green → turquoise → violet of the app icon (app/Icon/app-icon.svg).
enum Brand {
    /// Accent for controls, selections and "in progress": violet, lighter in
    /// dark mode so it keeps its contrast.
    static let accentNS = NSColor(name: "AlpineAccent") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? rgb(0x8F7BFF) : rgb(0x6A52E5)
    }
    static let accent = Color(nsColor: accentNS)

    static let green = Color(nsColor: rgb(0x01E676))
    static let turquoise = Color(nsColor: rgb(0x4DE6C8))
    static let violet = Color(nsColor: rgb(0xAA48FF))
    static let navy = Color(nsColor: rgb(0x141526))
    static let navyDeep = Color(nsColor: rgb(0x0A0B14))

    /// The line colour of the icon: green → turquoise → violet.
    static let gradient = LinearGradient(colors: [green, turquoise, violet], startPoint: .leading, endPoint: .trailing)
    /// The icon's tile: navy with the violet glow.
    static let tile = LinearGradient(colors: [navy, navyDeep], startPoint: .top, endPoint: .bottom)

    static let company = "Alpine Perspective GmbH"
    static let website = URL(string: "https://alpineperspective.com")!

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// The app's header: icon, name and publisher on the navy tile of the icon.
struct BrandHeader: View {
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text("Alpine Sync").font(.title2.bold()).foregroundStyle(.white)
                Text(subtitle ?? "von \(Brand.company)").font(.callout).foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(
            ZStack(alignment: .bottom) {
                Brand.tile
                RadialGradient(colors: [Brand.violet.opacity(0.35), .clear], center: .leading, startRadius: 0, endRadius: 320)
                Brand.gradient.frame(height: 3)
            })
    }
}

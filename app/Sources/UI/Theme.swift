import AppKit
import SwiftUI

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light) })
    }

    init(hex: String) {
        self.init(nsColor: NSColor(hex: UInt32(hex.dropFirst().prefix(6), radix: 16) ?? 0))
    }

    static let thingsBlue = Color(light: 0x1F7CF2, dark: 0x4C9BFF)
    static let thingsGreen = Color(light: 0x3DA35D, dark: 0x5DBB7A)
    static let thingsPink = Color(light: 0xE0457B, dark: 0xF26A97)
    static let thingsTeal = Color(light: 0x1FA3A3, dark: 0x45BDBD)
    static let thingsSlate = Color(light: 0x5B6675, dark: 0x9AA5B4)
    static let thingsPurple = Color(light: 0x7E5BD6, dark: 0xA488EC)
    static let thingsRed = Color(light: 0xE0524A, dark: 0xF0746C)
    static let thingsOrange = Color(light: 0xE8862E, dark: 0xF5A04F)
    static let thingsYellow = Color(light: 0xDDA200, dark: 0xF2C037)

    static let page = Color(light: 0xFFFFFF, dark: 0x1E1F22)
    static let sidebar = Color(light: 0xF5F6F8, dark: 0x27282C)
    static let card = Color(light: 0xFFFFFF, dark: 0x2B2D31)
    static let ink = Color(light: 0x26282C, dark: 0xE6E7E9)
    static let inkSoft = Color(light: 0x6F757E, dark: 0xA0A5AD)
    static let inkFaint = Color(light: 0xA9AEB6, dark: 0x6D727A)
    static let hairline = Color(light: 0xE6E8EB, dark: 0x36383D)
    static let selection = Color(light: 0xD3E5FD, dark: 0x2D4668)
    static let sidebarSelection = Color(light: 0xE2E5EA, dark: 0x3A3C42)
    static let keycap = Color(light: 0xF1F3F5, dark: 0x3A3D43)
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Animation {
    /// The one motion used for cards opening and rows making room.
    static let settle = Animation.spring(response: 0.32, dampingFraction: 0.86)
}

extension Font {
    static let row = Font.system(size: 13.5)
    static let code = Font.system(size: 12, design: .monospaced)
}

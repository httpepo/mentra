import SwiftUI

enum SettingsPalette {
    static let window = Color(light: 0xFDFAF9, dark: 0x000000)
    static let sidebar = Color(light: 0xF7EDE9, dark: 0x000000)
    static let group = Color(light: 0xF7EDE9, dark: 0x140201)
    static let groupEdge = Color(light: 0xF7EDE9, dark: 0x3B201B)
    static let sheet = Color(light: 0xFDFAF9, dark: 0x140201)
    static let well = Color(light: 0xF2E3DD, dark: 0x24100D)
    static let divider = Color(light: 0xE1D3CE, dark: 0x3B201B)
    static let text = Color(light: 0x2C0703, dark: 0xF7EDE9)
    static let note = Color(light: 0x75564F, dark: 0xDA9F93)
    static let track = Color(light: 0xDCCBC5, dark: 0x4A2C26)
    static let button = Color(light: 0xEBD4CB, dark: 0x3B201B)
    static let symbol = Color(light: 0xB6465F, dark: 0xC97479)
    static let chosen = burgundy
    static let onChosen = Color(hex: 0xFFF7F4)
    static let good = Color(light: 0x2E6B4E, dark: 0x80BE9D)
    static let caution = Color(light: 0x8F5B00, dark: 0xDAA25A)

    static let burgundy = Color(hex: 0x890620)
    static let berry = Color(hex: 0xB6465F)
    static let rosy = Color(hex: 0xDA9F93)
}

private extension Color {
    init(hex: UInt32) {
        self.init(nsColor: NSColor(hex: hex))
    }

    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

import SwiftUI

enum Theme {
    static func rgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let inkLight = rgb(0x13191f)
    static let paperLight = rgb(0xffffff)
    static let mutedLight = rgb(0x626d78)
    static let lineLight = rgb(0xe4e8eb)
    static let softLight = rgb(0xf3f5f7)
    static let linkLight = rgb(0x1158ac)
    static let greenLight = rgb(0x107353)
    static let blueLight = rgb(0x125cb9)
    static let inkDark = rgb(0xf6f7fa)
    static let paperDark = rgb(0x101419)
    static let mutedDark = rgb(0xaab5c2)
    static let lineDark = rgb(0x2b323a)
    static let softDark = rgb(0x1d232a)
    static let linkDark = rgb(0x92c3ff)
    static let greenDark = rgb(0x71dbad)
    static let inset: CGFloat = 24
    static let panelRadius: CGFloat = 28
    static let forecastRow: CGFloat = 56
    static let primaryAction: CGFloat = 54
    static let minTarget: CGFloat = 44
}

enum Tier: String, Codable, Hashable, CaseIterable {
    case excellent, good, mid, poor
    init(index: Int) {
        self = index >= 80 ? .excellent : index >= 60 ? .good : index >= 40 ? .mid : .poor
    }
    var key: String { "tier." + rawValue }
    var fill: Color {
        switch self {
        case .excellent: Theme.rgb(0x138469)
        case .good: Theme.rgb(0x6d963c)
        case .mid: Theme.rgb(0xd59129)
        case .poor: Theme.rgb(0xd54e44)
        }
    }
}

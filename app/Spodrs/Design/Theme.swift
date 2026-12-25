import SwiftUI
import UIKit

/// Design tokens. Mirrors handoff/package/brand/tokens.json value for value.
enum Theme {
    static func rgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static func ui(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    /// A colour that follows the current light / dark appearance.
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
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

    // Adaptive tokens used by every screen.
    static let ink = adaptive(0x13191f, 0xf6f7fa)
    static let paper = adaptive(0xffffff, 0x101419)
    static let muted = adaptive(0x626d78, 0xaab5c2)
    static let line = adaptive(0xe4e8eb, 0x2b323a)
    static let soft = adaptive(0xf3f5f7, 0x1d232a)
    static let link = adaptive(0x1158ac, 0x92c3ff)
    static let green = adaptive(0x107353, 0x71dbad)
    static let blue = adaptive(0x125cb9, 0x92c3ff)
    static let sky = adaptive(0xa6c9e3, 0x1b2733)

    static let inset: CGFloat = 24
    static let panelRadius: CGFloat = 28
    static let forecastRow: CGFloat = 56
    static let primaryAction: CGFloat = 54
    static let minTarget: CGFloat = 44

    // Motion (spec §6).
    static let onboarding = 0.34, selection = 0.285, score = 0.46, forecastFill = 0.58, mapPreview = 0.37
}

enum Tier: String, Codable, Hashable, CaseIterable {
    case excellent, good, mid, poor
    init(index: Int) {
        self = index >= 80 ? .excellent : index >= 60 ? .good : index >= 40 ? .mid : .poor
    }
    var key: String { "tier." + rawValue }
    var shortKey: String { "tier." + rawValue + ".short" }
    var fill: Color {
        switch self {
        case .excellent: Theme.rgb(0x138469)
        case .good: Theme.rgb(0x6d963c)
        case .mid: Theme.rgb(0xd59129)
        case .poor: Theme.rgb(0xd54e44)
        }
    }
}

extension String {
    /// "ar apakšas mazgāšanu" → "Ar apakšas mazgāšanu" when it stands alone.
    var sentenceCased: String { prefix(1).uppercased() + dropFirst() }
}

/// Localised string for a catalog key (runtime keys such as "reason.salt").
func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }
func L(_ key: String, _ args: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), locale: Locale.current, arguments: args)
}

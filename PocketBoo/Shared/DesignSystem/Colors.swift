import SwiftUI
import UIKit

extension Color {
    init(hex: String, opacity: Double = 1) {
        var value: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&value)
        self.init(.sRGB,
                  red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255,
                  opacity: opacity)
    }

    /// A color that adapts to light/dark appearance (works in widgets too).
    init(light: String, dark: String) {
        self.init(UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}

/// Central palette. Never hardcode colors in screens — add a token here.
enum PocketBooColors {
    // Brand pastels
    static let pink = Color(light: "F7DCE8", dark: "3A2A33")
    static let lavender = Color(light: "E9E2F6", dark: "2E2A40")
    static let mint = Color(light: "DCEBE2", dark: "22362B")
    static let cream = Color(light: "FBEACF", dark: "3B3224")
    static let peach = Color(light: "F5DFD4", dark: "3E2C27")

    // Text — darkened from the brief's starting values for WCAG AA on pastels.
    static let textPrimary = Color(light: "4A3B52", dark: "F5ECF7")
    static let textSecondary = Color(light: "7D6A86", dark: "BFAFC7")
    static let textOnAccent = Color(light: "FFFFFF", dark: "FFFFFF")

    // Surfaces
    static let surface = Color(light: "FFF9FC", dark: "17141B")
    static let card = Color(light: "FFFFFF", dark: "241F29")
    static let cardBorder = Color(light: "F0E4EC", dark: "352E3B")
    static let divider = Color(light: "EFE5EC", dark: "342D3A")

    // Signature flowers — peonies & lilies are core to PocketBoo's identity.
    static let peony = Color(light: "F4A3BE", dark: "E98AAE")
    static let peonyDeep = Color(light: "DE6E96", dark: "F29BBB")
    static let peonyBlush = Color(light: "FCD7E3", dark: "4A2A38")
    static let lily = Color(light: "FFF8F2", dark: "EFE4DC")
    static let lilyFreckle = Color(hex: "E98579")
    static let lilyGold = Color(hex: "F2B33D")
    static let leaf = Color(light: "8DC58A", dark: "6FA86E")
    static let leafDeep = Color(light: "4F8E5E", dark: "8DC58A")

    // Accents
    static let accent = Color(light: "E0628A", dark: "F08AAB")
    static let accentSoft = Color(light: "FCE4EC", dark: "4A2635")
    static let heart = Color(hex: "F06C8B")
    static let success = Color(light: "3E8E63", dark: "7FD3A4")
    static let warning = Color(light: "B7702A", dark: "F2B36E")
    static let simulated = Color(light: "7B61C4", dark: "B7A2F2")
}

/// Scene background per pose. Configurable in one place.
enum StatusTheme {
    static func background(for pose: CreaturePose) -> Color {
        switch pose {
        case .sleeping: return Color(light: "E3DDF5", dark: "26223D")
        case .awake: return Color(light: "FBEACF", dark: "3A3020")
        case .exercising: return Color(light: "DCEBE2", dark: "1F3328")
        case .recovering: return Color(light: "E7E5D3", dark: "2F2E24")
        case .stressed: return Color(light: "F5DFD4", dark: "3B2A25")
        case .unknown: return Color(light: "E9E6EF", dark: "29272F")
        case .idle: return Color(light: "F7DCE8", dark: "35262F")
        }
    }

    /// Lighter wash used for the "ground" of a scene.
    static func ground(for pose: CreaturePose) -> Color {
        switch pose {
        case .sleeping: return Color(light: "D5CDEE", dark: "1E1A32")
        case .awake: return Color(light: "F3DDB6", dark: "30281A")
        case .exercising: return Color(light: "C9E2D3", dark: "182A20")
        case .recovering: return Color(light: "DAD7C0", dark: "26251D")
        case .stressed: return Color(light: "EFCFC0", dark: "31221E")
        case .unknown: return Color(light: "DDD9E6", dark: "222028")
        case .idle: return Color(light: "F1CADB", dark: "2C1F27")
        }
    }

    static func tint(for pose: CreaturePose) -> Color {
        switch pose {
        case .sleeping: return Color(light: "6E5BB8", dark: "B3A4F0")
        case .awake: return Color(light: "A8741C", dark: "F3C772")
        case .exercising: return Color(light: "2F7D55", dark: "8CD9AE")
        case .recovering: return Color(light: "6B6A3E", dark: "D2CF9A")
        case .stressed: return Color(light: "B0573A", dark: "F2A68B")
        case .unknown: return Color(light: "6F6880", dark: "B9B2C9")
        case .idle: return Color(light: "C2577D", dark: "F29BBB")
        }
    }
}

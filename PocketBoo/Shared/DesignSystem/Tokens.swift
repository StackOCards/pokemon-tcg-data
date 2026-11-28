import SwiftUI

/// 8-point spacing system.
enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48
}

enum CornerRadius {
    static let sm: CGFloat = 10
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let pill: CGFloat = 999
}

/// SF Pro (rounded design for warmth). Dynamic Type friendly — every style
/// maps to a text style so it scales with the user's settings.
enum Typography {
    static let brand = Font.system(.headline, design: .rounded).weight(.heavy)
    static let display = Font.system(.largeTitle, design: .rounded).weight(.bold)
    static let title = Font.system(.title2, design: .rounded).weight(.bold)
    static let headline = Font.system(.headline, design: .rounded).weight(.semibold)
    static let body = Font.system(.body, design: .rounded)
    static let callout = Font.system(.callout, design: .rounded)
    static let caption = Font.system(.caption, design: .rounded).weight(.medium)
    static let micro = Font.system(.caption2, design: .rounded).weight(.semibold)
    /// Tracking-heavy uppercase label ("YOUR PERSON"), a nod to retro LCD UIs.
    static let eyebrow = Font.system(.caption2, design: .monospaced).weight(.bold)
}

enum Brand {
    static let name = "PocketBoo"
    static let wordmark = "PocketBoo ♡"
}

/// Wordmark with the signature pixel peony. Used in widgets and the app header.
struct BrandMark: View {
    var tint: Color = PocketBooColors.accent
    var font: Font = Typography.micro
    var flowerSize: CGFloat = 12

    var body: some View {
        HStack(spacing: 3) {
            PixelDecorationView(name: "peony_bloom")
                .frame(width: flowerSize, height: flowerSize)
            Text(Brand.name)
                .font(font)
                .foregroundStyle(tint)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Brand.name)
    }
}

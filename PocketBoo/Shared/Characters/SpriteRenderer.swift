import CoreGraphics
import SwiftUI

/// Turns palette-indexed pixel frames into crisp CGImages, cached.
/// Rendering from data (rather than shipping 250+ PNGs) lets one body be
/// recolored for every variant while staying pixel-identical across poses.
final class SpriteRenderer {
    static let shared = SpriteRenderer()

    private let cache = NSCache<NSString, CGImage>()
    private let lock = NSLock()

    func creatureImage(_ identity: CreatureIdentity, pose: CreaturePose) -> CGImage? {
        let key = "\(identity.species.rawValue)_\(pose.rawValue)_\(identity.color.rawValue)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let frameKey = "\(identity.species.rawValue)_\(pose.rawValue)"
        guard let rows = SpriteData.frames[frameKey] ?? SpriteData.frames["\(identity.species.rawValue)_idle"] else { return nil }
        let palette = Self.palette(species: identity.species, color: identity.color)
        guard let image = Self.makeImage(rows: rows, palette: palette) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    func decorationImage(_ name: String) -> CGImage? {
        let key = "decor_\(name)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let rows = SpriteData.decorations[name] else { return nil }
        let palette = Self.palette(species: .sprout, color: .mint)
        guard let image = Self.makeImage(rows: rows, palette: palette) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    // MARK: - Palette

    struct RGBA { var r, g, b, a: UInt8 }

    static func palette(species: CreatureSpecies, color: CreatureColor) -> [Character: RGBA] {
        var p: [Character: RGBA] = [:]
        for (ch, hex) in SpriteData.fixedPalette { p[ch] = rgba(hex) }
        if let v = SpriteData.variants[color.rawValue] {
            p["B"] = rgba(v.body); p["S"] = rgba(v.shade); p["H"] = rgba(v.highlight); p["O"] = rgba(v.outline)
        }
        if let a = SpriteData.speciesAccents[species.rawValue] {
            p["A"] = rgba(a.accent); p["G"] = rgba(a.accentDark)
        }
        p["V"] = RGBA(r: 255, g: 255, b: 255, a: 200)
        if var cheek = p["C"] { cheek.a = 210; p["C"] = cheek }
        if var shadow = p["F"] { shadow.a = 60; p["F"] = shadow }
        return p
    }

    static func rgba(_ hex: String, alpha: UInt8 = 255) -> RGBA {
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        return RGBA(r: UInt8((value >> 16) & 0xFF), g: UInt8((value >> 8) & 0xFF), b: UInt8(value & 0xFF), a: alpha)
    }

    // MARK: - Bitmap

    static func makeImage(rows: [String], palette: [Character: RGBA]) -> CGImage? {
        let height = rows.count
        let width = rows.map(\.count).max() ?? 0
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() where ch != "." {
                guard let c = palette[ch] else { continue }
                let i = (y * width + x) * 4
                // premultiplied alpha
                let a = UInt16(c.a)
                bytes[i] = UInt8(UInt16(c.r) * a / 255)
                bytes[i + 1] = UInt8(UInt16(c.g) * a / 255)
                bytes[i + 2] = UInt8(UInt16(c.b) * a / 255)
                bytes[i + 3] = c.a
            }
        }
        let data = Data(bytes) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// A single creature sprite, scaled with nearest-neighbour so pixels stay crisp
/// at every size from a small widget to the full Home scene.
struct CreatureSpriteView: View {
    var identity: CreatureIdentity
    var pose: CreaturePose

    var body: some View {
        if let image = SpriteRenderer.shared.creatureImage(identity, pose: pose) {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.none)
                .aspectRatio(1, contentMode: .fit)
                .accessibilityLabel("\(identity.name) the \(identity.species.displayName)")
        } else {
            Color.clear
        }
    }
}

struct PixelDecorationView: View {
    var name: String

    var body: some View {
        if let image = SpriteRenderer.shared.decorationImage(name) {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.none)
                .aspectRatio(CGFloat(image.width) / CGFloat(image.height), contentMode: .fit)
                .accessibilityHidden(true)
        }
    }
}

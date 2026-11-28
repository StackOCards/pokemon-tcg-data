import SwiftUI

/// A creature in its little environment (bed + moon, sunshine, zoomies...).
/// Used by Home, Together, onboarding and the widget, so a creature looks
/// identical everywhere.
struct CharacterSceneView: View {
    var identity: CreatureIdentity
    var pose: CreaturePose
    /// Palette pose — stale data uses the neutral palette even if the sprite
    /// shows the last known pose.
    var themePose: CreaturePose? = nil
    /// Gentle idle bob. Off in widgets (WidgetKit renders static snapshots).
    var animated: Bool = true
    var showsDecorations: Bool = true
    var showsBackground: Bool = true
    /// Fraction of the shorter side taken by the 32px sprite frame.
    var spriteFraction: CGFloat = 0.78

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let spriteSide = (side * spriteFraction / 32).rounded(.down) * 32
            let px = spriteSide / 32
            let palettePose = themePose ?? pose
            ZStack {
                if showsBackground {
                    StatusTheme.background(for: palettePose)
                    Ellipse()
                        .fill(StatusTheme.ground(for: palettePose))
                        .frame(width: geo.size.width * 0.9, height: max(px * 6, side * 0.14))
                        .position(x: geo.size.width / 2, y: geo.size.height / 2 + spriteSide * 0.42)
                }
                if showsDecorations {
                    decorations(in: geo.size, px: max(2, (px * 0.75).rounded()))
                }
                bobbingSprite(px: px)
                    .frame(width: spriteSide, height: spriteSide)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2 + px * 2)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    @ViewBuilder
    private func bobbingSprite(px: CGFloat) -> some View {
        if animated {
            TimelineView(.animation(minimumInterval: 1.0 / 8.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let speed: Double = pose == .exercising ? 6 : (pose == .sleeping ? 1.2 : 2.2)
                let amplitude: Double = pose == .exercising ? 1 : (pose == .sleeping ? 0.5 : 1)
                // Snap to whole sprite pixels for a chunky retro bob.
                let step = (sin(t * speed) * amplitude).rounded()
                CreatureSpriteView(identity: identity, pose: pose)
                    .offset(y: CGFloat(step) * px)
            }
        } else {
            CreatureSpriteView(identity: identity, pose: pose)
        }
    }

    @ViewBuilder
    private func decorations(in size: CGSize, px: CGFloat) -> some View {
        let w = size.width, h = size.height
        switch themePose ?? pose {
        case .sleeping:
            decor("moon", px: px).position(x: w * 0.16, y: h * 0.2)
            decor("star", px: px).position(x: w * 0.3, y: h * 0.1)
            decor("star", px: px).position(x: w * 0.86, y: h * 0.32)
            decor("lily_small", px: px).position(x: w * 0.1, y: h * 0.84)
            decor("peony_small", px: px).position(x: w * 0.9, y: h * 0.84)
        case .awake:
            decor("sun", px: px).position(x: w * 0.84, y: h * 0.18)
            decor("cloud", px: px).position(x: w * 0.15, y: h * 0.16)
            decor("peony", px: px).position(x: w * 0.11, y: h * 0.8)
            decor("lily", px: px).position(x: w * 0.89, y: h * 0.8)
        case .exercising:
            decor("cloud", px: px).position(x: w * 0.82, y: h * 0.14)
            decor("peony_small", px: px).position(x: w * 0.1, y: h * 0.84)
            decor("lily_small", px: px).position(x: w * 0.9, y: h * 0.84)
        case .recovering:
            decor("lily_stem", px: px).position(x: w * 0.1, y: h * 0.76)
            decor("peony", px: px).position(x: w * 0.89, y: h * 0.8)
            decor("leaf", px: px).position(x: w * 0.86, y: h * 0.22)
        case .stressed:
            decor("cloud", px: px).position(x: w * 0.14, y: h * 0.16)
            decor("cloud", px: px * 0.8).position(x: w * 0.88, y: h * 0.26)
            decor("peony_small", px: px).position(x: w * 0.1, y: h * 0.84)
            decor("lily_small", px: px).position(x: w * 0.9, y: h * 0.84)
        case .unknown:
            decor("star", px: px * 0.8).position(x: w * 0.12, y: h * 0.2)
            decor("star", px: px * 0.8).position(x: w * 0.9, y: h * 0.6)
            decor("lily_small", px: px).position(x: w * 0.1, y: h * 0.84)
        case .idle:
            decor("heart", px: px).position(x: w * 0.13, y: h * 0.18)
            decor("star", px: px).position(x: w * 0.88, y: h * 0.24)
            decor("peony", px: px).position(x: w * 0.11, y: h * 0.8)
            decor("lily", px: px).position(x: w * 0.89, y: h * 0.8)
        }
    }

    private func decor(_ name: String, px: CGFloat) -> some View {
        let cols = CGFloat(SpriteData.decorations[name]?.first?.count ?? 1)
        return PixelDecorationView(name: name)
            .frame(width: cols * px)
            .opacity(0.95)
    }
}

#Preview("All poses") {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 12) {
            ForEach(CreatureSpecies.allCases) { species in
                ForEach(CreaturePose.allCases, id: \.self) { pose in
                    CharacterSceneView(identity: CreatureIdentity(species: species), pose: pose)
                        .frame(height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                }
            }
        }
        .padding()
    }
}

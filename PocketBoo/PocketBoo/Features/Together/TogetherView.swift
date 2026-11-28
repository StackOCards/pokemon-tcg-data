import SwiftUI

/// A tiny shared world: both creatures in one cozy room.
struct TogetherView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var hugBurst = 0

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                ScrollView {
                    VStack(spacing: Spacing.lg) {
                        if let partner = model.partner {
                            let partnerP = model.partnerPresentation(now: context.date)
                            let meP = model.myPresentation(now: context.date)
                            SharedRoomView(me: model.profile.creature, myPose: meP.availability == .live ? meP.pose : .idle,
                                           partner: partner.creature, partnerPose: partnerP.pose,
                                           now: context.date, hugBurst: hugBurst)
                                .frame(height: 300)
                                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.xl, style: .continuous))

                            HStack(alignment: .top, spacing: Spacing.sm) {
                                CreatureNameplate(title: "You", creature: model.profile.creature, presentation: meP)
                                CreatureNameplate(title: partner.displayName, creature: partner.creature, presentation: partnerP)
                            }

                            HugInteractionView { await sendHug() }
                        } else {
                            EmptyStateView(identity: model.profile.creature, title: "Your room is waiting",
                                           message: "Once you pair, both creatures hang out here together.",
                                           actionTitle: "Pair with your person") {
                                router.showPairingSheet = true
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.md)
                    .padding(.bottom, Spacing.xl)
                }
            }
            .pocketBooBackground()
            .navigationTitle("Together")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func sendHug() async -> Bool {
        let ok = await model.sendHug()
        if ok { hugBurst += 1 }
        return ok
    }
}

struct SharedRoomView: View {
    let me: CreatureIdentity
    let myPose: CreaturePose
    let partner: CreatureIdentity
    let partnerPose: CreaturePose
    let now: Date
    let hugBurst: Int

    private var isNight: Bool {
        let hour = Calendar.current.component(.hour, from: now)
        return hour >= 20 || hour < 7
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let spriteSide = min(w * 0.42, h * 0.62)
            ZStack {
                // wall + floor
                (isNight ? StatusTheme.background(for: .sleeping) : StatusTheme.background(for: .idle))
                Rectangle()
                    .fill(isNight ? StatusTheme.ground(for: .sleeping) : StatusTheme.ground(for: .recovering))
                    .frame(height: h * 0.3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                Ellipse()
                    .fill(PocketBooColors.accentSoft.opacity(0.9))
                    .frame(width: w * 0.78, height: h * 0.16)
                    .position(x: w / 2, y: h * 0.86)

                PixelDecorationView(name: isNight ? "window_night" : "window_day")
                    .frame(width: w * 0.2)
                    .position(x: w * 0.5, y: h * 0.2)
                // Peonies & lilies: the room's signature bouquet and a little garden.
                PixelDecorationView(name: "bouquet")
                    .frame(width: w * 0.13)
                    .position(x: w * 0.09, y: h * 0.62)
                PixelDecorationView(name: "lily_stem")
                    .frame(width: w * 0.07)
                    .position(x: w * 0.93, y: h * 0.7)
                PixelDecorationView(name: "peony_small")
                    .frame(width: w * 0.06)
                    .position(x: w * 0.85, y: h * 0.9)
                PixelDecorationView(name: "peony_small")
                    .frame(width: w * 0.05)
                    .position(x: w * 0.16, y: h * 0.92)

                CharacterSceneView(identity: me, pose: myPose, showsDecorations: false, showsBackground: false, spriteFraction: 1)
                    .frame(width: spriteSide, height: spriteSide)
                    .position(x: w * 0.27, y: h * 0.62)
                CharacterSceneView(identity: partner, pose: partnerPose, showsDecorations: false, showsBackground: false, spriteFraction: 1)
                    .frame(width: spriteSide, height: spriteSide)
                    .position(x: w * 0.73, y: h * 0.62)

                FloatingHeart()
                    .frame(width: w * 0.08)
                    .position(x: w * 0.5, y: h * 0.48)

                HeartBurst(trigger: hugBurst)
                    .frame(width: w, height: h)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your creature \(me.name) and your Boo's creature \(partner.name) hanging out together")
    }
}

private struct FloatingHeart: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 6.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            PixelDecorationView(name: "heart")
                .offset(y: CGFloat((sin(t * 2) * 3).rounded()))
                .scaleEffect(1 + 0.06 * sin(t * 4))
        }
    }
}

/// Hearts that drift from you to your Boo when a hug is sent.
private struct HeartBurst: View {
    let trigger: Int
    @State private var animate = false

    var body: some View {
        GeometryReader { geo in
            ForEach(0..<6, id: \.self) { i in
                PixelDecorationView(name: "heart")
                    .frame(width: 18 + CGFloat(i % 3) * 6)
                    .position(x: animate ? geo.size.width * 0.73 : geo.size.width * 0.27,
                              y: geo.size.height * (CGFloat(0.55) - CGFloat(i) * CGFloat(0.05)) - (animate ? CGFloat(40) : CGFloat(0)))
                    .opacity(animate ? 0 : (trigger == 0 ? 0 : 1))
                    .animation(.easeOut(duration: 1.1).delay(Double(i) * 0.08), value: animate)
            }
        }
        .allowsHitTesting(false)
        .onChange(of: trigger) { _, _ in
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { animate = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { animate = true }
        }
    }
}

private struct CreatureNameplate: View {
    let title: String
    let creature: CreatureIdentity
    let presentation: StatusPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title).font(Typography.headline).lineLimit(1)
            Text(creature.name).font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary)
            StatusBadge(presentation: presentation)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(PocketBooColors.textPrimary)
        .cardStyle(padding: Spacing.sm)
    }
}

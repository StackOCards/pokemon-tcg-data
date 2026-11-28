import SwiftUI

/// Sheet wrapper for pairing (from Home, Settings, or an invite deep link).
struct PairingView: View {
    let initialCode: String?
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            PairingContent(initialCode: initialCode, onPaired: onDone)
                .padding(Spacing.md)
        }
        .pocketBooBackground()
        .foregroundStyle(PocketBooColors.textPrimary)
        .navigationTitle("Pair with your Boo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close", action: onDone) }
        }
    }
}

/// Two explicit paths: send an invite, or accept one. Pairing only happens
/// when the *other* person enters your code — nobody can be paired silently.
struct PairingContent: View {
    enum Mode: String, CaseIterable { case invite = "Invite", accept = "I have a code" }

    let initialCode: String?
    let onPaired: () -> Void

    init(initialCode: String?, onPaired: @escaping () -> Void) {
        self.initialCode = initialCode
        self.onPaired = onPaired
    }

    @Environment(AppModel.self) private var model
    @State private var mode: Mode = .invite
    @State private var code = ""
    @State private var myCode: String?
    @State private var working = false

    var body: some View {
        VStack(spacing: Spacing.lg) {
            if model.mode == .live && !model.isSignedIn {
                Label("Create an account first so your Boo can find you.", systemImage: "person.crop.circle.badge.exclamationmark")
                    .font(Typography.callout)
                    .foregroundStyle(PocketBooColors.warning)
            }
            Picker("Pairing", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            switch mode {
            case .invite: inviteSection
            case .accept: acceptSection
            }
        }
        .onAppear {
            if let initialCode, !initialCode.isEmpty {
                code = initialCode
                mode = .accept
            }
            if case .invitePending(let existing) = model.pairing { myCode = existing }
        }
        .onChange(of: model.partner) { _, partner in
            if partner != nil { onPaired() }
        }
    }

    private var inviteSection: some View {
        VStack(spacing: Spacing.md) {
            CharacterSceneView(identity: model.profile.creature, pose: .awake, themePose: .idle)
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.lg, style: .continuous))
            if let myCode {
                Text("Share this code with your person:").font(Typography.callout)
                InviteCodeView(code: myCode)
                Text("Once they enter it and accept, you'll both see each other's creatures. Codes work once.")
                    .font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary).multilineTextAlignment(.center)
                SecondaryButton(title: "Check if they've joined", systemImage: "arrow.clockwise") {
                    Task { await model.refresh() }
                }
            } else {
                PrimaryButton(title: "Create invite code", systemImage: "envelope.fill", isLoading: working) {
                    Task {
                        working = true
                        myCode = await model.createInvite()
                        working = false
                    }
                }
            }
        }
        .cardStyle()
    }

    private var acceptSection: some View {
        VStack(spacing: Spacing.md) {
            Text("Enter the 6-character code your person shared with you.")
                .font(Typography.callout).multilineTextAlignment(.center)
            TextField("ABC123", text: $code)
                .font(.system(size: 30, weight: .heavy, design: .monospaced))
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(Spacing.sm)
                .background(RoundedRectangle(cornerRadius: CornerRadius.md).fill(PocketBooColors.surface))
                .onChange(of: code) { _, new in
                    let cleaned = String(new.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(6))
                    if cleaned != new { code = cleaned }
                }
            PrimaryButton(title: "Accept & pair", systemImage: "heart.fill", isLoading: working) {
                Task {
                    working = true
                    if await model.acceptInvite(code: code) { onPaired() }
                    working = false
                }
            }
            .disabled(code.count < 6)
            .opacity(code.count < 6 ? 0.5 : 1)
            Text("By accepting, you're agreeing to pair. Each of you still decides separately what to share.")
                .font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary).multilineTextAlignment(.center)
        }
        .cardStyle()
    }
}

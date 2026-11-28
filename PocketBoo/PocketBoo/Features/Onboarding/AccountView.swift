import SwiftUI

/// Onboarding step: create an account, or explore in demo mode.
struct AccountStep: View {
    let onContinue: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Spacing.lg) {
            StepTitle(title: "Save your creature", subtitle: "An account lets you pair with your person. Or look around first in demo mode.")
            if model.isSignedIn {
                Label("Signed in as \(model.accountEmail ?? "you")", systemImage: "checkmark.seal.fill")
                    .font(Typography.headline).foregroundStyle(PocketBooColors.success)
                PrimaryButton(title: "Continue", systemImage: "arrow.right", action: onContinue)
            } else if model.liveAvailable {
                AccountForm(onSuccess: onContinue)
                    .cardStyle()
            } else {
                Label("This build isn't connected to a backend yet, so PocketBoo will run in demo mode. See the README to add Supabase keys.",
                      systemImage: "info.circle.fill")
                    .font(Typography.callout)
                    .foregroundStyle(PocketBooColors.textSecondary)
                    .cardStyle()
            }
            if !model.isSignedIn {
                SecondaryButton(title: "Explore in demo mode", systemImage: "wand.and.stars") {
                    model.startDemo()
                    onContinue()
                }
                Text("Demo mode uses a simulated partner. Nothing is real, and it's always labelled.")
                    .font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary).multilineTextAlignment(.center)
            }
        }
    }
}

/// Settings sheet for signing in later.
struct AccountView: View {
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            AccountForm(onSuccess: onDone).cardStyle().padding(Spacing.md)
        }
        .pocketBooBackground()
        .foregroundStyle(PocketBooColors.textPrimary)
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", action: onDone) } }
    }
}

struct AccountForm: View {
    let onSuccess: () -> Void
    @Environment(AppModel.self) private var model
    @State private var isNew = true
    @State private var email = ""
    @State private var password = ""
    @State private var working = false

    private var valid: Bool { email.contains("@") && password.count >= 8 }

    var body: some View {
        VStack(spacing: Spacing.md) {
            Picker("", selection: $isNew) {
                Text("Create account").tag(true)
                Text("Sign in").tag(false)
            }
            .pickerStyle(.segmented)
            OnboardingField(title: "Email", placeholder: "you@example.com", text: $email, keyboard: .emailAddress)
                .textContentType(.emailAddress)
            OnboardingField(title: "Password", placeholder: "At least 8 characters", text: $password, isSecure: true)
                .textContentType(isNew ? .newPassword : .password)
            PrimaryButton(title: isNew ? "Create account" : "Sign in", systemImage: "person.fill", isLoading: working) {
                Task {
                    working = true
                    let ok: Bool
                    if isNew {
                        ok = await model.signUp(email: email, password: password)
                    } else {
                        ok = await model.signIn(email: email, password: password)
                    }
                    working = false
                    if ok { onSuccess() }
                }
            }
            .disabled(!valid)
            .opacity(valid ? 1 : 0.5)
        }
    }
}

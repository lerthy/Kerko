import SwiftUI

/// "Forgot password?": asks for an email and has Supabase send a link to the website's reset page.
struct ForgotPasswordView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @Environment(AppEnvironment.self) private var environment
    @State var email: String
    @State private var isWorking = false
    @State private var sent = false
    @State private var errorMessage: String?

    private let navy = Color(red: 0x0B / 255, green: 0x22 / 255, blue: 0x33 / 255)
    private let mint = Color(red: 0x5C / 255, green: 0xD6 / 255, blue: 0xB8 / 255)

    private var canSend: Bool { email.contains("@") && !isWorking }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0x14 / 255, green: 0x3E / 255, blue: 0x58 / 255), navy], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(alignment: .leading, spacing: KSpacing.l) {
                if sent {
                    Image(systemName: "envelope.badge").font(.system(size: 44)).foregroundStyle(mint).accessibilityHidden(true)
                    Text("Check your email").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Text("If an account exists for \(email), we sent a link to choose a new password. Open it, then sign in here.")
                        .font(.kBody).foregroundStyle(.white.opacity(0.72))
                    Button { dismiss() } label: { pill("Back to sign in", filled: true) }
                } else {
                    Text("Reset your password").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Text("Enter your email and we'll send you a link to choose a new one.")
                        .font(.kBody).foregroundStyle(.white.opacity(0.72))
                    VStack(alignment: .leading, spacing: KSpacing.s) {
                        Text("Email").font(.kCaption.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                        TextField("", text: $email, prompt: Text("name@example.com").foregroundStyle(.white.opacity(0.35)))
                            .kEmailInput()
                            .font(.kBody).textFieldStyle(.plain).foregroundStyle(.white).tint(mint)
                            .padding(.horizontal, KSpacing.l).frame(minHeight: 54)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.16), lineWidth: 1))
                            .submitLabel(.send)
                            .onSubmit { Task { await send() } }
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill").font(.kCallout)
                            .foregroundStyle(Color(red: 1, green: 0.74, blue: 0.75))
                            .padding(KSpacing.m).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Button { Task { await send() } } label: {
                        Group { if isWorking { ProgressView().tint(navy) } else { Text("Send reset link") } }
                            .font(.system(.headline, design: .rounded, weight: .semibold)).foregroundStyle(navy)
                            .frame(maxWidth: .infinity, minHeight: 56).background(.white, in: Capsule())
                    }
                    .disabled(!canSend).opacity(canSend ? 1 : 0.5)
                    Button { dismiss() } label: { pill("Cancel", filled: false) }
                }
                Spacer()
            }
            .padding(KSpacing.screenMargin).padding(.top, KSpacing.l)
        }
        .presentationDetents([.large])
    }

    private func pill(_ title: LocalizedStringKey, filled: Bool) -> some View {
        Text(title).font(.system(.headline, design: .rounded, weight: .semibold)).foregroundStyle(filled ? navy : .white)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(filled ? Color.white : Color.white.opacity(0.14), in: Capsule())
    }

    private func send() async {
        guard canSend else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            try await session.requestPasswordReset(email: email, redirectTo: environment.links.passwordResetURL)
            sent = true
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}

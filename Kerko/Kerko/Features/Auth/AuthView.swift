import SwiftUI

enum AuthMode: Hashable {
    case signUp, signIn

    var title: LocalizedStringKey { self == .signUp ? "Create your account" : "Welcome back" }
    var subtitle: LocalizedStringKey {
        self == .signUp ? "Set up in under a minute. No wallet, no card." : "Sign in to see your payment requests."
    }
    var action: LocalizedStringKey { self == .signUp ? "Create account" : "Sign in" }
}

@Observable
final class AuthViewModel {
    var displayName = ""
    var email = ""
    var password = ""
    private(set) var isWorking = false
    private(set) var errorMessage: String?
    /// Set after sign-up when the server wants the email confirmed first. This is a normal step, not an error.
    private(set) var awaitingConfirmation = false

    func submit(mode: AuthMode, session: SessionStore) async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            switch mode {
            case .signUp: try await session.signUp(displayName: displayName, email: email, password: password)
            case .signIn: try await session.signIn(email: email, password: password)
            }
            Haptics.success()
        } catch KerkoError.emailConfirmationRequired {
            awaitingConfirmation = true
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    /// "I've confirmed": try to sign in with what was typed; an unconfirmed account gets a specific hint.
    func confirmedSignIn(session: SessionStore) async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            try await session.signIn(email: email, password: password)
            Haptics.success()
        } catch {
            errorMessage = loc("Not confirmed yet. Open the link in your email, then try again.")
            Haptics.error()
        }
    }

    func useDifferentEmail() {
        awaitingConfirmation = false
        errorMessage = nil
    }

    func canSubmit(mode: AuthMode) -> Bool {
        !email.isEmpty && !password.isEmpty && (mode == .signIn || !displayName.isEmpty)
    }
}

struct AuthView: View {
    let mode: AuthMode
    @Environment(SessionStore.self) private var session
    @Environment(AppEnvironment.self) private var environment
    @State private var model = AuthViewModel()
    @FocusState private var focus: Field?
    @State private var socialNotice = false
    @State private var showingReset = false

    private enum Field { case name, email, password }

    private let navy = Color(red: 0x0B / 255, green: 0x22 / 255, blue: 0x33 / 255)
    private let mint = Color(red: 0x5C / 255, green: 0xD6 / 255, blue: 0xB8 / 255)

    private func darkField<C: View>(_ title: LocalizedStringKey, footer: LocalizedStringKey? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: KSpacing.s) {
            Text(title).font(.kCaption.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
            content()
                .font(.kBody).textFieldStyle(.plain).foregroundStyle(.white).tint(mint)
                .padding(.horizontal, KSpacing.l).frame(minHeight: 54)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.16), lineWidth: 1))
            if let footer { Text(footer).font(.kCaption).foregroundStyle(.white.opacity(0.55)) }
        }
    }

    private func darkError(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill").font(.kCallout)
            .foregroundStyle(Color(red: 1, green: 0.74, blue: 0.75))
            .padding(KSpacing.m).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func solidButton(_ title: LocalizedStringKey, loading: Bool = false) -> some View {
        Group {
            if loading { ProgressView().tint(navy) } else { Text(title) }
        }
        .font(.system(.headline, design: .rounded, weight: .semibold)).foregroundStyle(navy)
        .frame(maxWidth: .infinity, minHeight: 56).background(.white, in: Capsule())
    }

    private func softButton(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.system(.headline, design: .rounded, weight: .semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 56).background(.white.opacity(0.14), in: Capsule())
    }

    private var confirmationPanel: some View {
        VStack(alignment: .leading, spacing: KSpacing.l) {
            Image(systemName: "envelope.badge").font(.system(size: 44)).foregroundStyle(mint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: KSpacing.s) {
                Text("Check your email").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text("We sent a confirmation link to \(model.email). Open it, then come back here.")
                    .font(.kBody).foregroundStyle(.white.opacity(0.72))
            }
            if let message = model.errorMessage { darkError(message) }
            Button { Task { await model.confirmedSignIn(session: session) } } label: { solidButton("I've confirmed, sign in", loading: model.isWorking) }
                .disabled(model.isWorking)
            Button { model.useDifferentEmail() } label: { softButton("Use a different email") }
            Spacer()
        }
        .padding(KSpacing.screenMargin)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0x14 / 255, green: 0x3E / 255, blue: 0x58 / 255), navy], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            Circle().fill(mint.opacity(0.18)).frame(width: 320).blur(radius: 90).offset(x: 130, y: -300)
            if model.awaitingConfirmation { confirmationPanel } else {
            ScrollView {
                VStack(alignment: .leading, spacing: KSpacing.l) {
                    VStack(alignment: .leading, spacing: KSpacing.s) {
                        Text(mode.title).font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text(mode.subtitle).font(.kBody).foregroundStyle(.white.opacity(0.72))
                    }
                    .padding(.bottom, KSpacing.s)

                    if mode == .signUp {
                        darkField("Your name") {
                            TextField("", text: $model.displayName, prompt: Text("Arta Krasniqi").foregroundStyle(.white.opacity(0.35)))
                                .focused($focus, equals: .name)
                                #if os(iOS)
                                .textContentType(.name)
                                #endif
                                .submitLabel(.next)
                                .onSubmit { focus = .email }
                        }
                    }
                    darkField("Email") {
                        TextField("", text: $model.email, prompt: Text("name@example.com").foregroundStyle(.white.opacity(0.35)))
                            .kEmailInput()
                            .focused($focus, equals: .email)
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                    }
                    darkField("Password", footer: mode == .signUp ? "At least 8 characters." : nil) {
                        SecureField("", text: $model.password, prompt: Text("Password").foregroundStyle(.white.opacity(0.35)))
                            #if os(iOS)
                            .textContentType(mode == .signUp ? .newPassword : .password)
                            #endif
                            .focused($focus, equals: .password)
                            .submitLabel(.go)
                            .onSubmit { Task { await model.submit(mode: mode, session: session) } }
                    }

                    if mode == .signIn {
                        Button("Forgot password?") { showingReset = true }
                            .font(.kCallout.weight(.semibold)).foregroundStyle(mint)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }

                    if let message = model.errorMessage { darkError(message) }

                    Button { Task { await model.submit(mode: mode, session: session) } } label: { solidButton(mode.action, loading: model.isWorking) }
                        .disabled(!model.canSubmit(mode: mode) || model.isWorking)
                        .opacity(model.canSubmit(mode: mode) ? 1 : 0.5)
                        .padding(.top, KSpacing.s)

                    HStack(spacing: KSpacing.m) {
                        Rectangle().fill(.white.opacity(0.18)).frame(height: 1)
                        Text("or").font(.kCaption).foregroundStyle(.white.opacity(0.6))
                        Rectangle().fill(.white.opacity(0.18)).frame(height: 1)
                    }
                    // Look only for now: the providers are not set up yet, so a tap just says so.
                    ForEach(["Google", "Microsoft"], id: \.self) { provider in
                        Button { socialNotice = true } label: {
                            HStack(spacing: KSpacing.s) {
                                Text(verbatim: String(provider.prefix(1))).font(.system(.subheadline, design: .rounded, weight: .heavy)).foregroundStyle(navy)
                                    .frame(width: 24, height: 24).background(Circle().fill(.white))
                                Text(provider == "Google" ? "Continue with Google" : "Continue with Microsoft")
                                    .font(.system(.headline, design: .rounded, weight: .semibold))
                            }
                            .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 56)
                            .overlay(Capsule().stroke(.white.opacity(0.28), lineWidth: 1))
                        }
                    }
                    if socialNotice { Text("Google and Microsoft sign-in are coming soon.").font(.kCaption).foregroundStyle(.white.opacity(0.6)) }

                    if environment.mode == .local {
                        Text("Local demo mode: accounts are stored on this device only.")
                            .font(.kCaption).foregroundStyle(.white.opacity(0.55))
                    }
                }
                .padding(KSpacing.screenMargin)
            }
            .scrollDismissesKeyboard(.interactively)
            }
        }
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .tint(.white)
        .kInlineNavigationTitle()
        .onAppear { focus = mode == .signUp ? .name : .email }
        .sheet(isPresented: $showingReset) { ForgotPasswordView(email: model.email) }
    }
}

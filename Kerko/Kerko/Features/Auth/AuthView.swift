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
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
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

    private enum Field { case name, email, password }

    var body: some View {
        KScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: KSpacing.l) {
                    VStack(alignment: .leading, spacing: KSpacing.s) {
                        Text(mode.title).font(.kLargeTitle).foregroundStyle(KColor.textPrimary)
                        Text(mode.subtitle).font(.kBody).foregroundStyle(KColor.textSecondary)
                    }
                    .padding(.bottom, KSpacing.s)

                    if mode == .signUp {
                        KField(title: "Your name") {
                            TextField("Arta Krasniqi", text: $model.displayName)
                                .focused($focus, equals: .name)
                                #if os(iOS)
                                .textContentType(.name)
                                #endif
                                .submitLabel(.next)
                                .onSubmit { focus = .email }
                        }
                    }
                    KField(title: "Email") {
                        TextField("name@example.com", text: $model.email)
                            .kEmailInput()
                            .focused($focus, equals: .email)
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                    }
                    KField(title: "Password", footer: mode == .signUp ? "At least 8 characters." : nil) {
                        SecureField("Password", text: $model.password)
                            #if os(iOS)
                            .textContentType(mode == .signUp ? .newPassword : .password)
                            #endif
                            .focused($focus, equals: .password)
                            .submitLabel(.go)
                            .onSubmit { Task { await model.submit(mode: mode, session: session) } }
                    }

                    if let message = model.errorMessage { ErrorBanner(message: message) }

                    Button(mode.action) { Task { await model.submit(mode: mode, session: session) } }
                        .buttonStyle(.kPrimary(loading: model.isWorking))
                        .disabled(!model.canSubmit(mode: mode) || model.isWorking)
                        .padding(.top, KSpacing.s)

                    if environment.mode == .local {
                        Text("Local demo mode: accounts are stored on this device only.")
                            .font(.kCaption).foregroundStyle(KColor.textSecondary)
                    }
                }
                .padding(KSpacing.screenMargin)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .kInlineNavigationTitle()
        .onAppear { focus = mode == .signUp ? .name : .email }
    }
}

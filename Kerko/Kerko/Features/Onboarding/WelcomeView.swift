import SwiftUI

/// Signed-out landing. One idea per screen: what Kërko does, then the next step.
struct WelcomeView: View {
    @Environment(AppRouter.self) private var router
    @State private var path: [AuthMode] = []

    var body: some View {
        NavigationStack(path: $path) {
            KScreen {
                VStack(alignment: .center, spacing: 0) {
                    Spacer()

                    KMark(size: 64)
                        .padding(.bottom, KSpacing.xl)

                    Text("Request money with one link.")
                        .font(.kLargeTitle)
                        .foregroundStyle(KColor.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, KSpacing.m)

                    Text("Share it anywhere. Your friend pays from their own bank.")
                        .font(.kBody)
                        .foregroundStyle(KColor.textSecondary)
                        .multilineTextAlignment(.center)

                    Spacer()
                    Spacer()

                    VStack(spacing: KSpacing.m) {
                        Button("Create account") { path.append(.signUp) }
                            .buttonStyle(.kPrimary)
                        Button("Sign in") { path.append(.signIn) }
                            .buttonStyle(.kSecondary)
                        Button("I received a payment link") { router.showingPayLinkEntry = true }
                            .font(.kCallout.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    Text("Demo · payments are simulated")
                        .font(.kCaption)
                        .foregroundStyle(KColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, KSpacing.s)
                }
                .padding(.horizontal, KSpacing.screenMargin)
                .padding(.bottom, KSpacing.l)
            }
            .navigationDestination(for: AuthMode.self) { AuthView(mode: $0) }
            .toolbar { ToolbarItem(placement: .primaryAction) { LanguageMenu() } }
            .kInlineNavigationTitle()
        }
    }
}

#Preview {
    WelcomeView()
        .environment(AppRouter())
}

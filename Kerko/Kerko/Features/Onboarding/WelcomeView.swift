import SwiftUI

/// Signed-out landing: a dark brand hero with a sample request card, one headline, two clear actions.
struct WelcomeView: View {
    @Environment(AppRouter.self) private var router
    @State private var path: [AuthMode] = []
    @State private var appeared = false

    private let navy = Color(red: 0x0B / 255, green: 0x22 / 255, blue: 0x33 / 255)
    private let navyLift = Color(red: 0x14 / 255, green: 0x3E / 255, blue: 0x58 / 255)
    private let mint = Color(red: 0x5C / 255, green: 0xD6 / 255, blue: 0xB8 / 255)

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                LinearGradient(colors: [navyLift, navy], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                Circle().fill(mint.opacity(0.22)).frame(width: 340).blur(radius: 90).offset(x: 120, y: -250)

                VStack(spacing: 0) {
                    HStack(spacing: KSpacing.s) {
                        Text("K").font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundStyle(navy)
                            .frame(width: 32, height: 32).background(mint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Text("Kërko").font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(.white)
                        Spacer()
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel("Kërko")

                    cards.frame(maxHeight: .infinity)

                    VStack(alignment: .leading, spacing: KSpacing.s) {
                        Text("Request money with one link.")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundStyle(.white).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Share it anywhere. Your friend pays from their own bank.")
                            .font(.kBody).foregroundStyle(.white.opacity(0.72))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, KSpacing.xl)

                    VStack(spacing: KSpacing.m) {
                        Button { path.append(.signUp) } label: { pill("Create account", fill: .white, text: navy) }
                        Button { path.append(.signIn) } label: { pill("Sign in", fill: .white.opacity(0.14), text: .white) }
                        Button("I received a payment link") { router.showingPayLinkEntry = true }
                            .font(.kCallout.weight(.semibold)).foregroundStyle(mint).frame(minHeight: 44)
                    }
                    Text("Demo · payments are simulated")
                        .font(.kCaption).foregroundStyle(.white.opacity(0.55)).padding(.top, KSpacing.xs)
                }
                .padding(.horizontal, KSpacing.screenMargin)
                .padding(.bottom, KSpacing.m)
                .padding(.top, KSpacing.s)
            }
            .navigationDestination(for: AuthMode.self) { AuthView(mode: $0) }
            .toolbar { ToolbarItem(placement: .primaryAction) { LanguageMenu().tint(.white) } }
            .toolbarColorScheme(.dark, for: .navigationBar)
            .kInlineNavigationTitle()
            .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.8)) { appeared = true } }
        }
    }

    private func pill(_ title: LocalizedStringKey, fill: Color, text: Color) -> some View {
        Text(title).font(.system(.headline, design: .rounded, weight: .semibold)).foregroundStyle(text)
            .frame(maxWidth: .infinity, minHeight: 56).background(fill, in: Capsule())
    }

    /// Decorative sample: a pending request with a "paid" receipt behind it. Not real data.
    private var cards: some View {
        ZStack {
            card(amount: "€12,50", title: "Coffee", status: "Paid", ok: true)
                .rotationEffect(.degrees(6)).offset(x: 34, y: appeared ? 96 : 120).opacity(0.85).scaleEffect(0.92)
            card(amount: "€25,00", title: "Dinner", status: "Pending", ok: false)
                .rotationEffect(.degrees(-4)).offset(x: -14, y: appeared ? -34 : -10)
        }
        .opacity(appeared ? 1 : 0)
        .accessibilityHidden(true)
    }

    private func card(amount: String, title: LocalizedStringKey, status: LocalizedStringKey, ok: Bool) -> some View {
        VStack(alignment: .leading, spacing: KSpacing.m) {
            HStack {
                Text("K").font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    .frame(width: 28, height: 28).background(navy, in: Circle())
                Text(title).font(.kCallout.weight(.semibold)).foregroundStyle(navy)
                Spacer()
                Text(status).font(.kCaption.weight(.semibold))
                    .foregroundStyle(ok ? Color(red: 0x0E / 255, green: 0x7C / 255, blue: 0x4A / 255) : Color(red: 0x9A / 255, green: 0x5B / 255, blue: 0))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background((ok ? Color(red: 0xE2 / 255, green: 0xF5 / 255, blue: 0xEC / 255) : Color(red: 1, green: 0xF1 / 255, blue: 0xD6 / 255)), in: Capsule())
            }
            Text(verbatim: amount).font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(navy)
        }
        .padding(KSpacing.l)
        .frame(width: 270, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
    }
}

#Preview {
    WelcomeView()
        .environment(AppRouter())
}

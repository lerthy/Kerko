import SwiftUI
import Testing
@testable import Kerko

#if os(macOS)
import AppKit

/// Renders key screens (light + dark) to PNG files for visual review. Skipped unless a destination directory is
/// provided:  TEST_RUNNER_KERKO_SNAPSHOT_DIR=/some/dir xcodebuild test -destination 'platform=macOS' ...
/// These are review aids, not pixel-comparison tests.
@MainActor
struct ScreenSnapshotTests {
    private var outputDirectory: URL? {
        ProcessInfo.processInfo.environment["KERKO_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private func render<V: View>(_ name: String, dark: Bool, size: CGSize = CGSize(width: 390, height: 844), @ViewBuilder _ view: @escaping (DemoContext) -> V) async throws {
        guard let outputDirectory else { return }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let context = await DemoContext.make()
        let root = view(context)
            .environment(context.environment).environment(context.session).environment(context.requests).environment(context.groups).environment(context.router)
            .tint(KColor.accent)
            .frame(width: size.width, height: size.height)
            .background(KColor.background)
            .environment(\.colorScheme, dark ? .dark : .light)

        let host = NSHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        window.orderBack(nil)

        // Let `.task` loaders and animations settle.
        try await Task.sleep(for: .milliseconds(1500))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = rep.representation(using: .png, properties: [:])
        try png?.write(to: outputDirectory.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
    }

    @Test(arguments: [false, true])
    func renderScreens(dark: Bool) async throws {
        try await render("01-welcome", dark: dark) { _ in WelcomeView() }
        try await render("02-signup", dark: dark) { _ in NavigationStack { AuthView(mode: .signUp) } }
        try await render("03-home", dark: dark) { _ in HomeView() }
        try await render("04-create", dark: dark) { _ in NavigationStack { CreateRequestForm(model: { let m = CreateRequestViewModel(defaultRecipient: "Arta Krasniqi"); m.amountText = "25"; m.description = "Dinner at Liburnia"; return m }()) } }
        try await render("05-share", dark: dark) { c in NavigationStack { ShareRequestView(request: c.openRequest, isJustCreated: true) } }
        try await render("06-detail-paid", dark: dark) { c in NavigationStack { RequestDetailView(requestID: c.paidRequest.id) } }
        try await render("07-activity", dark: dark) { _ in ActivityView() }
        try await render("14-groups", dark: dark) { _ in GroupsView() }
        try await render("15-group-detail", dark: dark) { c in NavigationStack { GroupDetailView(groupID: c.groups.summaries[0].group.id) } }
        try await render("17-balances", dark: dark) { c in
            DetailHost(context: c) { detail in
                ScrollView { BalancesSection(model: GroupDetailViewModel(groupID: detail.group.id, repository: c.environment.groups), detail: detail).padding(20) }
            }
        }
        try await render("16-add-expense", dark: dark) { c in
            DetailHost(context: c) { AddExpenseView(detail: $0) { _ in true } }
        }
        try await render("08-profile", dark: dark) { _ in ProfileView() }
        try await render("09-checkout-summary", dark: dark) { c in CheckoutFlowView(token: c.openRequest.publicToken) }
        try await render("10-bank-selection", dark: dark) { c in
            LoadedCheckoutHost(context: c) { BankSelectionView(model: $0) }
        }
        try await render("11-mock-bank", dark: dark) { c in
            let checkout = PublicCheckout(token: c.openRequest.publicToken, recipientName: "Arta Krasniqi", amount: .euros(25), description: "Dinner", reference: "KRK-7F3Q9", status: .awaitingPayer, expiresAt: .now.addingTimeInterval(86_400))
            NavigationStack { MockBankAuthorizationView(bank: Bank.demoBanks[0], checkout: checkout, model: CheckoutViewModel(token: c.openRequest.publicToken, repository: c.environment.checkout)) }
        }
        try await render("12-success", dark: dark) { _ in
            let checkout = PublicCheckout(token: "t", recipientName: "Arta Krasniqi", amount: .euros(25), description: "Dinner", reference: "KRK-7F3Q9", status: .succeeded, expiresAt: .now)
            NavigationStack { PaymentSuccessView(checkout: checkout, bank: Bank.demoBanks[0], done: {}) }
        }
        try await render("13-failure", dark: dark) { _ in NavigationStack { PaymentFailureView(checkout: nil, retry: {}, close: {}) } }
    }
}
#endif

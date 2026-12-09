#if DEBUG
import SwiftUI

/// Everything a preview (or snapshot test) needs: an in-memory local backend, a signed-in demo user with realistic
/// synthetic requests (paid, failed, open), and the shared stores.
@MainActor
struct DemoContext {
    let environment: AppEnvironment
    let session: SessionStore
    let requests: RequestsStore
    let groups: GroupsStore
    let router: AppRouter
    /// An open request a payer could still pay.
    let openRequest: PaymentRequest
    let paidRequest: PaymentRequest

    static func make() async -> DemoContext {
        let environment = AppEnvironment.local(storageURL: nil)
        let session = SessionStore(auth: environment.auth)
        let requests = RequestsStore(repository: environment.requests)
        let groups = GroupsStore(repository: environment.groups)
        try? await session.signUp(displayName: "Arta Krasniqi", email: "arta@example.com", password: "preview-password")
        if let backend = environment.localBackend { await SampleData.seed(backend: backend, requester: "Arta Krasniqi") }
        if let backend = environment.localBackend { await SampleData.seedGroup(backend: backend) }
        await requests.refresh()
        await groups.refresh()
        let open = requests.items.first { $0.status == .created } ?? requests.items[0]
        let paid = requests.items.first { $0.status == .succeeded } ?? requests.items[0]
        return DemoContext(environment: environment, session: session, requests: requests, groups: groups, router: AppRouter(),
                              openRequest: open, paidRequest: paid)
    }
}

/// Loads sample data once, then injects the standard environment into `content`.
struct PreviewHost<Content: View>: View {
    @State private var context: DemoContext?
    @ViewBuilder var content: (DemoContext) -> Content

    var body: some View {
        Group {
            if let context {
                content(context)
                    .environment(context.environment)
                    .environment(context.session)
                    .environment(context.requests)
                    .environment(context.groups)
                    .environment(context.router)
                    .tint(KColor.accent)
            } else {
                ProgressView()
            }
        }
        .task { if context == nil { context = await DemoContext.make() } }
    }
}

/// Hosts a `CheckoutViewModel` that has loaded its request and banks, for previews of the later checkout steps.
struct LoadedCheckoutHost<Content: View>: View {
    let context: DemoContext
    @State private var model: CheckoutViewModel
    @ViewBuilder var content: (CheckoutViewModel) -> Content

    init(context: DemoContext, @ViewBuilder content: @escaping (CheckoutViewModel) -> Content) {
        self.context = context
        _model = State(initialValue: CheckoutViewModel(token: context.openRequest.publicToken, repository: context.environment.checkout))
        self.content = content
    }

    var body: some View { content(model).task { await model.load() } }
}

/// Loads the first group's detail for previews of views that take a `GroupDetail`.
struct DetailHost<Content: View>: View {
    let context: DemoContext
    @State private var detail: GroupDetail?
    @ViewBuilder var content: (GroupDetail) -> Content

    var body: some View {
        Group { if let detail { content(detail) } else { ProgressView() } }
            .task { detail = try? await context.environment.groups.detail(groupID: context.groups.summaries[0].group.id) }
    }
}

#Preview("Welcome") { PreviewHost { _ in WelcomeView() } }
#Preview("Home") { PreviewHost { _ in HomeView() } }
#Preview("Home – dark") { PreviewHost { _ in HomeView() }.preferredColorScheme(.dark) }
#Preview("Create request") { PreviewHost { _ in NavigationStack { CreateRequestForm(model: CreateRequestViewModel(defaultRecipient: "Arta Krasniqi")) } } }
#Preview("Share") { PreviewHost { c in NavigationStack { ShareRequestView(request: c.openRequest, isJustCreated: true) } } }
#Preview("Request detail") { PreviewHost { c in NavigationStack { RequestDetailView(requestID: c.paidRequest.id) } } }
#Preview("Activity") { PreviewHost { _ in ActivityView() } }
#Preview("Groups") { PreviewHost { _ in GroupsView() } }
#Preview("Group detail") { PreviewHost { c in NavigationStack { GroupDetailView(groupID: c.groups.summaries[0].group.id) } } }
#Preview("Profile") { PreviewHost { _ in ProfileView() } }
#Preview("Payer checkout") { PreviewHost { c in CheckoutFlowView(token: c.openRequest.publicToken) } }
#Preview("Bank selection") { PreviewHost { c in LoadedCheckoutHost(context: c) { BankSelectionView(model: $0) } } }
#Preview("Sign in") { PreviewHost { _ in NavigationStack { AuthView(mode: .signIn) } } }
#endif

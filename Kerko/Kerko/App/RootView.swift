import SwiftUI

struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionStore.self) private var session
    @Environment(RequestsStore.self) private var requests
    @Environment(GroupsStore.self) private var groups
    @Environment(AppRouter.self) private var router
    @Environment(LanguageStore.self) private var language

    #if DEBUG
    @State private var debugShare: PaymentRequest?
    #endif
    var body: some View {
        @Bindable var router = router
        Group {
            switch session.state {
            case .loading:
                KScreen { ProgressView().controlSize(.large) }
            case .signedOut:
                WelcomeView()
            case .signedIn:
                MainTabView()
            }
        }
        .id(language.choice)
        .kAnimation(.easeInOut(duration: 0.25), value: session.state)
        .task {
            #if DEBUG
            await UITestSupport.prepare(environment)
            // Screenshot helpers: `-KERKO_TAB groups|activity|profile`, `-KERKO_OPEN_FIRST_GROUP`.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-KERKO_TAB"), i + 1 < args.count {
                switch args[i + 1] { case "groups": router.selectedTab = .groups; case "activity": router.selectedTab = .activity; case "profile": router.selectedTab = .profile; default: break }
            }
            if args.contains("-KERKO_OPEN_SHARE") { await requests.refresh(); try? await Task.sleep(for: .seconds(1)); debugShare = requests.items.first }
            if args.contains("-KERKO_OPEN_CREATE") { try? await Task.sleep(for: .seconds(1)); router.showingCreate = true }
            if args.contains("-KERKO_OPEN_FIRST_GROUP") {
                await groups.refresh(); router.selectedTab = .groups; try? await Task.sleep(for: .seconds(1)); router.openGroupID = groups.summaries.first?.group.id
            }
            #endif
            await session.restore()
        }
        .onChange(of: session.state) { _, new in
            if new == .signedOut { requests.reset(); groups.reset(); router.selectedTab = .home }
        }
        #if DEBUG
        .sheet(item: $debugShare) { r in NavigationStack { ShareRequestView(request: r, isJustCreated: true) } }
        #endif
        .kFullScreenCover(item: $router.checkout) { target in
            CheckoutFlowView(token: target.token)
        }
        .sheet(isPresented: $router.showingPayLinkEntry) {
            PayLinkEntryView()
                .presentationDetents([.medium])
        }
    }
}

struct MainTabView: View {
    @Environment(AppRouter.self) private var router
    @Environment(RequestsStore.self) private var requests
    @Environment(GroupsStore.self) private var groups
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var router = router
        // `.tabItem` works on iOS 17+ (the newer `Tab` type needs iOS 18) and still gets the system's current tab bar style.
        TabView(selection: $router.selectedTab) {
            HomeView().tabItem { Label("Home", systemImage: "house") }.tag(AppTab.home)
            GroupsView().tabItem { Label("Groups", systemImage: "person.3") }.tag(AppTab.groups)
            ActivityView().tabItem { Label("Activity", systemImage: "clock.arrow.circlepath") }.tag(AppTab.activity)
            ProfileView().tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(AppTab.profile)
        }
        .sensoryFeedback(.selection, trigger: router.selectedTab)
        // Notices changes made by other people (a request paid, a group expense) while the app is open.
        .task(id: scenePhase) {
            guard scenePhase == .active, !UITestSupport.isActive else { return }
            await Notifier.shared.requestAuthorization()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                await requests.refresh(notify: true)
                await groups.refresh(notify: true)
            }
        }
        .sheet(isPresented: $router.showingCreate) {
            CreateRequestFlow()
        }
        .sheet(item: Binding(get: { router.joinToken.map(JoinTarget.init) }, set: { router.joinToken = $0?.token })) { target in
            JoinGroupView(initialToken: target.token)
        }
    }
}

struct JoinTarget: Identifiable {
    let token: String
    var id: String { token }
}

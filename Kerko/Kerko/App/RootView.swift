import SwiftUI

struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionStore.self) private var session
    @Environment(RequestsStore.self) private var requests
    @Environment(GroupsStore.self) private var groups
    @Environment(AppRouter.self) private var router
    @Environment(LanguageStore.self) private var language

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
            #endif
            await session.restore()
        }
        .onChange(of: session.state) { _, new in
            if new == .signedOut { requests.reset(); groups.reset(); router.selectedTab = .home }
        }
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

    var body: some View {
        @Bindable var router = router
        // `.tabItem` works on iOS 17+ (the newer `Tab` type needs iOS 18) and still gets the system's current tab bar style.
        TabView(selection: $router.selectedTab) {
            HomeView().tabItem { Label("Home", systemImage: "house") }.tag(AppTab.home)
            GroupsView().tabItem { Label("Groups", systemImage: "person.3") }.tag(AppTab.groups)
            ActivityView().tabItem { Label("Activity", systemImage: "clock.arrow.circlepath") }.tag(AppTab.activity)
            ProfileView().tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(AppTab.profile)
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

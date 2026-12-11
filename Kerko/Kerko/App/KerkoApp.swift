import SwiftUI

@main
struct KerkoApp: App {
    @State private var environment: AppEnvironment
    @State private var session: SessionStore
    @State private var requests: RequestsStore
    @State private var groups: GroupsStore
    @State private var router = AppRouter()
    @State private var language = LanguageStore()

    init() {
        Notifier.shared.install()
        let env = AppEnvironment.live()
        _environment = State(initialValue: env)
        _session = State(initialValue: SessionStore(auth: env.auth))
        _requests = State(initialValue: RequestsStore(repository: env.requests))
        _groups = State(initialValue: GroupsStore(repository: env.groups))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment)
                .environment(session)
                .environment(requests)
                .environment(groups)
                .environment(router)
                .environment(language)
                .environment(\.locale, language.locale)
                .tint(KColor.accent)
                .onOpenURL { url in
                    switch environment.links.target(from: url) {
                    case .payment(let token): router.checkout = .init(token: token)
                    case .invite(let token): router.joinToken = token
                    case nil: break
                    }
                }
        }
    }
}

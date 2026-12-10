import Foundation
import Observation

/// Composition root: the one place that decides which backend implementation the app uses.
@Observable
final class AppEnvironment {
    let configuration: AppConfiguration
    let mode: BackendMode
    let auth: any AuthRepository
    let requests: any PaymentRequestRepository
    let checkout: any CheckoutRepository
    let groups: any GroupRepository
    let safety: SafetyStore
    let links: PaymentLinkService
    /// Local mode only: lets demo tooling reach the simulated server. `nil` with Supabase.
    let localBackend: LocalBackend?
    /// Photo attachments. `nil` in local demo mode, where there is no server to hold them.
    let receipts: (any ReceiptService)?
    /// Personal view links for people added by name. `nil` in local demo mode.
    let memberLinks: (any MemberLinkService)?

    init(configuration: AppConfiguration, auth: any AuthRepository, requests: any PaymentRequestRepository,
         checkout: any CheckoutRepository, groups: any GroupRepository, mode: BackendMode, localBackend: LocalBackend?,
         receipts: (any ReceiptService)? = nil, memberLinks: (any MemberLinkService)? = nil, safety: SafetyStore = SafetyStore()) {
        self.configuration = configuration
        self.auth = auth
        self.requests = requests
        self.checkout = checkout
        self.groups = groups
        self.safety = safety
        self.mode = mode
        self.localBackend = localBackend
        self.receipts = receipts
        self.memberLinks = memberLinks
        self.links = PaymentLinkService(baseURL: configuration.publicBaseURL)
    }

    static func live() -> AppEnvironment {
        let configuration = AppConfiguration.load()
        #if DEBUG
        if UITestSupport.isActive { return local(configuration: configuration, storageURL: nil) }
        #endif
        if configuration.backendMode == .supabase,
           let url = configuration.supabaseURL, let key = configuration.supabaseAnonKey {
            let backend = SupabaseBackend(configuration: .init(projectURL: url, anonKey: key))
            return AppEnvironment(configuration: configuration, auth: backend, requests: backend, checkout: backend,
                                  groups: backend, mode: .supabase, localBackend: nil, receipts: backend, memberLinks: backend)
        }
        return local(configuration: configuration, storageURL: LocalBackend.defaultStorageURL())
    }

    static func local(configuration: AppConfiguration = .load(), storageURL: URL?) -> AppEnvironment {
        let backend = LocalBackend(storageURL: storageURL)
        return AppEnvironment(configuration: configuration, auth: backend, requests: backend, checkout: backend,
                              groups: backend, mode: .local, localBackend: backend)
    }
}

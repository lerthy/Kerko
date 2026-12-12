import Foundation
import Observation

/// Authentication state for the whole app.
@Observable
final class SessionStore {
    enum State: Equatable {
        case loading
        case signedOut
        case signedIn(UserProfile)
    }

    private(set) var state: State = .loading
    private let auth: any AuthRepository

    init(auth: any AuthRepository) { self.auth = auth }

    var user: UserProfile? {
        if case .signedIn(let user) = state { user } else { nil }
    }

    func restore() async {
        if let user = await auth.restoreSession() { state = .signedIn(user) } else { state = .signedOut }
    }

    func signUp(displayName: String, email: String, password: String) async throws {
        state = .signedIn(try await auth.signUp(displayName: displayName, email: email, password: password))
    }

    func signIn(email: String, password: String) async throws {
        state = .signedIn(try await auth.signIn(email: email, password: password))
    }

    func requestPasswordReset(email: String, redirectTo: URL) async throws {
        try await auth.requestPasswordReset(email: email, redirectTo: redirectTo)
    }

    func signOut() async {
        await auth.signOut()
        state = .signedOut
    }

    func updateDisplayName(_ name: String) async throws {
        state = .signedIn(try await auth.updateDisplayName(name))
    }

    /// Deletes the account (after the password check and the unsettled-balance checks) and returns to the welcome screen.
    func deleteAccount(password: String) async throws {
        try await auth.deleteAccount(password: password)
        state = .signedOut
    }
}

/// The requester's payment requests. Shared by Home and History so both always agree.
@Observable
final class RequestsStore {
    private(set) var items: [PaymentRequest] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    private(set) var errorMessage: String?

    private let repository: any PaymentRequestRepository

    init(repository: any PaymentRequestRepository) { self.repository = repository }

    /// Bumped by `reset()` so a load that started for the previous account can't write into the next one.
    private var generation = 0

    /// `notify` is true only for the background poll, so what the person just did themselves never pings them.
    func refresh(notify: Bool = false) async {
        let started = generation
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await repository.list()
            guard started == generation else { return }
            if notify && hasLoaded {
                let before = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.status) })
                for r in result where r.status == .succeeded && before[r.id].map({ $0 != .succeeded }) == true {
                    Notifier.shared.post(title: loc("Request paid"), body: "\(r.amount.formatted) · \(r.description.isEmpty ? r.reference : r.description)", id: r.id)
                }
            }
            items = result
            errorMessage = nil
        } catch {
            guard started == generation else { return }
            // Signing out can fire a load with no session; that is not something to show the next person.
            if (error as? KerkoError) != .notAuthenticated { errorMessage = error.localizedDescription }
        }
        hasLoaded = true
    }

    func reset() {
        generation += 1
        items = []
        hasLoaded = false
        errorMessage = nil
    }

    func upsert(_ request: PaymentRequest) {
        if let i = items.firstIndex(where: { $0.id == request.id }) { items[i] = request } else { items.insert(request, at: 0) }
    }

    // MARK: Dashboard figures

    var outstanding: [PaymentRequest] {
        items.filter { [.created, .awaitingPayer, .pending].contains($0.effectiveStatus()) }
    }

    var outstandingTotal: Money {
        Money(minorUnits: outstanding.reduce(0) { $0 + $1.amount.minorUnits })
    }

    func paidToday(calendar: Calendar = .current) -> Money {
        let total = items
            .filter { $0.status == .succeeded && ($0.paidAt.map(calendar.isDateInToday) ?? false) }
            .reduce(0) { $0 + $1.amount.minorUnits }
        return Money(minorUnits: total)
    }

    var recent: [PaymentRequest] { Array(items.prefix(5)) }
}

/// The requester's groups plus the cross-group activity feed. Shared by Home, Groups and Activity.
@Observable
final class GroupsStore {
    private(set) var summaries: [GroupSummary] = []
    private(set) var activity: [GroupActivityItem] = []
    private(set) var hasLoaded = false
    private(set) var errorMessage: String?
    /// True when the backend has no group support yet (an expected state, not a failure to show in red).
    private(set) var isUnavailable = false

    private let repository: any GroupRepository

    init(repository: any GroupRepository) { self.repository = repository }

    private var generation = 0

    func refresh(notify: Bool = false) async {
        let started = generation
        do {
            async let s = repository.summaries()
            async let a = repository.recentActivity(limit: 100)
            let result = try await (s, a)
            guard started == generation else { return }
            if notify && hasLoaded {
                let known = Set(activity.map(\.id))
                let names = Dictionary(uniqueKeysWithValues: result.0.map { ($0.group.id, $0.group.name) })
                for item in result.1.filter({ !known.contains($0.id) && $0.event.type == .expenseAdded }).prefix(3) {
                    Notifier.shared.post(title: names[item.event.groupID] ?? item.groupName, body: item.event.localizedText, id: item.id)
                }
            }
            (summaries, activity) = result
            errorMessage = nil
            isUnavailable = false
        } catch {
            guard started == generation else { return }
            if (error as? KerkoError) != .notAuthenticated {
                isUnavailable = (error as? KerkoError) == .groupsUnavailable
                errorMessage = error.localizedDescription
            }
        }
        hasLoaded = true
    }

    func reset() {
        generation += 1
        summaries = []
        activity = []
        hasLoaded = false
        errorMessage = nil
        isUnavailable = false
    }

    private var active: [GroupSummary] { summaries.filter { !$0.group.isArchived } }

    /// Total others owe me across active groups.
    var owedToMe: Money { Money(minorUnits: active.reduce(0) { $0 + max(0, $1.myNet) }) }
    /// Total I owe others across active groups.
    var iOwe: Money { Money(minorUnits: active.reduce(0) { $0 + max(0, -$1.myNet) }) }
}

enum AppTab: Hashable { case home, groups, activity, profile }

/// Cross-cutting navigation state: deep links and the payer checkout.
@Observable
final class AppRouter {
    var selectedTab: AppTab = .home
    /// A group invite token waiting to be joined (from a link or the join sheet).
    var joinToken: String?
    /// Group the Groups tab should open next.
    var openGroupID: UUID?

    struct CheckoutTarget: Identifiable, Equatable {
        let token: String
        var id: String { token }
    }

    var checkout: CheckoutTarget?
    var showingCreate = false
    var showingPayLinkEntry = false
}

/// Requesters this device has blocked. Stored only on the device; the payer never sees account ids, only an opaque reference.
@Observable
final class SafetyStore {
    struct Blocked: Codable, Identifiable, Hashable {
        var id: String { ref }
        let ref: String
        let name: String
        let date: Date
    }

    private static let key = "kerko.blockedRequesters"
    private let defaults: UserDefaults
    private(set) var blocked: [Blocked]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.blocked = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Blocked].self, from: $0) } ?? []
    }

    func isBlocked(_ ref: String) -> Bool { !ref.isEmpty && blocked.contains { $0.ref == ref } }

    func block(ref: String, name: String) {
        guard !ref.isEmpty, !isBlocked(ref) else { return }
        blocked.append(Blocked(ref: ref, name: name, date: .now))
        save()
    }

    func unblock(ref: String) {
        blocked.removeAll { $0.ref == ref }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(blocked) { defaults.set(data, forKey: Self.key) }
    }
}

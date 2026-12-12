import Foundation

/// Data-layer contracts used by view models. Two implementations exist:
/// `LocalBackend` (offline demo, in-process "server") and the Supabase repositories.
/// Views and view models depend only on these protocols.
nonisolated protocol AuthRepository: Sendable {
    func restoreSession() async -> UserProfile?
    func signUp(displayName: String, email: String, password: String) async throws -> UserProfile
    func signIn(email: String, password: String) async throws -> UserProfile
    func signOut() async
    func updateDisplayName(_ name: String) async throws -> UserProfile
    /// Deletes the account's personal data after checking the password and that nothing is left unsettled.
    func deleteAccount(password: String) async throws
    /// Emails a link that opens `redirectTo` (the website's reset page). Says nothing about whether the account exists.
    func requestPasswordReset(email: String, redirectTo: URL) async throws
}

extension AuthRepository {
    /// The on-device demo backend has no email to send.
    func requestPasswordReset(email: String, redirectTo: URL) async throws {}

    func deleteAccount(password: String) async throws {
        throw KerkoError.server(loc("Deleting an account isn't available on the Supabase backend yet."))
    }
}

nonisolated protocol PaymentRequestRepository: Sendable {
    func list() async throws -> [PaymentRequest]
    func request(id: UUID) async throws -> PaymentRequest
    func create(recipientName: String, amount: Money, description: String, expiresInDays: Int) async throws -> PaymentRequest
    func cancel(id: UUID) async throws
    func events(requestID: UUID) async throws -> [PaymentEvent]
    /// One request per person (same description and expiry), created together. All succeed or none do.
    func createBatch(recipientName: String, description: String, expiresInDays: Int, shares: [BatchShare]) async throws -> [PaymentRequest]
    /// The requester records a refund made outside Kërko. Updates the record only; no money moves.
    func recordRefund(id: UUID) async throws
}

nonisolated struct BatchShare: Sendable, Hashable {
    let label: String
    let amount: Money
}

nonisolated enum BatchLimits {
    static let maxPeople = 20
}

extension PaymentRequestRepository {
    func createBatch(recipientName: String, description: String, expiresInDays: Int, shares: [BatchShare]) async throws -> [PaymentRequest] {
        throw KerkoError.server(loc("Requests to several people aren't available on the Supabase backend yet."))
    }
    func recordRefund(id: UUID) async throws {
        throw KerkoError.server(loc("Recording refunds isn't available on the Supabase backend yet."))
    }
}

/// The public, unauthenticated payer side. Every call is token-scoped.
nonisolated protocol CheckoutRepository: Sendable {
    func banks() async throws -> [Bank]
    func checkout(token: String) async throws -> PublicCheckout
    /// Starts a bank authorization. `idempotencyKey` makes retries and double taps safe.
    func initiate(token: String, bankCode: String, idempotencyKey: String) async throws -> CheckoutSession
    /// Simulation only: the mock bank tells the (mock) provider what the payer decided.
    /// The provider then sends a signed notification to the backend. The client never sets payment status itself.
    func submitMockBankDecision(session: CheckoutSession, decision: MockBankDecision) async throws
    /// A payer reports a request for human review (scam, impersonation, abuse).
    func report(token: String, reason: ReportReason) async throws
}

extension CheckoutRepository {
    func report(token: String, reason: ReportReason) async throws {
        throw KerkoError.server(loc("Reporting isn't available on the Supabase backend yet."))
    }
}

/// Shared expenses. The implementation is the trusted layer: it validates splits, permissions and settlement amounts.
nonisolated protocol GroupRepository: Sendable {
    func summaries() async throws -> [GroupSummary]
    func createGroup(name: String) async throws -> ExpenseGroup
    func detail(groupID: UUID) async throws -> GroupDetail
    func join(inviteToken: String) async throws -> ExpenseGroup
    func addGuest(groupID: UUID, name: String) async throws
    func removeMember(groupID: UUID, memberID: UUID) async throws
    func setAdmin(groupID: UUID, memberID: UUID, isAdmin: Bool) async throws
    func addExpense(groupID: UUID, draft: ExpenseDraft) async throws
    func deleteExpense(expenseID: UUID) async throws
    func updateExpense(expenseID: UUID, draft: ExpenseDraft) async throws
    func recordSettlement(groupID: UUID, from: UUID, to: UUID, amount: Money, note: String) async throws
    func resolveSettlement(settlementID: UUID, confirm: Bool) async throws
    func archive(groupID: UUID, force: Bool) async throws
    func recentActivity(limit: Int) async throws -> [GroupActivityItem]
}

/// Used when the backend has no group support yet (Supabase mode until the group migration + client land).
nonisolated struct UnavailableGroupRepository: GroupRepository {
    private var unavailable: KerkoError { .groupsUnavailable }
    func summaries() async throws -> [GroupSummary] { throw unavailable }
    func createGroup(name: String) async throws -> ExpenseGroup { throw unavailable }
    func detail(groupID: UUID) async throws -> GroupDetail { throw unavailable }
    func join(inviteToken: String) async throws -> ExpenseGroup { throw unavailable }
    func addGuest(groupID: UUID, name: String) async throws { throw unavailable }
    func removeMember(groupID: UUID, memberID: UUID) async throws { throw unavailable }
    func setAdmin(groupID: UUID, memberID: UUID, isAdmin: Bool) async throws { throw unavailable }
    func addExpense(groupID: UUID, draft: ExpenseDraft) async throws { throw unavailable }
    func deleteExpense(expenseID: UUID) async throws { throw unavailable }
    func updateExpense(expenseID: UUID, draft: ExpenseDraft) async throws { throw unavailable }
    func recordSettlement(groupID: UUID, from: UUID, to: UUID, amount: Money, note: String) async throws { throw unavailable }
    func resolveSettlement(settlementID: UUID, confirm: Bool) async throws { throw unavailable }
    func archive(groupID: UUID, force: Bool) async throws { throw unavailable }
    func recentActivity(limit: Int) async throws -> [GroupActivityItem] { throw unavailable }
}

nonisolated enum BackendMode: String, Sendable {
    case local
    case supabase

    var title: String { self == .local ? loc("Local demo") : "Supabase" }
}

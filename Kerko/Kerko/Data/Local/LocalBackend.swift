import Foundation

/// Offline demo backend. It behaves like the real server: the app never mutates payment status directly,
/// it only submits intents, and status changes only through **verified provider notifications**.
///
/// DEMO ONLY: passwords are salted+hashed with SHA-256 for convenience. A real backend uses Supabase Auth.
actor LocalBackend: AuthRepository, PaymentRequestRepository, CheckoutRepository, GroupRepository {
    private struct StoredUser: Codable {
        var profile: UserProfile
        var salt: String
        var passwordHash: String
    }

    private struct Snapshot: Codable {
        var users: [UUID: StoredUser] = [:]
        var currentUserID: UUID?
        var ledger = LedgerState()
        /// Optional so snapshots saved before groups existed still load.
        var groups: GroupLedger?
        var reports: [RequestReport]?
    }

    private var snapshot: Snapshot
    private var engine: PaymentEngine
    private var groupEngine: GroupEngine
    private var signInLimiter = RateLimiter(capacity: 5, refillPerSecond: 1.0 / 180)     // 5 tries, then 1 per 3 minutes
    private var lookupLimiter = RateLimiter(capacity: 60, refillPerSecond: 5)
    private var initiateLimiter = RateLimiter(capacity: 10, refillPerSecond: 0.2)
    private let provider: MockPaymentProvider
    private let storageURL: URL?
    private let clock: @Sendable () -> Date

    /// - Parameters:
    ///   - storageURL: JSON file for persistence; `nil` keeps everything in memory (tests, previews).
    ///   - webhookSecret: shared by the local "server" and the mock provider; random per launch by default.
    init(storageURL: URL? = nil, webhookSecret: Data? = nil, clock: @escaping @Sendable () -> Date = { .now }) {
        self.storageURL = storageURL
        self.clock = clock
        let secret = webhookSecret ?? Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        self.provider = MockPaymentProvider(webhookSecret: secret)

        var loaded = Snapshot()
        if let storageURL, let data = try? Data(contentsOf: storageURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let decoded = try? decoder.decode(Snapshot.self, from: data) { loaded = decoded }
        }
        self.snapshot = loaded
        self.engine = PaymentEngine(state: loaded.ledger)
        self.groupEngine = GroupEngine(ledger: loaded.groups ?? GroupLedger())
    }

    static func defaultStorageURL() -> URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return base.appendingPathComponent("kerko-local-demo.json")
    }

    // MARK: Auth

    func restoreSession() async -> UserProfile? {
        guard let id = snapshot.currentUserID else { return nil }
        return snapshot.users[id]?.profile
    }

    func signUp(displayName: String, email: String, password: String) async throws -> UserProfile {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let mail = Self.normalize(email)
        guard !name.isEmpty else { throw KerkoError.invalidInput(loc("Enter your name.")) }
        guard Self.isValidEmail(mail) else { throw KerkoError.invalidInput(loc("Enter a valid email address.")) }
        guard password.count >= 8 else { throw KerkoError.invalidInput(loc("Use a password with at least 8 characters.")) }
        guard !snapshot.users.values.contains(where: { $0.profile.email == mail }) else { throw KerkoError.emailAlreadyRegistered }

        let salt = UUID().uuidString
        let profile = UserProfile(id: UUID(), displayName: name, email: mail, createdAt: clock())
        snapshot.users[profile.id] = StoredUser(profile: profile, salt: salt, passwordHash: PasswordHasher.hash(password, salt: salt))
        snapshot.currentUserID = profile.id
        persist()
        return profile
    }

    func signIn(email: String, password: String) async throws -> UserProfile {
        let mail = Self.normalize(email)
        try signInLimiter.check("signin:\(mail)", now: clock())
        guard let user = snapshot.users.values.first(where: { $0.profile.email == mail }) else {
            // Hash anyway so unknown emails take as long as wrong passwords.
            _ = PasswordHasher.hash(password, salt: "unknown-user")
            throw KerkoError.invalidCredentials
        }
        let result = PasswordHasher.verify(password, salt: user.salt, stored: user.passwordHash)
        guard result.ok else { throw KerkoError.invalidCredentials }
        signInLimiter.reset("signin:\(mail)")
        if result.needsUpgrade { snapshot.users[user.profile.id]?.passwordHash = PasswordHasher.hash(password, salt: user.salt) }
        snapshot.currentUserID = user.profile.id
        persist()
        return user.profile
    }

    func deleteAccount(password: String) async throws {
        let id = try currentUserID()
        guard let user = snapshot.users[id], PasswordHasher.verify(password, salt: user.salt, stored: user.passwordHash).ok else {
            throw KerkoError.invalidCredentials
        }
        let now = clock()
        sweep()
        let mine = engine.state.requests.values.filter { $0.requesterID == id }
        if mine.contains(where: { r in engine.state.attempts.values.contains { $0.requestID == r.id && $0.status == .pending } }) {
            throw KerkoError.conflict(loc("A payment is still in progress. Try again when it finishes."))
        }
        let blockers = groupEngine.deletionBlockers(userID: id)
        if let first = blockers.first { throw KerkoError.conflict(first) }

        // Close what is still open, leave groups, and erase the profile. Payment records stay (anonymously
        // linked) because they may be needed for audit and disputes; see the privacy page.
        for request in mine where !request.status.isTerminal && request.status != .succeeded {
            try? engine.cancelRequest(id: request.id, requesterID: id, now: now)
        }
        var copy = groupEngine
        copy.eraseUser(userID: id, displayName: user.profile.displayName, now: now)
        groupEngine = copy
        snapshot.users[id] = nil
        snapshot.currentUserID = nil
        persist()
    }

    func signOut() async {
        snapshot.currentUserID = nil
        persist()
    }

    func updateDisplayName(_ name: String) async throws -> UserProfile {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw KerkoError.invalidInput(loc("Enter your name.")) }
        let id = try currentUserID()
        snapshot.users[id]?.profile.displayName = trimmed
        persist()
        guard let profile = snapshot.users[id]?.profile else { throw KerkoError.notAuthenticated }
        return profile
    }

    // MARK: Payment requests (authenticated requester)

    func list() async throws -> [PaymentRequest] {
        let id = try currentUserID()
        sweep()
        return engine.state.requests.values.filter { $0.requesterID == id }.sorted { $0.createdAt > $1.createdAt }
    }

    func request(id: UUID) async throws -> PaymentRequest {
        let owner = try currentUserID()
        sweep()
        guard let r = engine.state.requests[id], r.requesterID == owner else { throw KerkoError.notFound }
        return r
    }

    func create(recipientName: String, amount: Money, description: String, expiresInDays: Int) async throws -> PaymentRequest {
        let owner = try currentUserID()
        let request = try engine.createRequest(
            requesterID: owner, recipientName: recipientName, amount: amount,
            description: description, expiresInDays: expiresInDays, now: clock()
        )
        persist()
        return request
    }

    func createBatch(recipientName: String, description: String, expiresInDays: Int, shares: [BatchShare]) async throws -> [PaymentRequest] {
        let owner = try currentUserID()
        guard !shares.isEmpty else { throw KerkoError.invalidInput(loc("Add at least one person.")) }
        guard shares.count <= BatchLimits.maxPeople else {
            throw KerkoError.invalidInput(loc("You can ask up to \(BatchLimits.maxPeople) people at once."))
        }
        let now = clock()
        let batch = UUID()
        var copy = engine                       // all or nothing: a bad row leaves the ledger untouched
        var created: [PaymentRequest] = []
        for share in shares {
            let label = share.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty, label.count <= RequestLimits.maximumRecipientLength else {
                throw KerkoError.invalidInput(loc("Enter each person's name (up to \(RequestLimits.maximumRecipientLength) characters)."))
            }
            created.append(try copy.createRequest(requesterID: owner, recipientName: recipientName, amount: share.amount,
                                                  description: description, expiresInDays: expiresInDays,
                                                  payerLabel: label, batchID: batch, now: now))
        }
        engine = copy
        persist()
        return created
    }

    func recordRefund(id: UUID) async throws {
        let owner = try currentUserID()
        try engine.recordRefund(id: id, requesterID: owner, now: clock())
        persist()
    }

    func cancel(id: UUID) async throws {
        let owner = try currentUserID()
        let open = engine.state.attempts.values.filter { $0.requestID == id && $0.status == .awaitingPayer }
        try engine.cancelRequest(id: id, requesterID: owner, now: clock())
        persist()
        for attempt in open { try? await provider.cancelSession(providerReference: attempt.providerReference) }
    }

    func events(requestID: UUID) async throws -> [PaymentEvent] {
        let owner = try currentUserID()
        guard let r = engine.state.requests[requestID], r.requesterID == owner else { throw KerkoError.notFound }
        return engine.events(forRequest: requestID)
    }

    // MARK: Checkout (public, token scoped)

    func banks() async throws -> [Bank] { Bank.demoBanks }

    func checkout(token: String) async throws -> PublicCheckout {
        try lookupLimiter.check("checkout:\(token)", now: clock())
        guard SecureToken.isWellFormed(token) else { throw KerkoError.notFound }
        sweep()
        guard let checkout = engine.publicCheckout(token: token, now: clock()) else { throw KerkoError.notFound }
        return checkout
    }

    func initiate(token: String, bankCode: String, idempotencyKey: String) async throws -> CheckoutSession {
        try initiateLimiter.check("initiate:\(token)", now: clock())
        guard Bank.demoBanks.contains(where: { $0.code == bankCode }) else { throw KerkoError.invalidInput(loc("Choose a bank from the list.")) }
        guard !idempotencyKey.isEmpty, idempotencyKey.count <= 100 else { throw KerkoError.invalidInput(loc("Missing idempotency key.")) }

        let request = try engine.validatePayable(token: token, now: clock())
        if let existing = engine.existingAttempt(requestID: request.id, idempotencyKey: idempotencyKey) {
            return Self.session(for: existing)
        }
        // Provider call is idempotent per key, so a concurrent duplicate resolves to the same reference.
        let session = try await provider.createInitiationSession(InitiationInput(
            requestID: request.id, amount: request.amount, reference: request.reference,
            beneficiaryName: request.recipientName, bankCode: bankCode, idempotencyKey: idempotencyKey
        ))
        // Actor re-entrancy: another call may have stored the attempt while we awaited.
        if let existing = engine.existingAttempt(requestID: request.id, idempotencyKey: idempotencyKey) {
            return Self.session(for: existing)
        }
        let attempt = try engine.recordAttempt(
            request: request, bankCode: bankCode, providerID: provider.id, session: session,
            idempotencyKey: idempotencyKey, now: clock()
        )
        persist()
        return Self.session(for: attempt)
    }

    func submitMockBankDecision(session: CheckoutSession, decision: MockBankDecision) async throws {
        let states: [ProviderPaymentState] = decision == .approve ? [.pending, .succeeded] : [.failed]
        for state in states {
            let (body, headers) = try await provider.makeSignedNotification(
                providerReference: session.providerReference, state: state, now: clock()
            )
            // In production the provider POSTs this to the webhook endpoint; here we call it in-process.
            try await receiveProviderNotification(body: body, headers: headers)
        }
    }

    func report(token: String, reason: ReportReason) async throws {
        try lookupLimiter.check("report:\(token)", now: clock())
        guard SecureToken.isWellFormed(token), let request = engine.request(forToken: token) else { throw KerkoError.notFound }
        var reports = snapshot.reports ?? []
        // One report per reason per request is enough for a reviewer; ignore exact repeats.
        if !reports.contains(where: { $0.requestID == request.id && $0.reason == reason }) {
            reports.append(RequestReport(id: UUID(), requestID: request.id, reason: reason, createdAt: clock()))
        }
        snapshot.reports = reports
        persist()
    }

    /// For review tooling and tests.
    func reports() -> [RequestReport] { snapshot.reports ?? [] }

    // MARK: Webhook endpoint (server side)

    /// Equivalent of `POST /webhooks/pisp/mock`. Verifies authenticity, then applies the event idempotently.
    @discardableResult
    func receiveProviderNotification(body: Data, headers: [String: String]) async throws -> ProviderEventOutcome {
        let event = try provider.verifyNotification(body: body, headers: headers, now: clock())
        let outcome = try engine.applyProviderEvent(event, providerID: provider.id, now: clock())
        persist()
        return outcome
    }

    // MARK: Groups (trusted layer: every rule lives in GroupEngine)

    private func groupActor() throws -> GroupActor {
        let id = try currentUserID()
        guard let profile = snapshot.users[id]?.profile else { throw KerkoError.notAuthenticated }
        return GroupActor(userID: id, displayName: profile.displayName)
    }

    /// Runs a mutation atomically: a failed validation leaves the ledger untouched.
    private func mutateGroups<T>(_ body: (inout GroupEngine, GroupActor) throws -> T) throws -> T {
        let actor = try groupActor()
        var copy = groupEngine
        let result = try body(&copy, actor)
        groupEngine = copy
        persist()
        return result
    }

    func summaries() async throws -> [GroupSummary] { groupEngine.summaries(actor: try groupActor()) }

    func createGroup(name: String) async throws -> ExpenseGroup {
        let now = clock()
        return try mutateGroups { try $0.createGroup(name: name, actor: $1, now: now) }
    }

    func detail(groupID: UUID) async throws -> GroupDetail { try groupEngine.detail(groupID: groupID, actor: try groupActor()) }

    func join(inviteToken: String) async throws -> ExpenseGroup {
        let now = clock()
        return try mutateGroups { try $0.join(inviteToken: inviteToken, actor: $1, now: now) }
    }

    func addGuest(groupID: UUID, name: String) async throws {
        let now = clock()
        try mutateGroups { _ = try $0.addGuest(groupID: groupID, name: name, actor: $1, now: now) }
    }

    func removeMember(groupID: UUID, memberID: UUID) async throws {
        let now = clock()
        try mutateGroups { try $0.removeMember(groupID: groupID, memberID: memberID, actor: $1, now: now) }
    }

    func setAdmin(groupID: UUID, memberID: UUID, isAdmin: Bool) async throws {
        try mutateGroups { try $0.setAdmin(groupID: groupID, memberID: memberID, isAdmin: isAdmin, actor: $1) }
    }

    func addExpense(groupID: UUID, draft: ExpenseDraft) async throws {
        let now = clock()
        try mutateGroups { _ = try $0.addExpense(groupID: groupID, draft: draft, actor: $1, now: now) }
    }

    func updateExpense(expenseID: UUID, draft: ExpenseDraft) async throws {
        let now = clock()
        try mutateGroups { _ = try $0.updateExpense(expenseID: expenseID, draft: draft, actor: $1, now: now) }
    }

    func deleteExpense(expenseID: UUID) async throws {
        let now = clock()
        try mutateGroups { try $0.deleteExpense(expenseID: expenseID, actor: $1, now: now) }
    }

    func recordSettlement(groupID: UUID, from: UUID, to: UUID, amount: Money, note: String) async throws {
        let now = clock()
        try mutateGroups { _ = try $0.recordSettlement(groupID: groupID, from: from, to: to, amount: amount, note: note, actor: $1, now: now) }
    }

    func resolveSettlement(settlementID: UUID, confirm: Bool) async throws {
        let now = clock()
        try mutateGroups { try $0.resolveSettlement(settlementID: settlementID, confirm: confirm, actor: $1, now: now) }
    }

    func archive(groupID: UUID, force: Bool) async throws {
        let now = clock()
        try mutateGroups { try $0.archive(groupID: groupID, actor: $1, force: force, now: now) }
    }

    func recentActivity(limit: Int) async throws -> [GroupActivityItem] {
        groupEngine.recentEvents(actor: try groupActor(), limit: limit)
    }

    // MARK: Testing / diagnostics

    /// Server-side view of the ledger. Used by tests and diagnostics only.
    func ledgerSnapshot() -> LedgerState { engine.state }

    func mockNotification(providerReference: String, state: ProviderPaymentState) async throws -> (body: Data, headers: [String: String]) {
        try await provider.makeSignedNotification(providerReference: providerReference, state: state, now: clock())
    }

    // MARK: Private

    private func currentUserID() throws -> UUID {
        guard let id = snapshot.currentUserID, snapshot.users[id] != nil else { throw KerkoError.notAuthenticated }
        return id
    }

    private func sweep() {
        engine.expireOverdueRequests(now: clock())
    }

    private func persist() {
        snapshot.ledger = engine.state
        snapshot.groups = groupEngine.ledger
        guard let storageURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: storageURL, options: [.atomic, .completeFileProtection])
        }
    }

    private static func session(for attempt: PaymentAttempt) -> CheckoutSession {
        CheckoutSession(attemptID: attempt.id, providerReference: attempt.providerReference,
                        bankCode: attempt.bankCode, authorizationURL: attempt.authorizationURL)
    }

    private static func normalize(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func isValidEmail(_ email: String) -> Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !parts[1].hasPrefix(".") && !parts[1].hasSuffix(".") && !email.contains(" ")
    }

}

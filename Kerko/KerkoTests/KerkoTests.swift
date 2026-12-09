import Foundation
import Testing
@testable import Kerko

// MARK: - Money

struct MoneyTests {
    @Test(arguments: [
        ("25", 2500), ("25,5", 2550), ("25.50", 2550), ("0,99", 99), (".5", 50), ("1 250,00", 125_000), ("€12", 1200), ("  7  ", 700),
    ])
    func parsesValidInput(input: String, cents: Int) {
        #expect(Money.parse(input)?.minorUnits == cents)
    }

    @Test(arguments: ["", "abc", "-5", "1,234.50", "25.555", "1.2.3", "12e3", ",", "€"])
    func rejectsInvalidInput(input: String) {
        #expect(Money.parse(input) == nil)
    }

    @Test func plainStringAndFormatting() {
        #expect(Money.euros(25).plainString == "25.00")
        #expect(Money(minorUnits: 1205).plainString == "12.05")
        #expect(Money.euros(25).formatted.contains("25"))
        #expect(Money.euros(25).formatted.contains("€"))
    }
}

// MARK: - State machine

struct StatusTransitionTests {
    @Test func allowedTransitions() {
        #expect(PaymentStatus.created.canTransition(to: .awaitingPayer))
        #expect(PaymentStatus.awaitingPayer.canTransition(to: .pending))
        #expect(PaymentStatus.awaitingPayer.canTransition(to: .succeeded))
        #expect(PaymentStatus.pending.canTransition(to: .succeeded))
        #expect(PaymentStatus.pending.canTransition(to: .failed))
        #expect(PaymentStatus.failed.canTransition(to: .awaitingPayer), "a payer may retry after failure")
        #expect(PaymentStatus.succeeded.canTransition(to: .refunded))
    }

    @Test func forbiddenTransitions() {
        #expect(!PaymentStatus.created.canTransition(to: .succeeded), "cannot be paid without an attempt")
        #expect(!PaymentStatus.succeeded.canTransition(to: .failed))
        #expect(!PaymentStatus.succeeded.canTransition(to: .cancelled))
        #expect(!PaymentStatus.pending.canTransition(to: .cancelled), "in-flight payments can't be cancelled")
        #expect(!PaymentStatus.pending.canTransition(to: .expired))
        #expect(!PaymentStatus.expired.canTransition(to: .awaitingPayer))
        #expect(!PaymentStatus.cancelled.canTransition(to: .succeeded))
        #expect(!PaymentStatus.refunded.canTransition(to: .succeeded))
    }

    @Test func terminalStatesHaveNoExits() {
        for status in [PaymentStatus.cancelled, .expired, .refunded] {
            #expect(status.isTerminal)
        }
        #expect(!PaymentStatus.succeeded.isTerminal) // can still be refunded
    }

    @Test func noStatusTransitionsToItself() {
        for status in PaymentStatus.allCases { #expect(!status.canTransition(to: status)) }
    }

    @Test func attemptStatesAreForwardOnly() {
        #expect(AttemptStatus.awaitingPayer.canTransition(to: .pending))
        #expect(!AttemptStatus.succeeded.canTransition(to: .failed))
        #expect(!AttemptStatus.failed.canTransition(to: .succeeded))
        #expect(AttemptStatus.pending.requestStatus == .pending)
    }
}

// MARK: - Webhook signatures

struct WebhookSignerTests {
    let secret = Data("test-secret".utf8)
    let body = Data(#"{"hello":"world"}"#.utf8)
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func acceptsValidSignature() throws {
        let header = WebhookSigner.sign(body: body, secret: secret, timestamp: now)
        try WebhookSigner.verify(header: header, body: body, secret: secret, now: now)
    }

    /// Same vector is asserted by the Edge Function tests (supabase/functions/_shared/shared.test.ts):
    /// proves the Swift and TypeScript implementations are interoperable.
    @Test func matchesTypeScriptKnownVector() {
        let header = WebhookSigner.sign(body: body, secret: secret, timestamp: now)
        #expect(header == "t=1800000000,v1=f17d38696945217fb332f6df4f97d49864a20216b43186e288c8f48d4b2f80bd")
    }

    @Test func rejectsTamperedBody() {
        let header = WebhookSigner.sign(body: body, secret: secret, timestamp: now)
        #expect(throws: KerkoError.signatureInvalid) {
            try WebhookSigner.verify(header: header, body: Data(#"{"hello":"evil"}"#.utf8), secret: secret, now: now)
        }
    }

    @Test func rejectsWrongSecretMissingAndMalformedHeaders() {
        let header = WebhookSigner.sign(body: body, secret: secret, timestamp: now)
        #expect(throws: KerkoError.signatureInvalid) { try WebhookSigner.verify(header: header, body: body, secret: Data("other".utf8), now: now) }
        #expect(throws: KerkoError.signatureInvalid) { try WebhookSigner.verify(header: nil, body: body, secret: secret, now: now) }
        #expect(throws: KerkoError.signatureInvalid) { try WebhookSigner.verify(header: "garbage", body: body, secret: secret, now: now) }
        #expect(throws: KerkoError.signatureInvalid) { try WebhookSigner.verify(header: "t=1,v1=zz", body: body, secret: secret, now: now) }
    }

    @Test func rejectsReplayedOldAndFutureTimestamps() {
        let header = WebhookSigner.sign(body: body, secret: secret, timestamp: now)
        #expect(throws: KerkoError.signatureInvalid) {
            try WebhookSigner.verify(header: header, body: body, secret: secret, now: now.addingTimeInterval(301))
        }
        #expect(throws: KerkoError.signatureInvalid) {
            try WebhookSigner.verify(header: header, body: body, secret: secret, now: now.addingTimeInterval(-301))
        }
    }
}

// MARK: - Links

struct PaymentLinkTests {
    let service = PaymentLinkService(baseURL: URL(string: "https://pay.example.test")!)

    @Test func tokensAreUnguessableAndUnique() {
        let tokens = (0..<200).map { _ in SecureToken.generate() }
        #expect(Set(tokens).count == 200)
        #expect(tokens.allSatisfy { $0.count == 32 && SecureToken.isWellFormed($0) })
    }

    @Test func referencesLookRight() {
        let reference = SecureToken.reference()
        #expect(reference.hasPrefix("KRK-") && reference.count == 9)
    }

    @Test func roundTripsAndParsesAllForms() {
        let token = SecureToken.generate()
        let link = service.link(forToken: token)
        #expect(link.absoluteString == "https://pay.example.test/r/\(token)")
        #expect(service.token(from: link) == token)
        #expect(service.token(from: link.absoluteString) == token)
        #expect(service.token(from: service.appLink(forToken: token)) == token)
        #expect(service.token(from: "  \(token)  ") == token)
        #expect(service.token(from: "Please pay: \(link.absoluteString)") == nil || service.token(from: "Please pay: \(link.absoluteString)") == token)
    }

    @Test(arguments: ["", "hello", "https://pay.example.test/r/short", "https://pay.example.test/x/abc", "kerko://pay/", "../../etc/passwd"])
    func rejectsGarbage(input: String) {
        #expect(service.token(from: input) == nil)
    }

    @Test func qrCodeGenerates() {
        #expect(QRCodeGenerator.cgImage(for: "https://pay.example.test/r/abc") != nil)
    }
}

// MARK: - Backend / payment flow

/// Mutable clock for deterministic time travel in tests.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) { current = start }
    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
}

struct PaymentFlowTests {
    let clock = TestClock()
    let secret = Data("unit-test-webhook-secret".utf8)
    var bank: String { Bank.demoBanks[0].code }

    func makeBackend() -> LocalBackend {
        let clock = clock
        return LocalBackend(storageURL: nil, webhookSecret: secret, clock: { clock.now })
    }

    func signedUpBackend(email: String = "a@example.com") async throws -> LocalBackend {
        let backend = makeBackend()
        _ = try await backend.signUp(displayName: "Arta Krasniqi", email: email, password: "correct horse")
        return backend
    }

    @Test func fullDemonstrationFlow() async throws {
        let backend = try await signedUpBackend()

        // 1-2. User A creates a €25 request; a unique token exists.
        let request = try await backend.create(recipientName: "Arta Krasniqi", amount: .euros(25), description: "Dinner", expiresInDays: 7)
        #expect(request.status == .created)
        #expect(request.amount.minorUnits == 2500)
        #expect(SecureToken.isWellFormed(request.publicToken))

        // 4-5. User B (no account needed) opens the link and sees recipient, amount, description.
        let checkout = try await backend.checkout(token: request.publicToken)
        #expect(checkout.recipientName == "Arta Krasniqi")
        #expect(checkout.amount == .euros(25))
        #expect(checkout.description == "Dinner")
        #expect(checkout.isPayable)

        // 6. Selects a simulated bank.
        let session = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k1")
        #expect(try await backend.request(id: request.id).status == .awaitingPayer)

        // Without a provider notification nothing is paid, no matter what the client does.
        #expect(try await backend.checkout(token: request.publicToken).status == .awaitingPayer)

        // 7-10. Mock bank approves → signed webhook → verified → request updates.
        try await backend.submitMockBankDecision(session: session, decision: .approve)
        let paid = try await backend.request(id: request.id)
        #expect(paid.status == .succeeded)
        #expect(paid.paidAt != nil)

        // 11. Requester sees the audit trail.
        let events = try await backend.events(requestID: request.id)
        #expect(events.contains { $0.type == .statusChanged && $0.toStatus == .succeeded && $0.source == "provider" })
        #expect(events.first?.type == .requestCreated)
    }

    @Test func declinedPaymentFailsAndCanBeRetried() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(10), description: "", expiresInDays: 7)
        let first = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k1")
        try await backend.submitMockBankDecision(session: first, decision: .decline)
        #expect(try await backend.request(id: request.id).status == .failed)

        // Retry with a new idempotency key creates a new attempt.
        let second = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k2")
        #expect(second.attemptID != first.attemptID)
        #expect(try await backend.request(id: request.id).status == .awaitingPayer)
        try await backend.submitMockBankDecision(session: second, decision: .approve)
        #expect(try await backend.request(id: request.id).status == .succeeded)
    }

    @Test func initiationIsIdempotent() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(10), description: "", expiresInDays: 7)
        async let a = backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "same")
        async let b = backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "same")
        let (s1, s2) = try await (a, b)
        #expect(s1.attemptID == s2.attemptID)
        #expect(s1.providerReference == s2.providerReference)
        let attempts = await backend.ledgerSnapshot().attempts.values.filter { $0.requestID == request.id }
        #expect(attempts.count == 1)
    }

    @Test func forgedTamperedAndReplayedNotificationsAreRejected() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "", expiresInDays: 7)
        let session = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k")
        let (body, headers) = try await backend.mockNotification(providerReference: session.providerReference, state: .succeeded)

        // Forged signature.
        await #expect(throws: KerkoError.signatureInvalid) {
            try await backend.receiveProviderNotification(body: body, headers: [WebhookSigner.headerName: "t=1800000000,v1=" + String(repeating: "0", count: 64)])
        }
        // Tampered body (e.g. attacker changes status after signing).
        let tampered = Data(String(decoding: body, as: UTF8.self).replacingOccurrences(of: "amount_minor\":2500", with: "amount_minor\":1").utf8)
        await #expect(throws: KerkoError.signatureInvalid) { try await backend.receiveProviderNotification(body: tampered, headers: headers) }
        // No headers.
        await #expect(throws: KerkoError.signatureInvalid) { try await backend.receiveProviderNotification(body: body, headers: [:]) }
        // Replay after the tolerance window.
        clock.advance(600)
        await #expect(throws: KerkoError.signatureInvalid) { try await backend.receiveProviderNotification(body: body, headers: headers) }

        #expect(try await backend.request(id: request.id).status == .awaitingPayer, "nothing above may change status")
    }

    @Test func duplicateNotificationIsHarmless() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "", expiresInDays: 7)
        let session = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k")
        let (body, headers) = try await backend.mockNotification(providerReference: session.providerReference, state: .succeeded)

        let first = try await backend.receiveProviderNotification(body: body, headers: headers)
        let second = try await backend.receiveProviderNotification(body: body, headers: headers)
        #expect(first == .applied(.succeeded))
        #expect(second == .duplicate)

        let events = try await backend.events(requestID: request.id)
        #expect(events.filter { $0.type == .statusChanged && $0.toStatus == .succeeded }.count == 1)
        #expect(events.contains { $0.type == .duplicateEventIgnored })
    }

    @Test func outOfOrderNotificationDoesNotRegress() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "", expiresInDays: 7)
        let session = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k")
        let succeeded = try await backend.mockNotification(providerReference: session.providerReference, state: .succeeded)
        let late = try await backend.mockNotification(providerReference: session.providerReference, state: .pending)
        try await backend.receiveProviderNotification(body: succeeded.body, headers: succeeded.headers)
        let outcome = try await backend.receiveProviderNotification(body: late.body, headers: late.headers)
        #expect(outcome == .ignoredStale)
        #expect(try await backend.request(id: request.id).status == .succeeded)
    }

    @Test func amountMismatchIsRejectedAndLogged() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "", expiresInDays: 7)
        let session = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k")

        // A correctly signed notification that reports the wrong amount.
        let payload = MockNotificationPayload(eventID: "evt_x", providerReference: session.providerReference, status: .succeeded,
                                              amountMinor: 100, currency: "EUR", occurredAt: clock.now)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let body = try encoder.encode(payload)
        let headers = [WebhookSigner.headerName: WebhookSigner.sign(body: body, secret: secret, timestamp: clock.now)]

        await #expect(throws: KerkoError.amountMismatch) { try await backend.receiveProviderNotification(body: body, headers: headers) }
        #expect(try await backend.request(id: request.id).status == .awaitingPayer)
        let events = try await backend.events(requestID: request.id)
        #expect(events.contains { $0.type == .providerEventRejected && $0.detail.contains("Amount mismatch") })
    }

    @Test func unknownProviderReferenceIsRejected() async throws {
        let backend = try await signedUpBackend()
        let payload = MockNotificationPayload(eventID: "evt_y", providerReference: "mock_unknown", status: .succeeded,
                                              amountMinor: 100, currency: "EUR", occurredAt: clock.now)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let body = try encoder.encode(payload)
        let headers = [WebhookSigner.headerName: WebhookSigner.sign(body: body, secret: secret, timestamp: clock.now)]
        await #expect(throws: KerkoError.notFound) { try await backend.receiveProviderNotification(body: body, headers: headers) }
    }

    @Test func lateSuccessAfterCancellationNeedsReconciliation() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "", expiresInDays: 7)
        let session = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k")
        let (body, headers) = try await backend.mockNotification(providerReference: session.providerReference, state: .succeeded)

        try await backend.cancel(id: request.id)
        let outcome = try await backend.receiveProviderNotification(body: body, headers: headers)
        #expect(outcome == .ignoredStale)
        #expect(try await backend.request(id: request.id).status == .cancelled)
        let events = try await backend.events(requestID: request.id)
        #expect(events.contains { $0.detail.contains("RECONCILIATION REQUIRED") })
    }

    @Test func cannotCancelWhileBankPaymentIsInFlight() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "", expiresInDays: 7)
        let session = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k")
        let pending = try await backend.mockNotification(providerReference: session.providerReference, state: .pending)
        try await backend.receiveProviderNotification(body: pending.body, headers: pending.headers)
        #expect(try await backend.request(id: request.id).status == .pending)
        await #expect(throws: KerkoError.self) { try await backend.cancel(id: request.id) }
    }

    @Test func paidRequestCannotBePaidAgainOrCancelled() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "", expiresInDays: 7)
        let session = try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k")
        try await backend.submitMockBankDecision(session: session, decision: .approve)
        await #expect(throws: KerkoError.self) { try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k2") }
        await #expect(throws: KerkoError.self) { try await backend.cancel(id: request.id) }
        #expect(try await backend.checkout(token: request.publicToken).isPayable == false)
    }

    @Test func expiredRequestsCannotBePaid() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "", expiresInDays: 1)
        clock.advance(2 * 86_400)
        let checkout = try await backend.checkout(token: request.publicToken)
        #expect(checkout.status == .expired)
        await #expect(throws: KerkoError.self) { try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k") }
        #expect(try await backend.request(id: request.id).status == .expired)
    }

    @Test func cancelledRequestCannotBePaid() async throws {
        let backend = try await signedUpBackend()
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "", expiresInDays: 7)
        try await backend.cancel(id: request.id)
        await #expect(throws: KerkoError.self) { try await backend.initiate(token: request.publicToken, bankCode: bank, idempotencyKey: "k") }
    }

    @Test func invalidInputIsRejected() async throws {
        let backend = try await signedUpBackend()
        await #expect(throws: KerkoError.self) { try await backend.create(recipientName: "A", amount: Money(minorUnits: 10), description: "", expiresInDays: 7) }
        await #expect(throws: KerkoError.self) { try await backend.create(recipientName: "A", amount: .euros(1_001), description: "", expiresInDays: 7) }
        await #expect(throws: KerkoError.self) { try await backend.create(recipientName: "  ", amount: .euros(5), description: "", expiresInDays: 7) }
        await #expect(throws: KerkoError.self) { try await backend.create(recipientName: "A", amount: .euros(5), description: String(repeating: "x", count: 141), expiresInDays: 7) }
        await #expect(throws: KerkoError.self) { try await backend.create(recipientName: "A", amount: .euros(5), description: "", expiresInDays: 99) }
        let request = try await backend.create(recipientName: "A", amount: .euros(5), description: "", expiresInDays: 7)
        await #expect(throws: KerkoError.self) { try await backend.initiate(token: request.publicToken, bankCode: "NOT_A_BANK", idempotencyKey: "k") }
        await #expect(throws: KerkoError.notFound) { try await backend.checkout(token: "nope") }
    }

    // MARK: Auth & isolation

    @Test func usersCannotSeeEachOthersRequests() async throws {
        let backend = makeBackend()
        _ = try await backend.signUp(displayName: "Alice", email: "alice@example.com", password: "password-1")
        let aliceRequest = try await backend.create(recipientName: "Alice", amount: .euros(5), description: "", expiresInDays: 7)
        await backend.signOut()
        _ = try await backend.signUp(displayName: "Bob", email: "bob@example.com", password: "password-2")

        #expect(try await backend.list().isEmpty)
        await #expect(throws: KerkoError.notFound) { try await backend.request(id: aliceRequest.id) }
        await #expect(throws: KerkoError.notFound) { try await backend.events(requestID: aliceRequest.id) }
        await #expect(throws: KerkoError.notFound) { try await backend.cancel(id: aliceRequest.id) }
        // The public link still works for anyone holding the token.
        #expect(try await backend.checkout(token: aliceRequest.publicToken).recipientName == "Alice")
    }

    @Test func authRulesAreEnforced() async throws {
        let backend = makeBackend()
        await #expect(throws: KerkoError.notAuthenticated) { try await backend.list() }
        await #expect(throws: KerkoError.notAuthenticated) { try await backend.create(recipientName: "A", amount: .euros(5), description: "", expiresInDays: 7) }
        await #expect(throws: KerkoError.self) { try await backend.signUp(displayName: "A", email: "not-an-email", password: "password-1") }
        await #expect(throws: KerkoError.self) { try await backend.signUp(displayName: "A", email: "a@example.com", password: "short") }
        _ = try await backend.signUp(displayName: "A", email: "a@example.com", password: "password-1")
        await #expect(throws: KerkoError.emailAlreadyRegistered) { try await backend.signUp(displayName: "A", email: "A@Example.com", password: "password-1") }
        await backend.signOut()
        await #expect(throws: KerkoError.invalidCredentials) { try await backend.signIn(email: "a@example.com", password: "wrong-password") }
        let user = try await backend.signIn(email: "A@example.com", password: "password-1")
        #expect(user.displayName == "A")
    }

    @Test func dataSurvivesRestart() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kerko-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = clock
        let first = LocalBackend(storageURL: url, webhookSecret: secret, clock: { clock.now })
        _ = try await first.signUp(displayName: "A", email: "a@example.com", password: "password-1")
        let request = try await first.create(recipientName: "A", amount: .euros(25), description: "Dinner", expiresInDays: 7)

        let second = LocalBackend(storageURL: url, webhookSecret: secret, clock: { clock.now })
        #expect(await second.restoreSession()?.email == "a@example.com")
        #expect(try await second.list().map(\.id) == [request.id])
        #expect(try await second.checkout(token: request.publicToken).description == "Dinner")
    }
}

// MARK: - Checkout view model (payer journey)

@MainActor
struct CheckoutViewModelTests {
    func makeFixture() async throws -> (LocalBackend, PaymentRequest) {
        let backend = LocalBackend(storageURL: nil, webhookSecret: Data("vm-secret".utf8))
        _ = try await backend.signUp(displayName: "Arta", email: "a@example.com", password: "password-1")
        let request = try await backend.create(recipientName: "Arta", amount: .euros(25), description: "Dinner", expiresInDays: 7)
        return (backend, request)
    }

    @Test func approvedPaymentEndsInServerVerifiedSuccess() async throws {
        let (backend, request) = try await makeFixture()
        let model = CheckoutViewModel(token: request.publicToken, repository: backend, pollAttempts: 3, pollInterval: .milliseconds(1))
        await model.load()
        #expect(model.step == .summary)
        model.continueToBanks()
        await model.select(bank: Bank.demoBanks[1])
        #expect(model.step == .authorizing)
        await model.submitMockDecision(.approve)
        #expect(model.step == .succeeded)
        #expect(try await backend.request(id: request.id).status == .succeeded)
    }

    @Test func declinedPaymentShowsFailureThenAllowsRetry() async throws {
        let (backend, request) = try await makeFixture()
        let model = CheckoutViewModel(token: request.publicToken, repository: backend, pollAttempts: 3, pollInterval: .milliseconds(1))
        await model.load()
        await model.select(bank: Bank.demoBanks[0])
        await model.submitMockDecision(.decline)
        #expect(model.step == .failed)
        model.retryAfterFailure()
        #expect(model.step == .banks)
        await model.select(bank: Bank.demoBanks[0])
        await model.submitMockDecision(.approve)
        #expect(model.step == .succeeded)
    }

    @Test func invalidTokenShowsUnavailable() async throws {
        let (backend, _) = try await makeFixture()
        let model = CheckoutViewModel(token: SecureToken.generate(), repository: backend)
        await model.load()
        guard case .unavailable = model.step else { Issue.record("expected unavailable, got \(model.step)"); return }
    }

    @Test func paidRequestShowsUnavailableToLaterVisitors() async throws {
        let (backend, request) = try await makeFixture()
        let session = try await backend.initiate(token: request.publicToken, bankCode: Bank.demoBanks[0].code, idempotencyKey: "k")
        try await backend.submitMockBankDecision(session: session, decision: .approve)
        let model = CheckoutViewModel(token: request.publicToken, repository: backend)
        await model.load()
        guard case .unavailable(let message) = model.step else { Issue.record("expected unavailable"); return }
        #expect(message.contains("already been paid"))
    }
}

// MARK: - Store & view-model logic

@MainActor
struct CreateRequestViewModelTests {
    @Test func validatesAmountInline() {
        let model = CreateRequestViewModel(defaultRecipient: "Arta")
        #expect(!model.canSubmit)
        model.amountText = "25,50"
        #expect(model.canSubmit && model.amount == Money(minorUnits: 2550))
        model.amountText = "0,10"
        #expect(!model.canSubmit && model.amountHint != nil)
        model.amountText = "5000"
        #expect(!model.canSubmit && model.amountHint != nil)
        model.amountText = "abc"
        #expect(!model.canSubmit)
        model.amountText = "10"
        model.recipientName = "   "
        #expect(!model.canSubmit)
    }
}

struct ConfigurationTests {
    @Test func defaultsToLocalModeWithoutCredentials() {
        let config = AppConfiguration.load(bundle: Bundle(for: TestClock.self), environment: [:])
        #expect(config.backendMode == .local)
    }

    @Test func switchesToSupabaseWhenConfigured() {
        let config = AppConfiguration.load(bundle: Bundle(for: TestClock.self),
                                           environment: ["SUPABASE_URL": "https://x.supabase.co", "SUPABASE_ANON_KEY": "anon"])
        #expect(config.backendMode == .supabase)
    }

    @Test func parsesPostgresTimestamps() {
        #expect(SupabaseDate.parse("2026-11-10T14:23:33.123456+00:00") != nil)
        #expect(SupabaseDate.parse("2026-11-10T14:23:33+00:00") != nil)
        #expect(SupabaseDate.parse("2026-11-10T14:23:33.5Z") != nil)
        #expect(SupabaseDate.parse("yesterday") == nil)
    }
}

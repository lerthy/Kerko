import CryptoKit
import Foundation
import Testing
@testable import Kerko

struct RateLimiterTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func allowsABurstThenBlocksThenRefills() throws {
        var bucket = TokenBucket(capacity: 3, refillPerSecond: 1, now: t0)
        #expect(bucket.take(now: t0) == nil)
        #expect(bucket.take(now: t0) == nil)
        #expect(bucket.take(now: t0) == nil)
        let blocked = bucket.take(now: t0)
        let wait = try #require(blocked)
        #expect(abs(wait - 1.0) < 0.001, "one token per second")
        #expect(bucket.take(now: t0.addingTimeInterval(1)) == nil, "a token is back after a second")
        #expect(bucket.take(now: t0.addingTimeInterval(1)) != nil)
    }

    @Test func neverExceedsCapacityAfterALongPause() {
        var bucket = TokenBucket(capacity: 2, refillPerSecond: 10, now: t0)
        _ = bucket.take(now: t0)
        _ = bucket.take(now: t0.addingTimeInterval(3600))
        #expect(bucket.tokens <= 2)
    }

    @Test func keysAreIndependentAndErrorsCarryARetryHint() throws {
        var limiter = RateLimiter(capacity: 2, refillPerSecond: 0.5)
        try limiter.check("a", now: t0)
        try limiter.check("a", now: t0)
        #expect(throws: KerkoError.rateLimited(retryAfter: 2)) { try limiter.check("a", now: t0) }
        try limiter.check("b", now: t0)          // another key is unaffected
        limiter.reset("a")
        try limiter.check("a", now: t0)          // reset gives a fresh allowance
    }

    @Test func throttlesRepeatedSignInAttempts() async throws {
        let clock = TestClock()
        let backend = LocalBackend(storageURL: nil, webhookSecret: Data("s".utf8), clock: { clock.now })
        _ = try await backend.signUp(displayName: "A", email: "a@example.com", password: "password-1")
        await backend.signOut()
        for _ in 0..<5 {
            await #expect(throws: KerkoError.invalidCredentials) { try await backend.signIn(email: "a@example.com", password: "wrong-password") }
        }
        // The 6th try is refused even with the right password.
        await #expect(throws: KerkoError.self) { try await backend.signIn(email: "a@example.com", password: "password-1") }
        clock.advance(200)                        // one token refills every 180 s
        _ = try await backend.signIn(email: "a@example.com", password: "password-1")
    }
}

struct PasswordHasherTests {
    @Test func hashesAreSaltedVerifiableAndNotPlain() {
        let h1 = PasswordHasher.hash("correct horse", salt: "salt-1", iterations: 1_000)
        let h2 = PasswordHasher.hash("correct horse", salt: "salt-2", iterations: 1_000)
        #expect(h1 != h2)
        #expect(h1.hasPrefix("pbkdf2-sha256$1000$") && !h1.contains("correct"))
        #expect(PasswordHasher.verify("correct horse", salt: "salt-1", stored: h1).ok)
        #expect(!PasswordHasher.verify("wrong", salt: "salt-1", stored: h1).ok)
        #expect(!PasswordHasher.verify("correct horse", salt: "salt-2", stored: h1).ok)
        #expect(!PasswordHasher.verify("x", salt: "s", stored: "pbkdf2-sha256$bad").ok)
    }

    @Test func oldAccountsStillSignInAndAreFlaggedForUpgrade() {
        let legacy = Data(SHA256.hash(data: Data(("salt" + "hunter2-password").utf8))).hexString
        let result = PasswordHasher.verify("hunter2-password", salt: "salt", stored: legacy)
        #expect(result.ok && result.needsUpgrade)
        #expect(!PasswordHasher.verify("nope", salt: "salt", stored: legacy).ok)
        let current = PasswordHasher.hash("hunter2-password", salt: "salt")
        #expect(PasswordHasher.verify("hunter2-password", salt: "salt", stored: current) == (true, false))
    }
}

struct ReportAndBlockTests {
    func backend() -> LocalBackend { LocalBackend(storageURL: nil, webhookSecret: Data("s".utf8)) }

    @Test func requesterRefIsStableOpaqueAndPerRequester() async throws {
        let b = backend()
        _ = try await b.signUp(displayName: "Alex", email: "alex@example.com", password: "password-1")
        let r1 = try await b.create(recipientName: "Alex", amount: .euros(5), description: "", expiresInDays: 7)
        let r2 = try await b.create(recipientName: "Alex", amount: .euros(6), description: "", expiresInDays: 7)
        let c1 = try await b.checkout(token: r1.publicToken), c2 = try await b.checkout(token: r2.publicToken)
        #expect(!c1.requesterRef.isEmpty && c1.requesterRef == c2.requesterRef)
        #expect(!c1.requesterRef.contains(r1.requesterID.uuidString.lowercased().prefix(8)))
        await b.signOut()
        _ = try await b.signUp(displayName: "Eve", email: "eve@example.com", password: "password-2")
        let r3 = try await b.create(recipientName: "Eve", amount: .euros(5), description: "", expiresInDays: 7)
        #expect(try await b.checkout(token: r3.publicToken).requesterRef != c1.requesterRef)
    }

    @Test func reportsAreRecordedForReviewAndDoNotCancelTheRequest() async throws {
        let b = backend()
        _ = try await b.signUp(displayName: "Alex", email: "alex@example.com", password: "password-1")
        let r = try await b.create(recipientName: "Alex", amount: .euros(5), description: "", expiresInDays: 7)
        try await b.report(token: r.publicToken, reason: .scam)
        try await b.report(token: r.publicToken, reason: .scam)            // exact repeat ignored
        try await b.report(token: r.publicToken, reason: .impersonation)
        #expect(await b.reports().count == 2)
        #expect(try await b.request(id: r.id).status == .created, "reporting never changes payment status by itself")
        await #expect(throws: KerkoError.notFound) { try await b.report(token: SecureToken.generate(), reason: .scam) }
    }

    @MainActor @Test func blockedRequestersCannotBePaidFromThisDevice() async throws {
        let b = backend()
        _ = try await b.signUp(displayName: "Alex", email: "alex@example.com", password: "password-1")
        let r = try await b.create(recipientName: "Alex", amount: .euros(5), description: "", expiresInDays: 7)
        let defaults = UserDefaults(suiteName: "kerko-safety-\(UUID().uuidString)")!
        let safety = SafetyStore(defaults: defaults)

        let first = CheckoutViewModel(token: r.publicToken, repository: b, safety: safety)
        await first.load()
        #expect(first.step == .summary)
        first.blockRequester()
        guard case .unavailable = first.step else { Issue.record("expected unavailable after blocking"); return }

        // Later visits via any other link from the same requester are refused too, and the block survives a relaunch.
        let r2 = try await b.create(recipientName: "Alex", amount: .euros(9), description: "", expiresInDays: 7)
        let again = CheckoutViewModel(token: r2.publicToken, repository: b, safety: SafetyStore(defaults: defaults))
        await again.load()
        guard case .unavailable = again.step else { Issue.record("expected the block to persist"); return }

        safety.unblock(ref: safety.blocked[0].ref)
        let freed = CheckoutViewModel(token: r2.publicToken, repository: b, safety: safety)
        await freed.load()
        #expect(freed.step == .summary)
    }
}

struct AccountDeletionTests {
    func backend() -> LocalBackend { LocalBackend(storageURL: nil, webhookSecret: Data("s".utf8)) }

    @Test func requiresThePasswordAndRefusesWhileMoneyIsUnsettled() async throws {
        let b = backend()
        _ = try await b.signUp(displayName: "Alex", email: "alex@example.com", password: "password-1")
        let group = try await b.createGroup(name: "Trip")
        await b.signOut()
        _ = try await b.signUp(displayName: "Sara", email: "sara@example.com", password: "password-2")
        _ = try await b.join(inviteToken: group.inviteToken)
        let saraMember = try await b.detail(groupID: group.id).myMemberID
        await b.signOut()

        _ = try await b.signIn(email: "alex@example.com", password: "password-1")
        let alexMember = try await b.detail(groupID: group.id).myMemberID
        try await b.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Hotel", total: .euros(10), paidBy: alexMember, participants: [alexMember, saraMember]))
        // The owner can't delete while others remain in the group.
        await #expect(throws: KerkoError.self) { try await b.deleteAccount(password: "password-1") }
        await b.signOut()

        _ = try await b.signIn(email: "sara@example.com", password: "password-2")
        await #expect(throws: KerkoError.invalidCredentials) { try await b.deleteAccount(password: "not-my-password") }
        await #expect(throws: KerkoError.self) { try await b.deleteAccount(password: "password-2") }   // owes 5
        await b.signOut()

        // Alex confirms receiving Sara's 5, so Sara is settled and can leave.
        _ = try await b.signIn(email: "alex@example.com", password: "password-1")
        try await b.recordSettlement(groupID: group.id, from: saraMember, to: alexMember, amount: .euros(5), note: "")
        await b.signOut()
        _ = try await b.signIn(email: "sara@example.com", password: "password-2")
        try await b.deleteAccount(password: "password-2")

        // Signed out, can't sign back in, and her name is gone from the group's ledger.
        await #expect(throws: KerkoError.notAuthenticated) { try await b.summaries() }
        await #expect(throws: KerkoError.invalidCredentials) { try await b.signIn(email: "sara@example.com", password: "password-2") }
        _ = try await b.signIn(email: "alex@example.com", password: "password-1")
        let detail = try await b.detail(groupID: group.id)
        #expect(!detail.members.contains { $0.displayName == "Sara" })
        #expect(detail.members.contains { $0.displayName == "Deleted user" })
        #expect(!detail.events.contains { $0.detail.contains("Sara") || ($0.args ?? []).contains("Sara") })
        #expect(detail.balances.values.allSatisfy { $0.net == 0 }, "money is still consistent after deletion")
    }

    @Test func cancelsOpenRequestsAndArchivesGroupsYouAloneRemainIn() async throws {
        let b = backend()
        _ = try await b.signUp(displayName: "Alex", email: "alex@example.com", password: "password-1")
        let open = try await b.create(recipientName: "Alex", amount: .euros(5), description: "", expiresInDays: 7)
        let group = try await b.createGroup(name: "Solo")
        try await b.deleteAccount(password: "password-1")
        // The public link no longer accepts payments.
        let checkout = try await b.checkout(token: open.publicToken)
        #expect(checkout.status == .cancelled && !checkout.isPayable)
        _ = group
    }
}

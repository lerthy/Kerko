import Foundation
import Testing
@testable import Kerko

struct BatchRequestTests {
    func backend() -> LocalBackend { LocalBackend(storageURL: nil, webhookSecret: Data("s".utf8)) }

    @Test func createsOneLinkPerPersonAllOrNothing() async throws {
        let b = backend()
        _ = try await b.signUp(displayName: "Arta", email: "arta@example.com", password: "password-1")
        let shares = [BatchShare(label: "Dren", amount: .euros(10)), BatchShare(label: "Elira", amount: .euros(10)), BatchShare(label: "Besa", amount: .euros(10))]
        let made = try await b.createBatch(recipientName: "Arta", description: "Dinner", expiresInDays: 7, shares: shares)
        #expect(made.count == 3)
        #expect(Set(made.map(\.publicToken)).count == 3, "every person gets a different link")
        #expect(Set(made.compactMap(\.batchID)).count == 1)
        #expect(made.map { $0.payerLabel ?? "" } == ["Dren", "Elira", "Besa"])
        #expect(try await b.list().count == 3)

        // One bad row (blank name) rejects the whole batch and leaves nothing behind.
        let bad = [BatchShare(label: "Ok", amount: .euros(5)), BatchShare(label: "  ", amount: .euros(5))]
        await #expect(throws: KerkoError.self) { try await b.createBatch(recipientName: "Arta", description: "", expiresInDays: 7, shares: bad) }
        #expect(try await b.list().count == 3)
        await #expect(throws: KerkoError.self) { try await b.createBatch(recipientName: "Arta", description: "", expiresInDays: 7, shares: []) }
        let tooMany = (0...BatchLimits.maxPeople).map { BatchShare(label: "P\($0)", amount: .euros(1)) }
        await #expect(throws: KerkoError.self) { try await b.createBatch(recipientName: "Arta", description: "", expiresInDays: 7, shares: tooMany) }
    }

    @Test func eachPersonPaysTheirOwnLinkIndependently() async throws {
        let b = backend()
        _ = try await b.signUp(displayName: "Arta", email: "arta@example.com", password: "password-1")
        let made = try await b.createBatch(recipientName: "Arta", description: "", expiresInDays: 7,
                                           shares: [BatchShare(label: "Dren", amount: .euros(10)), BatchShare(label: "Elira", amount: .euros(10))])
        let session = try await b.initiate(token: made[0].publicToken, bankCode: Bank.demoBanks[0].code, idempotencyKey: "k")
        try await b.submitMockBankDecision(session: session, decision: .approve)
        #expect(try await b.request(id: made[0].id).status == .succeeded)
        #expect(try await b.request(id: made[1].id).status == .created, "the other person's request is untouched")
    }

    @MainActor @Test func formSplitsATotalExactlyAndValidatesNames() {
        let model = CreateRequestViewModel(defaultRecipient: "Arta")
        model.multiple = true
        model.amountText = "10"
        model.payersText = "Dren, Elira, Besa"
        model.batchMode = .splitTotal
        let shares = model.batchShares ?? []
        #expect(shares.map(\.amount.minorUnits) == [334, 333, 333])
        #expect(shares.reduce(0) { $0 + $1.amount.minorUnits } == 1000, "the total is exact")
        #expect(model.canSubmit && model.batchShares == model.batchShares)   // stable between renders

        model.batchMode = .sameEach
        #expect(model.batchShares?.map(\.amount.minorUnits) == [1000, 1000, 1000])

        model.payersText = "Dren"
        #expect(model.batchHint != nil && !model.canSubmit, "needs at least two people")
        model.payersText = "Dren, dren"
        #expect(model.hasDuplicatePayerNames && !model.canSubmit)
        model.payersText = "Çlirim, Clirim"
        #expect(model.hasDuplicatePayerNames, "names that differ only by diacritics are treated as the same person")
        model.payersText = "A, B"
        model.amountText = "0,60"
        model.batchMode = .splitTotal
        #expect(model.batchHint != nil, "each share must still reach the minimum amount")
    }
}

struct RefundRecordTests {
    @Test func onlyPaidRequestsCanHaveARefundRecordedAndItIsLabelledUnverified() async throws {
        let b = LocalBackend(storageURL: nil, webhookSecret: Data("s".utf8))
        _ = try await b.signUp(displayName: "Arta", email: "arta@example.com", password: "password-1")
        let r = try await b.create(recipientName: "Arta", amount: .euros(10), description: "", expiresInDays: 7)
        await #expect(throws: KerkoError.self) { try await b.recordRefund(id: r.id) }       // not paid yet
        let session = try await b.initiate(token: r.publicToken, bankCode: Bank.demoBanks[0].code, idempotencyKey: "k")
        try await b.submitMockBankDecision(session: session, decision: .approve)
        try await b.recordRefund(id: r.id)
        #expect(try await b.request(id: r.id).status == .refunded)
        let events = try await b.events(requestID: r.id)
        let last = try #require(events.last)
        #expect(last.source == "requester" && last.localizedText.contains("doesn't move or verify"))
        await #expect(throws: KerkoError.self) { try await b.recordRefund(id: r.id) }       // already refunded
    }

    @Test func otherUsersCannotRecordARefund() async throws {
        let b = LocalBackend(storageURL: nil, webhookSecret: Data("s".utf8))
        _ = try await b.signUp(displayName: "Arta", email: "arta@example.com", password: "password-1")
        let r = try await b.create(recipientName: "Arta", amount: .euros(10), description: "", expiresInDays: 7)
        let s = try await b.initiate(token: r.publicToken, bankCode: Bank.demoBanks[0].code, idempotencyKey: "k")
        try await b.submitMockBankDecision(session: s, decision: .approve)
        await b.signOut()
        _ = try await b.signUp(displayName: "Eve", email: "eve@example.com", password: "password-2")
        await #expect(throws: KerkoError.notFound) { try await b.recordRefund(id: r.id) }
    }
}

struct ExpenseEditTests {
    let owner = GroupActor(userID: UUID(), displayName: "Alex")
    let sara = GroupActor(userID: UUID(), displayName: "Sara")

    func trip() throws -> (GroupEngine, ExpenseGroup, UUID, UUID) {
        var e = GroupEngine()
        let g = try e.createGroup(name: "Trip", actor: owner)
        try e.join(inviteToken: g.inviteToken, actor: sara)
        return (e, g, e.member(of: g.id, userID: owner.userID)!.id, e.member(of: g.id, userID: sara.userID)!.id)
    }

    @Test func editRecomputesSharesAndKeepsTotalsExact() throws {
        var (e, g, a, s) = try trip()
        let x = try e.addExpense(groupID: g.id, draft: ExpenseDraft(title: "Dinner", total: .euros(30), paidBy: a, participants: [a, s]), actor: owner)
        #expect(e.balances(for: g.id)[s]?.net == -1500)

        // The bill was actually 50, and Sara had the expensive dish: 10 / 40.
        let edited = try e.updateExpense(expenseID: x.id, draft: ExpenseDraft(title: "Dinner & drinks", total: .euros(50), paidBy: a, method: .amounts, values: [a: 1000, s: 4000]), actor: owner)
        #expect(edited.id == x.id && edited.shares == [a: 1000, s: 4000] && edited.createdAt == x.createdAt)
        #expect(e.balances(for: g.id)[s]?.net == -4000)
        #expect(e.balances(for: g.id).values.reduce(0) { $0 + $1.net } == 0)
        #expect(e.ledger.events.contains { $0.type == .expenseEdited && $0.localizedText.contains("Dinner & drinks") })
    }

    @Test func editIsValidatedAndPermissioned() throws {
        var (e, g, a, s) = try trip()
        let x = try e.addExpense(groupID: g.id, draft: ExpenseDraft(title: "Taxi", total: .euros(12), paidBy: a, participants: [a, s]), actor: owner)
        // Sara didn't add it and isn't an admin.
        #expect(throws: KerkoError.self) { try e.updateExpense(expenseID: x.id, draft: ExpenseDraft(title: "Taxi", total: .euros(1), paidBy: a, participants: [a]), actor: sara) }
        // Bad splits are rejected and the original stays untouched.
        #expect(throws: KerkoError.self) { try e.updateExpense(expenseID: x.id, draft: ExpenseDraft(title: "Taxi", total: .euros(12), paidBy: a, method: .amounts, values: [a: 100]), actor: owner) }
        #expect(e.ledger.expenses[x.id]?.total == .euros(12))
        #expect(throws: KerkoError.notFound) { try e.updateExpense(expenseID: UUID(), draft: ExpenseDraft(title: "x", total: .euros(1), paidBy: a, participants: [a]), actor: owner) }
        // Archived groups are read-only.
        try e.archive(groupID: g.id, actor: owner, force: true)
        #expect(throws: KerkoError.self) { try e.updateExpense(expenseID: x.id, draft: ExpenseDraft(title: "Taxi", total: .euros(12), paidBy: a, participants: [a, s]), actor: owner) }
    }

    @MainActor @Test func formPrefillsFromAnExistingExpense() throws {
        var (e, g, a, s) = try trip()
        let equal = try e.addExpense(groupID: g.id, draft: ExpenseDraft(title: "Eq", total: .euros(10), paidBy: s, participants: [a, s]), actor: owner)
        let custom = try e.addExpense(groupID: g.id, draft: ExpenseDraft(title: "Cu", total: .euros(10), paidBy: a, method: .amounts, values: [a: 300, s: 700]), actor: owner)
        let members = e.activeMembers(g.id)
        let m1 = AddExpenseViewModel(members: members, me: a, editing: equal)
        #expect(m1.method == .equal && m1.paidBy == s && m1.included == [a, s] && m1.title == "Eq" && m1.total == .euros(10))
        let m2 = AddExpenseViewModel(members: members, me: a, editing: custom)
        #expect(m2.method == .amounts && m2.values == [a: 300, s: 700])
        if case .success(let shares)? = m2.preview { #expect(shares == [a: 300, s: 700]) } else { Issue.record("prefilled edit should be valid") }
    }
}

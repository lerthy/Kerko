import Foundation
import Testing
@testable import Kerko

/// Deterministic pseudo-random numbers so property tests are reproducible.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

private func ids(_ n: Int) -> [UUID] { (0..<n).map { _ in UUID() } }

// MARK: - Splitting

struct SplitCalculatorTests {
    @Test func equalSplitDistributesRemainderAndSumsExactly() throws {
        let people = ids(3)
        let shares = try SplitCalculator.equal(total: Money(minorUnits: 1000), participants: people)
        #expect(shares.values.reduce(0, +) == 1000)
        #expect(shares.values.sorted() == [333, 333, 334])
    }

    @Test func equalSplitRotationChangesWhoPaysTheExtraCent() throws {
        let people = ids(3)
        let a = try SplitCalculator.equal(total: Money(minorUnits: 1000), participants: people, rotation: 0)
        let b = try SplitCalculator.equal(total: Money(minorUnits: 1000), participants: people, rotation: 1)
        #expect(a != b)
        #expect(a.values.reduce(0, +) == 1000 && b.values.reduce(0, +) == 1000)
    }

    @Test func equalSplitIgnoresDuplicatesAndRejectsEmpty() throws {
        let p = UUID()
        #expect(try SplitCalculator.equal(total: .euros(10), participants: [p, p]) == [p: 1000])
        #expect(throws: SplitError.noParticipants) { try SplitCalculator.equal(total: .euros(10), participants: []) }
        #expect(throws: SplitError.invalidTotal) { try SplitCalculator.equal(total: Money(minorUnits: 0), participants: [p]) }
    }

    @Test func customAmountsMustMatchTotal() throws {
        let (a, b, c) = (UUID(), UUID(), UUID())
        let ok = try SplitCalculator.amounts(total: .euros(30), amounts: [a: 1000, b: 2000, c: 0])
        #expect(ok == [a: 1000, b: 2000], "zero share means excluded")
        #expect(throws: SplitError.amountsDoNotMatch(expected: 3000, actual: 2900)) {
            try SplitCalculator.amounts(total: .euros(30), amounts: [a: 1000, b: 1900])
        }
        #expect(throws: SplitError.negativeShare) { try SplitCalculator.amounts(total: .euros(30), amounts: [a: 4000, b: -1000]) }
        #expect(throws: SplitError.noParticipants) { try SplitCalculator.amounts(total: .euros(30), amounts: [a: 0]) }
    }

    @Test func percentagesUseLargestRemainderAndNeverLoseACent() throws {
        let (a, b, c) = (UUID(), UUID(), UUID())
        // 33.33% x3 = 99.99% -> invalid; 33.34 + 33.33 + 33.33 = 100 is valid.
        #expect(throws: SplitError.percentagesDoNotTotal100(basisPoints: 9999)) {
            try SplitCalculator.percentages(total: .euros(10), basisPoints: [a: 3333, b: 3333, c: 3333])
        }
        let shares = try SplitCalculator.percentages(total: Money(minorUnits: 1000), basisPoints: [a: 3334, b: 3333, c: 3333])
        #expect(shares.values.reduce(0, +) == 1000)
        #expect(shares[a] == 334 && shares[b] == 333 && shares[c] == 333)

        let uneven = try SplitCalculator.percentages(total: Money(minorUnits: 101), basisPoints: [a: 5000, b: 5000])
        #expect(uneven.values.reduce(0, +) == 101)
    }

    @Test func propertyEveryMethodAlwaysSumsToTotal() throws {
        var rng = SeededGenerator(state: 42)
        for _ in 0..<500 {
            let n = Int.random(in: 1...9, using: &rng)
            let people = ids(n)
            let total = Money(minorUnits: Int.random(in: 1...5_000_000, using: &rng))

            let equal = try SplitCalculator.equal(total: total, participants: people, rotation: Int.random(in: 0...20, using: &rng))
            #expect(equal.values.reduce(0, +) == total.minorUnits)
            let ideal = Double(total.minorUnits) / Double(n)
            #expect(equal.values.allSatisfy { abs(Double($0) - ideal) < 1.0 + 1e-9 }, "equal shares differ by at most one cent")

            // Random percentages that total exactly 100%.
            var remaining = 10_000
            var bps: [UUID: Int] = [:]
            for (i, id) in people.enumerated() {
                let value = i == n - 1 ? remaining : Int.random(in: 0...remaining, using: &rng)
                bps[id] = value
                remaining -= value
            }
            if bps.values.contains(where: { $0 > 0 }) {
                let pct = try SplitCalculator.percentages(total: total, basisPoints: bps)
                #expect(pct.values.reduce(0, +) == total.minorUnits)
                for (id, share) in pct {
                    let exact = Double(total.minorUnits) * Double(bps[id]!) / 10_000
                    #expect(abs(Double(share) - exact) < 1.0 + 1e-6, "no share is off by more than a cent")
                }
            }
        }
    }
}

// MARK: - Settlement engine

struct SettlementEngineTests {
    private func expense(_ group: UUID, paidBy: UUID, total: Int, shares: [UUID: Int]) -> GroupExpense {
        GroupExpense(id: UUID(), groupID: group, title: "x", note: "", category: .general, total: Money(minorUnits: total), paidBy: paidBy,
                     splitMethod: .amounts, shares: shares, createdBy: paidBy, date: .now, createdAt: .now, isDeleted: false)
    }

    private func settlement(_ group: UUID, from: UUID, to: UUID, _ cents: Int, _ status: SettlementStatus = .confirmed) -> GroupSettlement {
        GroupSettlement(id: UUID(), groupID: group, from: from, to: to, amount: Money(minorUnits: cents), note: "", status: status,
                        createdBy: from, createdAt: .now, resolvedAt: nil)
    }

    @Test func alexJohnSaraExample() {
        // Alex pays 60, John pays 30, Sara pays 0; everyone's fair share of 90 is 30.
        let (alex, john, sara, g) = (UUID(), UUID(), UUID(), UUID())
        let e1 = expense(g, paidBy: alex, total: 6000, shares: [alex: 2000, john: 2000, sara: 2000])
        let e2 = expense(g, paidBy: john, total: 3000, shares: [alex: 1000, john: 1000, sara: 1000])
        let balances = SettlementEngine.balances(memberIDs: [alex, john, sara], expenses: [e1, e2], settlements: [])
        #expect(balances[alex]?.net == 3000)   // paid 60, owes 30 -> is owed 30
        #expect(balances[john]?.net == 0)      // paid 30, owes 30 -> even
        #expect(balances[sara]?.net == -3000)  // paid 0, owes 30
        let transfers = SettlementEngine.suggestions(balances: balances)
        #expect(transfers == [SuggestedTransfer(from: sara, to: alex, amount: 3000)])
    }

    @Test func partialPaymentsReduceBalancesAndPendingOnesDoNot() {
        let (a, b, g) = (UUID(), UUID(), UUID())
        let e = expense(g, paidBy: a, total: 10_000, shares: [a: 5000, b: 5000])
        var balances = SettlementEngine.balances(memberIDs: [a, b], expenses: [e], settlements: [settlement(g, from: b, to: a, 2000)])
        #expect(balances[b]?.net == -3000 && balances[a]?.net == 3000, "after a 20 payment, b still owes 30")
        #expect(SettlementEngine.suggestions(balances: balances) == [SuggestedTransfer(from: b, to: a, amount: 3000)])

        balances = SettlementEngine.balances(memberIDs: [a, b], expenses: [e], settlements: [settlement(g, from: b, to: a, 2000, .pending), settlement(g, from: b, to: a, 1000, .rejected)])
        #expect(balances[b]?.net == -5000, "pending and rejected payments change nothing")
    }

    @Test func deletedExpensesAreIgnored() {
        let (a, b, g) = (UUID(), UUID(), UUID())
        var e = expense(g, paidBy: a, total: 1000, shares: [a: 500, b: 500])
        e.isDeleted = true
        #expect(SettlementEngine.balances(memberIDs: [a, b], expenses: [e], settlements: []).values.allSatisfy { $0.net == 0 })
    }

    @Test func unevenSplitBalances() {
        let (a, b, c, g) = (UUID(), UUID(), UUID(), UUID())
        let e = expense(g, paidBy: a, total: 10_000, shares: [a: 1000, b: 6000, c: 3000])
        let balances = SettlementEngine.balances(memberIDs: [a, b, c], expenses: [e], settlements: [])
        #expect(balances[a]?.net == 9000 && balances[b]?.net == -6000 && balances[c]?.net == -3000)
        let transfers = SettlementEngine.suggestions(balances: balances)
        #expect(Set(transfers) == [SuggestedTransfer(from: b, to: a, amount: 6000), SuggestedTransfer(from: c, to: a, amount: 3000)])
    }

    @Test func exactOptimizerBeatsGreedyWhenSubgroupsSettleInternally() {
        // {+5,-3,-2} and {+4,-4} are independent: optimum is 2 + 1 = 3 transfers. A naive greedy match needs 4.
        let people = ids(5)
        let nets: [UUID: Int] = [people[0]: 500, people[1]: -300, people[2]: -200, people[3]: 400, people[4]: -400]
        let exact = SettlementEngine.suggestions(nets: nets)
        #expect(exact.count == 3)
        #expect(applied(exact, to: nets).values.allSatisfy { $0 == 0 })
        // Force the greedy path by lowering the exact limit to compare.
        let greedy = SettlementEngine.suggestions(nets: nets, exactLimit: 1)
        #expect(greedy.count >= exact.count)
        #expect(applied(greedy, to: nets).values.allSatisfy { $0 == 0 })
    }

    @Test func noTransfersWhenEveryoneIsEven() {
        let p = ids(4)
        #expect(SettlementEngine.suggestions(nets: Dictionary(uniqueKeysWithValues: p.map { ($0, 0) })).isEmpty)
    }

    @Test func propertySuggestionsAlwaysSettleEveryoneWithFewTransfers() {
        var rng = SeededGenerator(state: 7)
        for _ in 0..<300 {
            let n = Int.random(in: 2...14, using: &rng)
            let people = ids(n)
            var nets: [UUID: Int] = [:]
            var total = 0
            for id in people.dropLast() {
                let v = Int.random(in: -5000...5000, using: &rng)
                nets[id] = v
                total += v
            }
            nets[people[n - 1]] = -total
            let transfers = SettlementEngine.suggestions(nets: nets)
            #expect(applied(transfers, to: nets).values.allSatisfy { $0 == 0 }, "every balance reaches zero")
            let nonZero = nets.values.filter { $0 != 0 }.count
            #expect(transfers.count <= max(0, nonZero - 1), "never more than n-1 transfers")
            #expect(transfers.allSatisfy { $0.amount > 0 && $0.from != $0.to })
        }
    }

    @Test func netBalancesAlwaysSumToZero() throws {
        var rng = SeededGenerator(state: 99)
        for _ in 0..<200 {
            let n = Int.random(in: 2...7, using: &rng)
            let people = ids(n)
            let g = UUID()
            var expenses: [GroupExpense] = []
            for _ in 0..<Int.random(in: 1...8, using: &rng) {
                let total = Money(minorUnits: Int.random(in: 1...100_000, using: &rng))
                let participants = Array(people.shuffled(using: &rng).prefix(Int.random(in: 1...n, using: &rng)))
                let shares = try SplitCalculator.equal(total: total, participants: participants)
                expenses.append(expense(g, paidBy: people.randomElement(using: &rng)!, total: total.minorUnits, shares: shares))
            }
            let settlements = (0..<Int.random(in: 0...4, using: &rng)).map { _ in
                settlement(g, from: people[0], to: people[1], Int.random(in: 1...5000, using: &rng))
            }
            let balances = SettlementEngine.balances(memberIDs: people, expenses: expenses, settlements: settlements)
            #expect(balances.values.reduce(0) { $0 + $1.net } == 0)
        }
    }

    private func applied(_ transfers: [SuggestedTransfer], to nets: [UUID: Int]) -> [UUID: Int] {
        var result = nets
        for t in transfers {
            result[t.from, default: 0] += t.amount   // debtor pays: balance moves toward zero
            result[t.to, default: 0] -= t.amount
        }
        return result
    }
}

// MARK: - Group engine: permissions, validation, flows

struct GroupEngineTests {
    let owner = GroupActor(userID: UUID(), displayName: "Alex")
    let john = GroupActor(userID: UUID(), displayName: "John")
    let sara = GroupActor(userID: UUID(), displayName: "Sara")
    let outsider = GroupActor(userID: UUID(), displayName: "Eve")

    /// Alex owns "Trip"; John and Sara joined via the invite link.
    func makeTrip() throws -> (GroupEngine, ExpenseGroup, [String: UUID]) {
        var engine = GroupEngine()
        let group = try engine.createGroup(name: " Trip ", actor: owner)
        try engine.join(inviteToken: group.inviteToken, actor: john)
        try engine.join(inviteToken: group.inviteToken, actor: sara)
        let m = [
            "alex": engine.member(of: group.id, userID: owner.userID)!.id,
            "john": engine.member(of: group.id, userID: john.userID)!.id,
            "sara": engine.member(of: group.id, userID: sara.userID)!.id,
        ]
        return (engine, group, m)
    }

    @Test func createGroupAndJoinViaInvite() throws {
        let (engine, group, m) = try makeTrip()
        #expect(group.name == "Trip")
        #expect(engine.activeMembers(group.id).count == 3)
        #expect(engine.ledger.members[m["alex"]!]?.role == .owner)
        #expect(engine.ledger.members[m["john"]!]?.role == .member)
        #expect(SecureToken.isWellFormed(group.inviteToken))
    }

    @Test func joiningTwiceIsIdempotentAndBadTokensFail() throws {
        var (engine, group, _) = try makeTrip()
        try engine.join(inviteToken: group.inviteToken, actor: john)
        #expect(engine.activeMembers(group.id).count == 3)
        #expect(throws: KerkoError.notFound) { try engine.join(inviteToken: "nope", actor: outsider) }
        #expect(throws: KerkoError.self) { _ = try engine.createGroup(name: "   ", actor: owner) }
    }

    @Test func alexJohnSaraThroughTheEngine() throws {
        var (engine, group, m) = try makeTrip()
        let everyone = [m["alex"]!, m["john"]!, m["sara"]!]
        try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Hotel", total: .euros(60), paidBy: m["alex"]!, participants: everyone), actor: owner)
        try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Dinner", total: .euros(30), paidBy: m["john"]!, participants: everyone), actor: john)

        let detail = try engine.detail(groupID: group.id, actor: sara)
        #expect(detail.totalSpent == .euros(90))
        #expect(detail.balances[m["alex"]!]?.net == 3000)
        #expect(detail.balances[m["john"]!]?.net == 0)
        #expect(detail.balances[m["sara"]!]?.net == -3000)
        #expect(detail.suggestions == [SuggestedTransfer(from: m["sara"]!, to: m["alex"]!, amount: 3000)])
    }

    @Test func splitMethodsThroughTheEngine() throws {
        var (engine, group, m) = try makeTrip()
        let a = m["alex"]!, j = m["john"]!, s = m["sara"]!
        let custom = try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Custom", total: .euros(10), paidBy: a, method: .amounts, values: [a: 200, j: 500, s: 300]), actor: owner)
        #expect(custom.shares == [a: 200, j: 500, s: 300])
        let pct = try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Pct", total: Money(minorUnits: 1001), paidBy: a, method: .percentages, values: [a: 5000, j: 2500, s: 2500]), actor: owner)
        #expect(pct.shares.values.reduce(0, +) == 1001)
        let excluded = try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Excl", total: .euros(9), paidBy: a, participants: [a, j]), actor: owner)
        #expect(excluded.shares[s] == nil && excluded.shares.values.reduce(0, +) == 900)
    }

    @Test func expenseValidation() throws {
        var (engine, group, m) = try makeTrip()
        let a = m["alex"]!
        func add(_ draft: ExpenseDraft, as actor: GroupActor? = nil) throws { try engine.addExpense(groupID: group.id, draft: draft, actor: actor ?? owner) }
        #expect(throws: KerkoError.self) { try add(ExpenseDraft(title: " ", total: .euros(5), paidBy: a, participants: [a])) }
        #expect(throws: KerkoError.self) { try add(ExpenseDraft(title: "x", total: Money(minorUnits: 0), paidBy: a, participants: [a])) }
        #expect(throws: KerkoError.self) { try add(ExpenseDraft(title: "x", total: .euros(20_000), paidBy: a, participants: [a])) }
        #expect(throws: KerkoError.self) { try add(ExpenseDraft(title: "x", total: .euros(5), paidBy: UUID(), participants: [a])) }
        #expect(throws: KerkoError.self) { try add(ExpenseDraft(title: "x", total: .euros(5), paidBy: a, participants: [UUID()])) }
        #expect(throws: KerkoError.self) { try add(ExpenseDraft(title: "x", total: .euros(5), paidBy: a, participants: [])) }
        #expect(throws: KerkoError.self) { try add(ExpenseDraft(title: "x", total: .euros(5), paidBy: a, method: .amounts, values: [a: 100])) }
        #expect(throws: KerkoError.self) { try add(ExpenseDraft(title: "x", total: .euros(5), paidBy: a, method: .percentages, values: [a: 9000])) }
        #expect(throws: KerkoError.notFound) { try add(ExpenseDraft(title: "x", total: .euros(5), paidBy: a, participants: [a]), as: outsider) }
        #expect(engine.ledger.expenses.isEmpty)
    }

    @Test func permissions() throws {
        var (engine, group, m) = try makeTrip()
        // Members can't add guests, remove others, or archive.
        #expect(throws: KerkoError.self) { try engine.addGuest(groupID: group.id, name: "Mia", actor: john) }
        #expect(throws: KerkoError.self) { try engine.removeMember(groupID: group.id, memberID: m["sara"]!, actor: john) }
        #expect(throws: KerkoError.self) { try engine.archive(groupID: group.id, actor: john) }
        #expect(throws: KerkoError.self) { try engine.setAdmin(groupID: group.id, memberID: m["john"]!, isAdmin: true, actor: john) }
        // Outsiders see nothing.
        #expect(throws: KerkoError.notFound) { _ = try engine.detail(groupID: group.id, actor: outsider) }
        #expect(engine.summaries(actor: outsider).isEmpty)
        // Owner can promote, and admins can then add guests.
        try engine.setAdmin(groupID: group.id, memberID: m["john"]!, isAdmin: true, actor: owner)
        try engine.addGuest(groupID: group.id, name: "Mia", actor: john)
        #expect(throws: KerkoError.self) { try engine.addGuest(groupID: group.id, name: "mia", actor: john) } // duplicate name
        // The owner can never be removed.
        #expect(throws: KerkoError.self) { try engine.removeMember(groupID: group.id, memberID: m["alex"]!, actor: john) }
    }

    @Test func expenseDeletionRules() throws {
        var (engine, group, m) = try makeTrip()
        let e = try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Taxi", total: .euros(12), paidBy: m["john"]!, participants: [m["john"]!, m["sara"]!]), actor: john)
        #expect(throws: KerkoError.self) { try engine.deleteExpense(expenseID: e.id, actor: sara) }   // not creator, not admin
        try engine.deleteExpense(expenseID: e.id, actor: owner)                                           // owner may
        #expect(try engine.detail(groupID: group.id, actor: owner).expenses.isEmpty)
        #expect(engine.balances(for: group.id).values.allSatisfy { $0.net == 0 })
        #expect(throws: KerkoError.notFound) { try engine.deleteExpense(expenseID: e.id, actor: owner) }
    }

    @Test func settlementFlowWithConfirmation() throws {
        var (engine, group, m) = try makeTrip()
        let all = [m["alex"]!, m["john"]!, m["sara"]!]
        try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Hotel", total: .euros(90), paidBy: m["alex"]!, participants: all), actor: owner)
        // Sara owes 30. She says she paid 20: pending, balances unchanged.
        let pending = try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: .euros(20), actor: sara)
        #expect(pending.status == .pending)
        #expect(engine.balances(for: group.id)[m["sara"]!]?.net == -3000)
        // Sara can't confirm her own payment; Alex can.
        #expect(throws: KerkoError.self) { try engine.resolveSettlement(settlementID: pending.id, confirm: true, actor: sara) }
        try engine.resolveSettlement(settlementID: pending.id, confirm: true, actor: owner)
        #expect(engine.balances(for: group.id)[m["sara"]!]?.net == -1000, "partial payment leaves 10 outstanding")
        // Alex records receiving the remaining 10 himself: confirmed immediately.
        let direct = try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: .euros(10), actor: owner)
        #expect(direct.status == .confirmed)
        #expect(engine.balances(for: group.id)[m["sara"]!]?.net == 0, "Sara is fully settled")
        // John (who also owes 30 from the hotel) is the only one left.
        #expect(try engine.detail(groupID: group.id, actor: owner).suggestions == [SuggestedTransfer(from: m["john"]!, to: m["alex"]!, amount: 3000)])
        #expect(engine.ledger.events.contains { $0.type == .settlementConfirmed })
    }

    @Test func settlementValidation() throws {
        var (engine, group, m) = try makeTrip()
        let all = [m["alex"]!, m["john"]!, m["sara"]!]
        try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Hotel", total: .euros(90), paidBy: m["alex"]!, participants: all), actor: owner)
        let sara = sara
        #expect(throws: KerkoError.self) { try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: .euros(31), actor: sara) }  // more than owed
        #expect(throws: KerkoError.self) { try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["sara"]!, amount: .euros(1), actor: sara) }
        #expect(throws: KerkoError.self) { try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: Money(minorUnits: 0), actor: sara) }
        #expect(throws: KerkoError.self) { try engine.recordSettlement(groupID: group.id, from: m["alex"]!, to: m["sara"]!, amount: .euros(5), actor: owner) }  // wrong direction: alex is owed
        #expect(throws: KerkoError.self) { try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: .euros(5), actor: john) } // john isn't party
        // Two pending payments can't together overpay.
        try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: .euros(20), actor: sara)
        #expect(throws: KerkoError.self) { try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: .euros(15), actor: sara) }
        try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: .euros(10), actor: sara)
    }

    @Test func rejectAndCancelPendingPayments() throws {
        var (engine, group, m) = try makeTrip()
        let all = [m["alex"]!, m["john"]!, m["sara"]!]
        try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Hotel", total: .euros(90), paidBy: m["alex"]!, participants: all), actor: owner)
        let p1 = try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: .euros(10), actor: sara)
        try engine.resolveSettlement(settlementID: p1.id, confirm: false, actor: owner)
        #expect(engine.ledger.settlements[p1.id]?.status == .rejected)
        let p2 = try engine.recordSettlement(groupID: group.id, from: m["sara"]!, to: m["alex"]!, amount: .euros(10), actor: sara)
        try engine.resolveSettlement(settlementID: p2.id, confirm: false, actor: sara)
        #expect(engine.ledger.settlements[p2.id]?.status == .cancelled)
        #expect(throws: KerkoError.self) { try engine.resolveSettlement(settlementID: p2.id, confirm: true, actor: owner) } // already resolved
        #expect(engine.balances(for: group.id)[m["sara"]!]?.net == -3000)
    }

    @Test func guestsCanOweAndBeConfirmedByAdmins() throws {
        var (engine, group, m) = try makeTrip()
        let mia = try engine.addGuest(groupID: group.id, name: "Mia", actor: owner)
        try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Pizza", total: .euros(20), paidBy: m["alex"]!, participants: [m["alex"]!, mia.id]), actor: owner)
        #expect(engine.balances(for: group.id)[mia.id]?.net == -1000)
        // Mia has no account, so Alex (owner) records the cash she handed him: confirmed straight away.
        let s = try engine.recordSettlement(groupID: group.id, from: mia.id, to: m["alex"]!, amount: .euros(10), actor: owner)
        #expect(s.status == .confirmed)
        #expect(engine.balances(for: group.id)[mia.id]?.net == 0)
    }

    @Test func removingMembersRequiresSettledBalances() throws {
        var (engine, group, m) = try makeTrip()
        try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "x", total: .euros(10), paidBy: m["alex"]!, participants: [m["alex"]!, m["john"]!]), actor: owner)
        #expect(throws: KerkoError.self) { try engine.removeMember(groupID: group.id, memberID: m["john"]!, actor: owner) }
        try engine.removeMember(groupID: group.id, memberID: m["sara"]!, actor: sara)       // sara has no balance and can leave
        #expect(engine.activeMembers(group.id).count == 2)
        #expect(engine.member(of: group.id, userID: sara.userID) == nil)
        try engine.join(inviteToken: group.inviteToken, actor: sara)                         // and rejoin via the link
        #expect(engine.activeMembers(group.id).count == 3)
    }

    @Test func archivedGroupsAreReadOnly() throws {
        var (engine, group, m) = try makeTrip()
        try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "x", total: .euros(10), paidBy: m["alex"]!, participants: [m["alex"]!, m["john"]!]), actor: owner)
        #expect(throws: KerkoError.self) { try engine.archive(groupID: group.id, actor: owner) }   // unsettled
        try engine.archive(groupID: group.id, actor: owner, force: true)
        #expect(throws: KerkoError.self) { try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "y", total: .euros(1), paidBy: m["alex"]!, participants: [m["alex"]!]), actor: owner) }
        #expect(throws: KerkoError.self) { try engine.join(inviteToken: group.inviteToken, actor: outsider) }
        let detail = try engine.detail(groupID: group.id, actor: owner)
        #expect(detail.group.isArchived && detail.suggestions.isEmpty)
    }

    @Test func summariesShowMyPosition() throws {
        var (engine, group, m) = try makeTrip()
        try engine.addExpense(groupID: group.id, draft: ExpenseDraft(title: "x", total: .euros(30), paidBy: m["alex"]!, participants: [m["alex"]!, m["john"]!, m["sara"]!]), actor: owner)
        #expect(engine.summaries(actor: owner).first?.myNet == 2000)
        #expect(engine.summaries(actor: john).first?.myNet == -1000)
        #expect(engine.recentEvents(actor: john, limit: 50).contains { $0.event.type == .expenseAdded })
        #expect(engine.recentEvents(actor: outsider, limit: 50).isEmpty)
    }
}

// MARK: - Repository level (LocalBackend as the trusted layer)

struct GroupRepositoryTests {
    func backend(url: URL? = nil) -> LocalBackend { LocalBackend(storageURL: url, webhookSecret: Data("g".utf8)) }

    @Test func fullFlowAcrossTwoAccountsViaInviteLink() async throws {
        let b = backend()
        _ = try await b.signUp(displayName: "Alex", email: "alex@example.com", password: "password-1")
        let group = try await b.createGroup(name: "Flat")
        let link = PaymentLinkService(baseURL: URL(string: "https://pay.example.test")!).inviteLink(forToken: group.inviteToken)
        await b.signOut()

        // Sara signs up, opens the invite link and joins.
        _ = try await b.signUp(displayName: "Sara", email: "sara@example.com", password: "password-2")
        guard case .invite(let token)? = PaymentLinkService(baseURL: URL(string: "https://pay.example.test")!).target(from: link) else { Issue.record("link should parse as an invite"); return }
        _ = try await b.join(inviteToken: token)
        let detail = try await b.detail(groupID: group.id)
        #expect(detail.activeMembers.count == 2)
        let sara = detail.myMemberID
        let alex = detail.members.first { $0.role == .owner }!.id

        try await b.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Groceries", total: .euros(50), paidBy: sara, participants: [sara, alex]))
        #expect(try await b.summaries().first?.myNet == 2500)
        await b.signOut()

        _ = try await b.signIn(email: "alex@example.com", password: "password-1")
        #expect(try await b.summaries().first?.myNet == -2500)
        try await b.recordSettlement(groupID: group.id, from: alex, to: sara, amount: .euros(25), note: "Bank transfer")
        #expect(try await b.detail(groupID: group.id).settlements.first?.status == .pending)
        await b.signOut()

        _ = try await b.signIn(email: "sara@example.com", password: "password-2")
        let pending = try await b.detail(groupID: group.id).settlements.first!
        try await b.resolveSettlement(settlementID: pending.id, confirm: true)
        let done = try await b.detail(groupID: group.id)
        #expect(done.balances.values.allSatisfy { $0.net == 0 } && done.suggestions.isEmpty)
        #expect(try await b.recentActivity(limit: 50).contains { $0.event.type == .settlementConfirmed })
    }

    @Test func rejectedMutationLeavesNoTraceAndOutsidersAreBlocked() async throws {
        let b = backend()
        _ = try await b.signUp(displayName: "Alex", email: "alex@example.com", password: "password-1")
        let group = try await b.createGroup(name: "Trip")
        let me = try await b.detail(groupID: group.id).myMemberID
        let before = try await b.detail(groupID: group.id).events.count
        await #expect(throws: KerkoError.self) {
            try await b.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Bad", total: .euros(10), paidBy: me, method: .amounts, values: [me: 500]))
        }
        #expect(try await b.detail(groupID: group.id).events.count == before)
        await b.signOut()
        _ = try await b.signUp(displayName: "Eve", email: "eve@example.com", password: "password-3")
        await #expect(throws: KerkoError.notFound) { try await b.detail(groupID: group.id) }
        await #expect(throws: KerkoError.notFound) { try await b.addGuest(groupID: group.id, name: "X") }
        #expect(try await b.summaries().isEmpty)
        await b.signOut()
        await #expect(throws: KerkoError.notAuthenticated) { try await b.summaries() }
    }

    @Test func groupsSurviveRestart() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kerko-groups-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let first = backend(url: url)
        _ = try await first.signUp(displayName: "Alex", email: "alex@example.com", password: "password-1")
        let group = try await first.createGroup(name: "Persisted")
        let me = try await first.detail(groupID: group.id).myMemberID
        try await first.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Taxi", total: .euros(9), paidBy: me, participants: [me]))

        let second = backend(url: url)
        let detail = try await second.detail(groupID: group.id)
        #expect(detail.expenses.count == 1 && detail.totalSpent == .euros(9))
    }
}

struct LinkTargetTests {
    let links = PaymentLinkService(baseURL: URL(string: "https://pay.example.test")!)

    @Test func distinguishesPaymentLinksFromInvites() {
        let token = SecureToken.generate()
        #expect(links.target(from: links.link(forToken: token)) == .payment(token))
        #expect(links.target(from: links.inviteLink(forToken: token)) == .invite(token))
        #expect(links.target(from: URL(string: "kerko://join/\(token)")!) == .invite(token))
        #expect(links.target(from: URL(string: "kerko://pay/\(token)")!) == .payment(token))
        #expect(links.target(from: "https://pay.example.test/g/short") == nil)
        #expect(links.target(from: "hello") == nil)
    }
}

// MARK: - Inclusive names and text

struct InclusiveTextTests {
    @Test func searchIgnoresCaseAndDiacritics() {
        #expect("Ëlira Krasniqi".matchesSearch("elira"))
        #expect("Drën".matchesSearch("DREN"))
        #expect("Çabej".matchesSearch("cabej"))
        #expect("Šaban Đorđević".matchesSearch("saban dordevic"))
        #expect("Šaban Đorđević".matchesSearch("Djordjevic"))
        #expect("Łukasz".matchesSearch("lukasz"))
        #expect("Işık".matchesSearch("isik"))
        #expect("Мирослав".matchesSearch("мирослав"))
        #expect("Dinner".matchesSearch(""))
        #expect(!"Dren".matchesSearch("Elira"))
    }

    @Test func namesInAnyScriptWorkAcrossRequestsAndGroups() async throws {
        let names = ["Ëndrra Hoxha", "Çlirim Gashi", "Мирослав Петровић", "Šaban Đorđević", "Ayşe Yılmaz", "Ahmed Ć", "李雷", "Zoë O'Brien-Smith"]
        let backend = LocalBackend(storageURL: nil, webhookSecret: Data("t".utf8))
        _ = try await backend.signUp(displayName: names[0], email: "a@example.com", password: "password-1")
        let group = try await backend.createGroup(name: "Udhëtim në Prizren · Путовање")
        for name in names.dropFirst() { try await backend.addGuest(groupID: group.id, name: name) }
        let detail = try await backend.detail(groupID: group.id)
        #expect(detail.activeMembers.count == names.count)
        #expect(Set(detail.activeMembers.map(\.displayName)) == Set(names))
        // Equal split across everyone still sums exactly; names don't affect money.
        let all = detail.activeMembers.map(\.id)
        try await backend.addExpense(groupID: group.id, draft: ExpenseDraft(title: "Darkë · Вечера", total: Money(minorUnits: 10_001), paidBy: all[0], participants: all))
        let after = try await backend.detail(groupID: group.id)
        #expect(after.expenses.first?.shares.values.reduce(0, +) == 10_001)
        // Request recipient names keep their letters too.
        _ = try await backend.create(recipientName: "Çlirim Gashi", amount: .euros(5), description: "Kafe & ëmbëlsirë", expiresInDays: 7)
        #expect(try await backend.list().first?.recipientName == "Çlirim Gashi")
    }

    @Test func avatarsHandleAnyScript() {
        // Initials use the first character of the first two words (not the first byte).
        func initials(_ name: String) -> String {
            let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
            return letters.isEmpty ? "?" : String(letters).uppercased()
        }
        #expect(initials("Ëndrra Hoxha") == "ËH")
        #expect(initials("Мирослав Петровић") == "МП")
        #expect(initials("李雷") == "李雷".prefix(1).uppercased())
    }
}

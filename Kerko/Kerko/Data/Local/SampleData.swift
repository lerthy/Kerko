import Foundation

/// Synthetic data for demos and SwiftUI previews. Goes through the same public API (and the same simulated
/// provider notifications) as real use, so it can never put the ledger in a state the app couldn't reach.
enum SampleData {
    static func seed(backend: LocalBackend, requester: String) async {
        let samples: [(Money, String, Int, Outcome)] = [
            (.euros(25), "Dinner at Liburnia", 7, .paid),
            (.euros(12, cents: 50), "Taxi to the airport", 7, .open),
            (.euros(80), "Concert tickets", 14, .failed),
            (.euros(150), "Share of rent — November", 30, .open),
            (.euros(9), "Coffee and cake", 3, .paid),
        ]
        for (amount, text, days, outcome) in samples {
            guard let request = try? await backend.create(recipientName: requester, amount: amount, description: text, expiresInDays: days),
                  outcome != .open else { continue }
            guard let session = try? await backend.initiate(token: request.publicToken, bankCode: Bank.demoBanks[0].code, idempotencyKey: UUID().uuidString) else { continue }
            try? await backend.submitMockBankDecision(session: session, decision: outcome == .paid ? .approve : .decline)
        }
    }

    /// A realistic shared-expense scenario: a weekend trip with a guest and one partial settlement.
    static func seedGroup(backend: LocalBackend) async {
        guard let group = try? await backend.createGroup(name: "Weekend in Prizren"),
              (try? await backend.addGuest(groupID: group.id, name: "Dren")) != nil,
              (try? await backend.addGuest(groupID: group.id, name: "Elira")) != nil,
              let detail = try? await backend.detail(groupID: group.id) else { return }
        let ids = Dictionary(uniqueKeysWithValues: detail.members.map { ($0.displayName, $0.id) })
        guard let me = detail.members.first(where: { $0.id == detail.myMemberID }), let dren = ids["Dren"], let elira = ids["Elira"] else { return }
        let all = [me.id, dren, elira]
        let expenses: [(String, Money, ExpenseCategory, UUID)] = [
            ("Guesthouse", .euros(120), .stay, me.id),
            ("Dinner at Sofra", .euros(54, cents: 60), .food, dren),
            ("Fuel", .euros(35), .transport, me.id),
            ("Coffee & baklava", .euros(14, cents: 50), .food, elira),
        ]
        for (title, total, category, payer) in expenses {
            try? await backend.addExpense(groupID: group.id, draft: ExpenseDraft(title: title, category: category, total: total, paidBy: payer, participants: all))
        }
        try? await backend.recordSettlement(groupID: group.id, from: elira, to: me.id, amount: .euros(20), note: "Cash")
    }

    private enum Outcome { case paid, failed, open }
}

import Foundation

nonisolated struct MemberBalance: Hashable, Codable, Sendable {
    let memberID: UUID
    /// Sum of expenses this member paid for the group.
    var paid: Int
    /// Sum of this member's shares of all expenses.
    var owed: Int
    /// Confirmed settlements this member paid out to others.
    var sent: Int
    /// Confirmed settlements this member received from others.
    var received: Int

    /// Positive: others owe this member. Negative: this member owes others. Always sums to 0 across a group.
    var net: Int { paid - owed + sent - received }
}

nonisolated struct SuggestedTransfer: Hashable, Codable, Sendable, Identifiable {
    var id: String { "\(from)-\(to)-\(amount)" }
    let from: UUID
    let to: UUID
    let amount: Int
}

/// Pure financial logic for shared expenses. All arithmetic is integer cents.
nonisolated enum SettlementEngine {
    /// Builds balances. Only **confirmed** settlements count; pending ones don't change anyone's balance.
    static func balances(
        memberIDs: [UUID], expenses: [GroupExpense], settlements: [GroupSettlement]
    ) -> [UUID: MemberBalance] {
        var result = Dictionary(uniqueKeysWithValues: memberIDs.map { ($0, MemberBalance(memberID: $0, paid: 0, owed: 0, sent: 0, received: 0)) })
        for expense in expenses where !expense.isDeleted {
            result[expense.paidBy, default: MemberBalance(memberID: expense.paidBy, paid: 0, owed: 0, sent: 0, received: 0)].paid += expense.total.minorUnits
            for (member, share) in expense.shares {
                result[member, default: MemberBalance(memberID: member, paid: 0, owed: 0, sent: 0, received: 0)].owed += share
            }
        }
        for settlement in settlements where settlement.status == .confirmed {
            result[settlement.from, default: MemberBalance(memberID: settlement.from, paid: 0, owed: 0, sent: 0, received: 0)].sent += settlement.amount.minorUnits
            result[settlement.to, default: MemberBalance(memberID: settlement.to, paid: 0, owed: 0, sent: 0, received: 0)].received += settlement.amount.minorUnits
        }
        return result
    }

    /// Fewest transfers that settle everyone.
    ///
    /// Minimising transfers is NP-hard in general. The structure: split the people with a non-zero balance into the
    /// maximum number of disjoint groups whose balances each sum to zero; a group of k people then needs exactly
    /// k − 1 transfers. For up to `exactLimit` people this is solved **exactly** with a bitmask DP; above that it falls
    /// back to a greedy largest-creditor/largest-debtor match, which needs at most n − 1 transfers and is deterministic.
    static func suggestions(nets: [UUID: Int], exactLimit: Int = 12) -> [SuggestedTransfer] {
        let items = nets.filter { $0.value != 0 }.sorted { $0.key.uuidString < $1.key.uuidString }.map { ($0.key, $0.value) }
        guard !items.isEmpty else { return [] }
        let groups = items.count <= exactLimit ? zeroSumPartition(items) : [items]
        return groups.flatMap(greedy)
    }

    static func suggestions(balances: [UUID: MemberBalance]) -> [SuggestedTransfer] {
        suggestions(nets: balances.mapValues(\.net))
    }

    // MARK: Internals

    /// Maximum zero-sum partition via DP over subsets: dp[mask] = max over permutations of the number of zero-sum
    /// prefixes. Reconstructing one optimal permutation and cutting at its zero prefix sums yields the groups.
    private static func zeroSumPartition(_ items: [(UUID, Int)]) -> [[(UUID, Int)]] {
        let n = items.count
        let size = 1 << n
        var sums = [Int](repeating: 0, count: size)
        for mask in 1..<size {
            let low = mask.trailingZeroBitCount
            sums[mask] = sums[mask & (mask - 1)] + items[low].1
        }
        var dp = [Int](repeating: 0, count: size)
        for mask in 1..<size {
            var best = 0
            var bits = mask
            while bits != 0 {
                let i = bits.trailingZeroBitCount
                bits &= bits - 1
                best = max(best, dp[mask ^ (1 << i)])
            }
            dp[mask] = best + (sums[mask] == 0 ? 1 : 0)
        }

        var removalOrder: [Int] = []
        var mask = size - 1
        while mask != 0 {
            let bonus = sums[mask] == 0 ? 1 : 0
            var bits = mask
            var chosen = -1
            while bits != 0 {
                let i = bits.trailingZeroBitCount
                bits &= bits - 1
                if dp[mask ^ (1 << i)] + bonus == dp[mask] { chosen = i; break }
            }
            removalOrder.append(chosen)
            mask ^= 1 << chosen
        }

        var groups: [[(UUID, Int)]] = []
        var current: [(UUID, Int)] = []
        var running = 0
        for index in removalOrder.reversed() {
            current.append(items[index])
            running += items[index].1
            if running == 0 {
                groups.append(current)
                current = []
            }
        }
        if !current.isEmpty { groups.append(current) } // cannot happen when nets sum to 0; kept for safety
        return groups
    }

    private static func greedy(_ group: [(UUID, Int)]) -> [SuggestedTransfer] {
        var creditors = group.filter { $0.1 > 0 }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.uuidString < $1.0.uuidString }
        var debtors = group.filter { $0.1 < 0 }.map { ($0.0, -$0.1) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.uuidString < $1.0.uuidString }
        var transfers: [SuggestedTransfer] = []
        var c = 0, d = 0
        while c < creditors.count, d < debtors.count {
            let amount = min(creditors[c].1, debtors[d].1)
            transfers.append(SuggestedTransfer(from: debtors[d].0, to: creditors[c].0, amount: amount))
            creditors[c].1 -= amount
            debtors[d].1 -= amount
            if creditors[c].1 == 0 { c += 1 }
            if debtors[d].1 == 0 { d += 1 }
        }
        return transfers
    }
}

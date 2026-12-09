import Foundation

nonisolated enum SplitMethod: String, Codable, Sendable, CaseIterable, Hashable {
    case equal, amounts, percentages

    var title: String {
        switch self {
        case .equal: loc("Equally")
        case .amounts: loc("Amounts")
        case .percentages: loc("Percent")
        }
    }
}

nonisolated enum SplitError: LocalizedError, Equatable, Sendable {
    case noParticipants
    case invalidTotal
    case negativeShare
    case amountsDoNotMatch(expected: Int, actual: Int)
    case percentagesDoNotTotal100(basisPoints: Int)

    var errorDescription: String? {
        switch self {
        case .noParticipants: loc("Choose at least one person to split with.")
        case .invalidTotal: loc("Enter an amount greater than zero.")
        case .negativeShare: loc("Shares can't be negative.")
        case .amountsDoNotMatch(let expected, let actual):
            loc("The shares add up to \(Money(minorUnits: actual).formatted), but the total is \(Money(minorUnits: expected).formatted).")
        case .percentagesDoNotTotal100(let bp):
            loc("Percentages add up to \(String(format: "%.2f", Double(bp) / 100))%. They must total 100%.")
        }
    }
}

/// Splits a total into integer-cent shares. Every method guarantees `shares.values.sum == total`.
/// Percentages are basis points (10 000 = 100%) so no floating point is involved anywhere.
nonisolated enum SplitCalculator {
    /// Equal split. The leftover cents go to participants one by one; `rotation` (e.g. derived from the expense id)
    /// shifts who gets them so the same person isn't always rounded up.
    static func equal(total: Money, participants: [UUID], rotation: Int = 0) throws -> [UUID: Int] {
        guard total.minorUnits > 0 else { throw SplitError.invalidTotal }
        let ordered = Array(Set(participants)).sorted { $0.uuidString < $1.uuidString }
        guard !ordered.isEmpty else { throw SplitError.noParticipants }
        let n = ordered.count
        let base = total.minorUnits / n
        let remainder = total.minorUnits % n
        let start = ((rotation % n) + n) % n
        var result: [UUID: Int] = [:]
        for (index, id) in ordered.enumerated() {
            let position = (index - start + n) % n
            result[id] = base + (position < remainder ? 1 : 0)
        }
        return result
    }

    /// Custom amounts. Zero shares mean "excluded". The amounts must add up exactly to the total.
    static func amounts(total: Money, amounts: [UUID: Int]) throws -> [UUID: Int] {
        guard total.minorUnits > 0 else { throw SplitError.invalidTotal }
        guard amounts.values.allSatisfy({ $0 >= 0 }) else { throw SplitError.negativeShare }
        let shares = amounts.filter { $0.value > 0 }
        guard !shares.isEmpty else { throw SplitError.noParticipants }
        let sum = shares.values.reduce(0, +)
        guard sum == total.minorUnits else { throw SplitError.amountsDoNotMatch(expected: total.minorUnits, actual: sum) }
        return shares
    }

    /// Percentage split in basis points using the largest-remainder method, so rounding never loses or invents a cent.
    static func percentages(total: Money, basisPoints: [UUID: Int]) throws -> [UUID: Int] {
        guard total.minorUnits > 0 else { throw SplitError.invalidTotal }
        guard basisPoints.values.allSatisfy({ $0 >= 0 }) else { throw SplitError.negativeShare }
        let active = basisPoints.filter { $0.value > 0 }
        guard !active.isEmpty else { throw SplitError.noParticipants }
        let sumBP = active.values.reduce(0, +)
        guard sumBP == 10_000 else { throw SplitError.percentagesDoNotTotal100(basisPoints: sumBP) }

        var shares: [UUID: Int] = [:]
        var remainders: [(id: UUID, remainder: Int)] = []
        for (id, bp) in active {
            let numerator = total.minorUnits * bp          // fits comfortably in Int (max ~1e7 * 1e4)
            shares[id] = numerator / 10_000
            remainders.append((id, numerator % 10_000))
        }
        var leftover = total.minorUnits - shares.values.reduce(0, +)
        remainders.sort { $0.remainder != $1.remainder ? $0.remainder > $1.remainder : $0.id.uuidString < $1.id.uuidString }
        var index = 0
        while leftover > 0 {
            shares[remainders[index % remainders.count].id, default: 0] += 1
            leftover -= 1
            index += 1
        }
        return shares
    }
}

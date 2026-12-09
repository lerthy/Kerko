import Foundation

/// Money is always stored as integer minor units (EUR cents). Never use floating point for amounts.
nonisolated struct Money: Hashable, Codable, Sendable, Comparable {
    static let currencyCode = "EUR"

    let minorUnits: Int

    init(minorUnits: Int) {
        self.minorUnits = minorUnits
    }

    static func euros(_ whole: Int, cents: Int = 0) -> Money {
        Money(minorUnits: whole * 100 + cents)
    }

    static func < (lhs: Money, rhs: Money) -> Bool { lhs.minorUnits < rhs.minorUnits }

    /// Parses user input such as "25", "25.5", "25,50" or "1 250,00". Returns nil for anything ambiguous or invalid.
    static func parse(_ input: String) -> Money? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard !text.isEmpty else { return nil }

        // Accept either "," or "." as the decimal separator, but not both ("1,234.50" is rejected as ambiguous).
        let commas = text.filter { $0 == "," }.count
        let dots = text.filter { $0 == "." }.count
        guard commas + dots <= 1 else { return nil }
        text = text.replacingOccurrences(of: ",", with: ".")

        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let wholePart = parts.first else { return nil }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard fraction.count <= 2 else { return nil }
        guard wholePart.allSatisfy(\.isASCIIDigit), fraction.allSatisfy(\.isASCIIDigit) else { return nil }
        guard !wholePart.isEmpty || !fraction.isEmpty else { return nil }

        let whole = Int(wholePart.isEmpty ? "0" : String(wholePart))
        let cents = Int(fraction.padding(toLength: 2, withPad: "0", startingAt: 0))
        guard let whole, let cents, whole < 10_000_000 else { return nil }
        return Money(minorUnits: whole * 100 + cents)
    }

    var formatted: String {
        let value = Decimal(minorUnits) / 100
        return value.formatted(.currency(code: Self.currencyCode).locale(Locale(identifier: "sq_XK")))
    }

    /// Plain decimal string with a dot separator, e.g. "25.00". Useful for fields and logs.
    var plainString: String {
        String(format: "%d.%02d", minorUnits / 100, minorUnits % 100)
    }
}

private extension Character {
    nonisolated var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}

/// Business limits for the demo. The same limits are enforced by database constraints.
nonisolated enum RequestLimits {
    static let minimumAmount = Money(minorUnits: 50)
    static let maximumAmount = Money(minorUnits: 100_000)
    static let maximumDescriptionLength = 140
    static let maximumRecipientLength = 60
    static let defaultExpiryDays = 7
    static let allowedExpiryDays = [1, 3, 7, 14, 30]
}

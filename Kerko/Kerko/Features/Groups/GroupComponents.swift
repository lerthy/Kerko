import SwiftUI

/// "owed €30" / "owes €30" / "settled" pill for a net balance in cents.
struct BalanceChip: View {
    let net: Int
    var compact = false

    var body: some View {
        let amount = Money(minorUnits: abs(net)).formatted
        let text: String = net > 0 ? (compact ? "+\(amount)" : loc("owed \(amount)"))
            : net < 0 ? (compact ? "−\(amount)" : loc("owes \(amount)"))
            : loc("settled")
        let spoken: String = net > 0 ? loc("Owed \(amount)") : net < 0 ? loc("Owes \(amount)") : loc("Settled")
        let tint: Color = net > 0 ? KColor.success : net < 0 ? KColor.danger : KColor.textSecondary
        let soft: Color = net > 0 ? KColor.successSoft : net < 0 ? KColor.dangerSoft : KColor.neutralSoft
        Text(verbatim: text)
            .font(.kCaption.monospacedDigit())
            .padding(.horizontal, KSpacing.m)
            .padding(.vertical, 6)
            .foregroundStyle(tint)
            .background(soft, in: Capsule())
            .accessibilityLabel(Text(verbatim: spoken))
    }
}

extension ExpenseCategory {
    var tint: Color {
        switch self {
        case .food, .groceries: KColor.warning
        case .transport, .utilities: KColor.accent
        case .stay, .entertainment: KColor.success
        case .general, .other: KColor.textSecondary
        }
    }
}

struct CategoryIcon: View {
    let category: ExpenseCategory
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(category.tint)
            .frame(width: size, height: size)
            .background(KColor.surfaceRaised, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Plain-language summary of a net balance, e.g. "You're owed €30,00".
func balanceSentence(_ net: Int) -> String {
    net > 0 ? loc("You're owed \(Money(minorUnits: net).formatted)")
        : net < 0 ? loc("You owe \(Money(minorUnits: -net).formatted)")
        : loc("You're all settled")
}

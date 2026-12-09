import SwiftUI

// MARK: - Buttons

struct KButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive }
    var kind: Kind = .primary
    var isLoading = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: KSpacing.s) {
            if isLoading { ProgressView().tint(foreground) }
            configuration.label
        }
        .font(.kHeadline)
        .foregroundStyle(foreground)
        .frame(maxWidth: .infinity, minHeight: 52)
        .padding(.horizontal, KSpacing.l)
        .background(background, in: RoundedRectangle(cornerRadius: KRadius.control, style: .continuous))
        .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
        .scaleEffect(configuration.isPressed ? 0.985 : 1)
        .kAnimation(.easeOut(duration: 0.12), value: configuration.isPressed)
        .contentShape(Rectangle())
    }

    private var foreground: Color {
        switch kind {
        case .primary: KColor.textOnAccent
        case .secondary: KColor.accent
        case .destructive: KColor.danger
        }
    }

    private var background: Color {
        switch kind {
        case .primary: KColor.accent
        case .secondary: KColor.accentSoft
        case .destructive: KColor.dangerSoft
        }
    }
}

extension ButtonStyle where Self == KButtonStyle {
    static var kPrimary: KButtonStyle { KButtonStyle(kind: .primary) }
    static var kSecondary: KButtonStyle { KButtonStyle(kind: .secondary) }
    static var kDestructive: KButtonStyle { KButtonStyle(kind: .destructive) }
    static func kPrimary(loading: Bool) -> KButtonStyle { KButtonStyle(kind: .primary, isLoading: loading) }
}

// MARK: - Surfaces

struct KCard<Content: View>: View {
    var padding: CGFloat = KSpacing.l
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(KColor.surface, in: RoundedRectangle(cornerRadius: KRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: KRadius.card, style: .continuous).stroke(KColor.separator, lineWidth: 1))
    }
}

struct KScreen<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            KColor.background.ignoresSafeArea()
            content
        }
    }
}

// MARK: - Status

struct StatusBadge: View {
    let status: PaymentStatus

    var body: some View {
        Label(status.title, systemImage: status.symbol)
            .font(.kCaption)
            .padding(.horizontal, KSpacing.m)
            .padding(.vertical, 6)
            .foregroundStyle(status.tint)
            .background(status.softTint, in: Capsule())
            .accessibilityLabel("Status: \(status.title)")
    }
}

extension PaymentStatus {
    var tint: Color {
        switch self {
        case .succeeded: KColor.success
        case .failed: KColor.danger
        case .pending, .awaitingPayer: KColor.warning
        case .created: KColor.accent
        case .cancelled, .expired, .refunded: KColor.textSecondary
        }
    }

    var softTint: Color {
        switch self {
        case .succeeded: KColor.successSoft
        case .failed: KColor.dangerSoft
        case .pending, .awaitingPayer: KColor.warningSoft
        case .created: KColor.accentSoft
        case .cancelled, .expired, .refunded: KColor.neutralSoft
        }
    }

    var symbol: String {
        switch self {
        case .created: "paperplane"
        case .awaitingPayer: "hourglass"
        case .pending: "clock"
        case .succeeded: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .cancelled: "slash.circle"
        case .expired: "timer"
        case .refunded: "arrow.uturn.backward.circle"
        }
    }
}

// MARK: - Messaging

/// Shown wherever a mock provider or mock bank is involved. Never hide this in a simulated flow.
struct SimulationBanner: View {
    var text: LocalizedStringKey = "SIMULATION — no real bank is contacted and no money moves."

    var body: some View {
        Label(text, systemImage: "testtube.2")
            .font(.kCaption)
            .foregroundStyle(KColor.warning)
            .padding(.horizontal, KSpacing.m)
            .padding(.vertical, KSpacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(KColor.warningSoft, in: RoundedRectangle(cornerRadius: KRadius.control, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

struct ErrorBanner: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.kCallout)
            .foregroundStyle(KColor.danger)
            .padding(KSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(KColor.dangerSoft, in: RoundedRectangle(cornerRadius: KRadius.control, style: .continuous))
            .accessibilityAddTraits(.isStaticText)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: Text

    init(symbol: String, title: LocalizedStringKey, message: LocalizedStringKey) {
        self.symbol = symbol
        self.title = title
        self.message = Text(message)
    }

    /// For messages that are already-formatted text (for example an error from the server).
    init(symbol: String, title: LocalizedStringKey, verbatimMessage: String) {
        self.symbol = symbol
        self.title = title
        self.message = Text(verbatim: verbatimMessage)
    }

    var body: some View {
        VStack(spacing: KSpacing.m) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(KColor.textSecondary)
                .accessibilityHidden(true)
            Text(title).font(.kHeadline).foregroundStyle(KColor.textPrimary)
            message.font(.kCallout).foregroundStyle(KColor.textSecondary).multilineTextAlignment(.center)
        }
        .padding(KSpacing.xl)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Form field

struct KField<Content: View>: View {
    let title: LocalizedStringKey
    var footer: LocalizedStringKey?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: KSpacing.s) {
            Text(title).font(.kCaption).foregroundStyle(KColor.textSecondary)
            content
                .font(.kBody)
                .textFieldStyle(.plain)
                .padding(.horizontal, KSpacing.l)
                .frame(minHeight: 52)
                .background(KColor.surface, in: RoundedRectangle(cornerRadius: KRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: KRadius.control, style: .continuous).stroke(KColor.separator, lineWidth: 1))
            if let footer {
                Text(footer).font(.kCaption).foregroundStyle(KColor.textSecondary)
            }
        }
    }
}

// MARK: - Rows

struct RequestRow: View {
    let request: PaymentRequest

    var body: some View {
        let status = request.effectiveStatus()
        HStack(spacing: KSpacing.m) {
            ZStack {
                Circle().fill(status.softTint)
                Image(systemName: status.symbol).foregroundStyle(status.tint)
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: (request.description.isEmpty ? request.reference : request.description) + (request.payerLabel.map { " · " + $0 } ?? ""))
                    .font(.kHeadline).foregroundStyle(KColor.textPrimary).lineLimit(1)
                Text(verbatim: "\(status.title) · \(request.createdAt.kRelative())")
                    .font(.kCallout).foregroundStyle(KColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: KSpacing.s)
            Text(request.amount.formatted).font(.kAmount(.headline))
                .foregroundStyle(status == .succeeded ? KColor.success : KColor.textPrimary)
        }
        .padding(.vertical, KSpacing.s)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct DetailRow: View {
    let label: Text
    let value: String

    init(label: LocalizedStringKey, value: String) {
        self.label = Text(label)
        self.value = value
    }

    /// For labels that are data (a person's name) rather than interface text.
    init(verbatim label: String, value: String) {
        self.label = Text(verbatim: label)
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            label.font(.kCallout).foregroundStyle(KColor.textSecondary)
            Spacer(minLength: KSpacing.l)
            Text(value).font(.kCallout.weight(.medium)).foregroundStyle(KColor.textPrimary).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

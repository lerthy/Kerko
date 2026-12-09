import Foundation

/// Lifecycle of a payment request. Only the server may move a request between states.
nonisolated enum PaymentStatus: String, Codable, Sendable, CaseIterable, Hashable {
    case created
    case awaitingPayer = "awaiting_payer"
    case pending
    case succeeded
    case failed
    case cancelled
    case expired
    case refunded

    /// Permitted transitions. Mirrored in SQL (`kerko_can_transition`) and in the Edge Functions
    /// (`supabase/functions/_shared/state-machine.ts`). Keep all three in sync.
    var allowedNext: Set<PaymentStatus> {
        switch self {
        case .created: [.awaitingPayer, .cancelled, .expired]
        case .awaitingPayer: [.pending, .succeeded, .failed, .cancelled, .expired]
        case .pending: [.succeeded, .failed]
        case .failed: [.awaitingPayer, .cancelled, .expired]   // payer may retry until expiry
        case .succeeded: [.refunded]
        case .cancelled, .expired, .refunded: []
        }
    }

    func canTransition(to next: PaymentStatus) -> Bool { allowedNext.contains(next) }

    var isTerminal: Bool { allowedNext.isEmpty }

    /// A payer may start (or restart) a bank authorization from these states.
    var acceptsPaymentAttempt: Bool { self == .created || self == .awaitingPayer || self == .failed }

    /// States in which an overdue request becomes `expired`. A payment already `pending` at the bank is never expired.
    var expiresWhenOverdue: Bool { acceptsPaymentAttempt }

    var title: String {
        switch self {
        case .created: loc("Not opened yet")
        case .awaitingPayer: loc("Awaiting payer")
        case .pending: loc("Pending")
        case .succeeded: loc("Paid")
        case .failed: loc("Failed")
        case .cancelled: loc("Cancelled")
        case .expired: loc("Expired")
        case .refunded: loc("Refunded")
        }
    }
}

/// Status of a single payment attempt (one bank authorization session).
nonisolated enum AttemptStatus: String, Codable, Sendable, Hashable {
    case awaitingPayer = "awaiting_payer"
    case pending
    case succeeded
    case failed
    case cancelled
    case expired

    var allowedNext: Set<AttemptStatus> {
        switch self {
        case .awaitingPayer: [.pending, .succeeded, .failed, .cancelled, .expired]
        case .pending: [.succeeded, .failed]
        case .succeeded, .failed, .cancelled, .expired: []
        }
    }

    func canTransition(to next: AttemptStatus) -> Bool { allowedNext.contains(next) }
    var isTerminal: Bool { allowedNext.isEmpty }
    var isOpen: Bool { !isTerminal }

    var requestStatus: PaymentStatus {
        switch self {
        case .awaitingPayer: .awaitingPayer
        case .pending: .pending
        case .succeeded: .succeeded
        case .failed: .failed
        case .cancelled: .cancelled
        case .expired: .expired
        }
    }
}

import Foundation

/// Everything the payment core needs from a payment initiation provider (a licensed PISP in production).
///
/// The payment core (``PaymentEngine``) only talks to this protocol. Replacing ``MockPaymentProvider``
/// with a real provider means implementing this protocol server-side; no business logic changes.
/// Provider-specific status strings are normalised into ``ProviderPaymentState`` by the adapter.
nonisolated protocol PaymentProvider: Sendable {
    /// Stable identifier stored on attempts and events, e.g. "mock".
    var id: String { get }

    /// Starts a payment initiation. MUST be idempotent for a given `idempotencyKey`.
    func createInitiationSession(_ input: InitiationInput) async throws -> InitiationSession

    /// Authenticated status query used for polling and reconciliation.
    func paymentStatus(providerReference: String) async throws -> ProviderStatusSnapshot

    /// Verifies authenticity (signature, timestamp) of a provider notification and normalises it.
    /// Throws ``KerkoError/signatureInvalid`` when it cannot be trusted. Never mutates payment state.
    func verifyNotification(body: Data, headers: [String: String], now: Date) throws -> VerifiedProviderEvent

    /// Cancels an initiation session where the provider supports it. Best effort.
    func cancelSession(providerReference: String) async throws
}

nonisolated struct InitiationInput: Sendable, Hashable {
    let requestID: UUID
    let amount: Money
    let reference: String
    let beneficiaryName: String
    let bankCode: String
    let idempotencyKey: String
}

nonisolated struct InitiationSession: Sendable, Hashable {
    let providerReference: String
    let authorizationURL: URL
}

/// Provider-neutral payment state, produced by each adapter's normaliser.
nonisolated enum ProviderPaymentState: String, Codable, Sendable, Hashable {
    case awaitingAuthorization = "awaiting_authorization"
    case pending
    case succeeded
    case failed
    case cancelled

    var attemptStatus: AttemptStatus {
        switch self {
        case .awaitingAuthorization: .awaitingPayer
        case .pending: .pending
        case .succeeded: .succeeded
        case .failed: .failed
        case .cancelled: .cancelled
        }
    }
}

nonisolated struct ProviderStatusSnapshot: Sendable, Hashable {
    let providerReference: String
    let state: ProviderPaymentState
    let amount: Money
}

/// A notification whose authenticity has been verified. Only these may change payment state.
nonisolated struct VerifiedProviderEvent: Sendable, Hashable {
    let eventID: String
    let providerReference: String
    let state: ProviderPaymentState
    let amount: Money
    let occurredAt: Date
}

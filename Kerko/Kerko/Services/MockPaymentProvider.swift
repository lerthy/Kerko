import CryptoKit
import Foundation

/// SIMULATION ONLY. Stands in for a licensed PISP and the payer's bank.
/// No money moves, no real bank is contacted, and no credentials are ever requested.
///
/// It plays both roles of a real integration:
/// - the provider API Kerko calls (`createInitiationSession`, `paymentStatus`, `cancelSession`), and
/// - the provider/bank side that later sends a **signed notification** (`makeSignedNotification`).
actor MockPaymentProvider: PaymentProvider {
    nonisolated let id = "mock"
    nonisolated static let scheme = "kerko-mock"

    private struct Session {
        let amount: Money
        var state: ProviderPaymentState
    }

    private let secret: Data
    private var sessions: [String: Session] = [:]

    /// - Parameter webhookSecret: shared secret used to sign notifications. In production this is an Edge Function secret.
    init(webhookSecret: Data) {
        self.secret = webhookSecret
    }

    // MARK: PaymentProvider

    func createInitiationSession(_ input: InitiationInput) async throws -> InitiationSession {
        // Deterministic reference per idempotency key: repeated calls return the same session.
        let digest = SHA256.hash(data: Data("\(input.requestID)|\(input.idempotencyKey)".utf8))
        let reference = "mock_" + Data(digest).hexString.prefix(24)
        if sessions[reference] == nil {
            sessions[reference] = Session(amount: input.amount, state: .awaitingAuthorization)
        }
        guard let url = URL(string: "\(Self.scheme)://bank/\(input.bankCode)/\(reference)") else {
            throw KerkoError.server("Could not build mock authorization URL")
        }
        return InitiationSession(providerReference: reference, authorizationURL: url)
    }

    func paymentStatus(providerReference: String) async throws -> ProviderStatusSnapshot {
        guard let session = sessions[providerReference] else { throw KerkoError.notFound }
        return ProviderStatusSnapshot(providerReference: providerReference, state: session.state, amount: session.amount)
    }

    nonisolated func verifyNotification(body: Data, headers: [String: String], now: Date) throws -> VerifiedProviderEvent {
        try WebhookSigner.verify(header: headers[WebhookSigner.headerName], body: body, secret: secret, now: now)
        let payload: MockNotificationPayload
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            payload = try decoder.decode(MockNotificationPayload.self, from: body)
        } catch {
            throw KerkoError.signatureInvalid
        }
        return VerifiedProviderEvent(
            eventID: payload.eventID,
            providerReference: payload.providerReference,
            state: payload.status,
            amount: Money(minorUnits: payload.amountMinor),
            occurredAt: payload.occurredAt
        )
    }

    func cancelSession(providerReference: String) async throws {
        guard var session = sessions[providerReference] else { throw KerkoError.notFound }
        if session.state == .awaitingAuthorization { session.state = .cancelled }
        sessions[providerReference] = session
    }

    // MARK: Simulated bank side

    /// Called when the payer taps Approve/Decline on the clearly labelled simulated bank screen.
    /// Produces the signed webhook a real provider would POST to Kerko's backend.
    func makeSignedNotification(
        providerReference: String,
        state: ProviderPaymentState,
        now: Date = .now
    ) throws -> (body: Data, headers: [String: String]) {
        guard var session = sessions[providerReference] else { throw KerkoError.notFound }
        session.state = state
        sessions[providerReference] = session

        let payload = MockNotificationPayload(
            eventID: "evt_" + UUID().uuidString.lowercased(),
            providerReference: providerReference,
            status: state,
            amountMinor: session.amount.minorUnits,
            currency: Money.currencyCode,
            occurredAt: now
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let body = try encoder.encode(payload)
        let signature = WebhookSigner.sign(body: body, secret: secret, timestamp: now)
        return (body, [WebhookSigner.headerName: signature])
    }
}

nonisolated struct MockNotificationPayload: Codable, Sendable {
    let eventID: String
    let providerReference: String
    let status: ProviderPaymentState
    let amountMinor: Int
    let currency: String
    let occurredAt: Date

    enum CodingKeys: String, CodingKey {
        case eventID = "event_id"
        case providerReference = "provider_reference"
        case status
        case amountMinor = "amount_minor"
        case currency
        case occurredAt = "occurred_at"
    }
}

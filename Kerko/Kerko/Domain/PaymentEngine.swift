import CryptoKit
import Foundation

/// Provider-independent payment business rules, expressed as pure mutations of ``LedgerState``.
///
/// This is the single place in the app that decides whether a status change is allowed.
/// The local demo backend wraps it in an actor; the Supabase backend implements the same rules in SQL
/// (`apply_provider_event`) and Edge Functions. The engine never talks to a provider directly.
nonisolated struct LedgerState: Codable, Sendable {
    var requests: [UUID: PaymentRequest] = [:]
    var attempts: [UUID: PaymentAttempt] = [:]
    var events: [PaymentEvent] = []
    /// "<provider>:<eventID>" of every provider notification already applied. Duplicate protection.
    var processedProviderEvents: Set<String> = []
}

nonisolated enum ProviderEventOutcome: Equatable, Sendable {
    case applied(PaymentStatus)
    case duplicate
    case ignoredStale
}

nonisolated struct PaymentEngine: Sendable {
    var state: LedgerState

    init(state: LedgerState = LedgerState()) { self.state = state }

    // MARK: Requests

    mutating func createRequest(
        requesterID: UUID,
        recipientName: String,
        amount: Money,
        description: String,
        expiresInDays: Int,
        payerLabel: String? = nil,
        batchID: UUID? = nil,
        now: Date = .now,
        token: String = SecureToken.generate(),
        reference: String = SecureToken.reference()
    ) throws -> PaymentRequest {
        let name = recipientName.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= RequestLimits.maximumRecipientLength else {
            throw KerkoError.invalidInput(loc("Enter the name the payer will see (up to \(RequestLimits.maximumRecipientLength) characters)."))
        }
        guard text.count <= RequestLimits.maximumDescriptionLength else {
            throw KerkoError.invalidInput(loc("Description is limited to \(RequestLimits.maximumDescriptionLength) characters."))
        }
        guard amount >= RequestLimits.minimumAmount else {
            throw KerkoError.invalidInput(loc("The minimum amount is \(RequestLimits.minimumAmount.formatted)."))
        }
        guard amount <= RequestLimits.maximumAmount else {
            throw KerkoError.invalidInput(loc("The maximum amount in this demo is \(RequestLimits.maximumAmount.formatted)."))
        }
        guard RequestLimits.allowedExpiryDays.contains(expiresInDays) else {
            throw KerkoError.invalidInput(loc("Choose a valid expiry."))
        }

        let request = PaymentRequest(
            id: UUID(), requesterID: requesterID, recipientName: name, amount: amount, description: text,
            reference: reference, status: .created, publicToken: token, createdAt: now, updatedAt: now,
            expiresAt: now.addingTimeInterval(TimeInterval(expiresInDays) * 86_400), paidAt: nil,
            payerLabel: payerLabel, batchID: batchID
        )
        state.requests[request.id] = request
        record(.requestCreated, request: request, from: nil, to: .created, source: "requester", detail: "Request created for \(amount.formatted)", now: now)
        return request
    }

    /// The requester records that they returned the money **outside Kërko**. This only updates the record:
    /// no money moves and nothing is verified by a bank. The event says so.
    mutating func recordRefund(id: UUID, requesterID: UUID, now: Date = .now) throws {
        guard var request = state.requests[id], request.requesterID == requesterID else { throw KerkoError.notFound }
        guard request.status.canTransition(to: .refunded) else {
            throw KerkoError.invalidTransition(from: request.status, to: .refunded)
        }
        let previous = request.status
        request.status = .refunded
        request.updatedAt = now
        state.requests[id] = request
        record(.statusChanged, request: request, from: previous, to: .refunded, source: "requester",
               detail: "Refund recorded by the requester (not verified by a bank)", now: now)
    }

    func request(forToken token: String) -> PaymentRequest? {
        state.requests.values.first { $0.publicToken == token }
    }

    /// Requester cancels. Not allowed once a bank payment is in flight.
    mutating func cancelRequest(id: UUID, requesterID: UUID, now: Date = .now) throws {
        guard var request = state.requests[id], request.requesterID == requesterID else { throw KerkoError.notFound }
        expireIfOverdue(&request, now: now)
        guard request.status.canTransition(to: .cancelled) else {
            throw KerkoError.invalidTransition(from: request.status, to: .cancelled)
        }
        if hasPendingAttempt(requestID: id) {
            throw KerkoError.notPayable(loc("A bank payment is already in progress and can't be cancelled."))
        }
        // Close any open (not yet in-flight) attempts so a late payer cannot complete them.
        for attempt in state.attempts.values where attempt.requestID == id && attempt.status.isOpen {
            var a = attempt
            a.status = .cancelled
            a.updatedAt = now
            state.attempts[a.id] = a
        }
        let previous = request.status
        request.status = .cancelled
        request.updatedAt = now
        state.requests[id] = request
        record(.requestCancelled, request: request, from: previous, to: .cancelled, source: "requester", detail: "Cancelled by requester", now: now)
    }

    /// Marks overdue open requests as expired. Run lazily on reads and periodically on the server.
    mutating func expireOverdueRequests(now: Date = .now) {
        for id in Array(state.requests.keys) {
            guard var request = state.requests[id] else { continue }
            if expireIfOverdue(&request, now: now) { state.requests[id] = request }
        }
    }

    @discardableResult
    private mutating func expireIfOverdue(_ request: inout PaymentRequest, now: Date) -> Bool {
        guard request.status.expiresWhenOverdue, request.expiresAt <= now, !hasPendingAttempt(requestID: request.id) else { return false }
        let previous = request.status
        request.status = .expired
        request.updatedAt = now
        for attempt in state.attempts.values where attempt.requestID == request.id && attempt.status.isOpen {
            var a = attempt
            a.status = .expired
            a.updatedAt = now
            state.attempts[a.id] = a
        }
        state.requests[request.id] = request
        record(.requestExpired, request: request, from: previous, to: .expired, source: "system", detail: "Request passed its expiry time", now: now)
        return true
    }

    // MARK: Attempts

    /// Returns an existing attempt for this idempotency key, so retries and double-taps never create duplicates.
    func existingAttempt(requestID: UUID, idempotencyKey: String) -> PaymentAttempt? {
        state.attempts.values.first { $0.requestID == requestID && $0.idempotencyKey == idempotencyKey }
    }

    /// Validates that a payment attempt may start for the token. Call before contacting the provider.
    mutating func validatePayable(token: String, now: Date = .now) throws -> PaymentRequest {
        guard var request = request(forToken: token) else { throw KerkoError.notFound }
        expireIfOverdue(&request, now: now)
        guard request.status.acceptsPaymentAttempt else {
            throw KerkoError.notPayable(Self.explain(request.status))
        }
        return request
    }

    /// Records a provider-accepted initiation session as a new attempt and moves the request to `awaiting_payer`.
    mutating func recordAttempt(
        request: PaymentRequest, bankCode: String, providerID: String, session: InitiationSession,
        idempotencyKey: String, now: Date = .now
    ) throws -> PaymentAttempt {
        guard var current = state.requests[request.id], current.status.acceptsPaymentAttempt else {
            throw KerkoError.notPayable(Self.explain(state.requests[request.id]?.status ?? .cancelled))
        }
        // Supersede abandoned attempts for this request.
        for open in state.attempts.values where open.requestID == current.id && open.status == .awaitingPayer {
            var a = open
            a.status = .cancelled
            a.updatedAt = now
            state.attempts[a.id] = a
        }
        let attempt = PaymentAttempt(
            id: UUID(), requestID: current.id, provider: providerID, providerReference: session.providerReference,
            bankCode: bankCode, amount: current.amount, status: .awaitingPayer, authorizationURL: session.authorizationURL,
            idempotencyKey: idempotencyKey, createdAt: now, updatedAt: now
        )
        state.attempts[attempt.id] = attempt
        record(.attemptCreated, request: current, attempt: attempt, from: nil, to: nil, source: "payer",
               detail: "Payment attempt started with \(bankCode) via \(providerID)", now: now)

        if current.status != .awaitingPayer {
            let previous = current.status
            guard previous.canTransition(to: .awaitingPayer) else {
                throw KerkoError.invalidTransition(from: previous, to: .awaitingPayer)
            }
            current.status = .awaitingPayer
            current.updatedAt = now
            state.requests[current.id] = current
            record(.statusChanged, request: current, attempt: attempt, from: previous, to: .awaitingPayer, source: "system",
                   detail: "Awaiting payer authorization", now: now)
        }
        return attempt
    }

    // MARK: Provider notifications

    /// Applies a **verified** provider event. Idempotent and order-tolerant.
    /// The caller must have verified authenticity via ``PaymentProvider/verifyNotification(body:headers:now:)``.
    mutating func applyProviderEvent(_ event: VerifiedProviderEvent, providerID: String, now: Date = .now) throws -> ProviderEventOutcome {
        let key = "\(providerID):\(event.eventID)"
        guard let attempt = state.attempts.values.first(where: { $0.provider == providerID && $0.providerReference == event.providerReference }),
              var request = state.requests[attempt.requestID] else {
            throw KerkoError.notFound
        }
        if state.processedProviderEvents.contains(key) {
            record(.duplicateEventIgnored, request: request, attempt: attempt, from: nil, to: nil, source: "provider",
                   detail: "Duplicate notification \(event.eventID.prefix(12))… ignored", now: now)
            return .duplicate
        }
        guard event.amount == attempt.amount else {
            record(.providerEventRejected, request: request, attempt: attempt, from: nil, to: nil, source: "provider",
                   detail: "Amount mismatch: provider reported \(event.amount.formatted), expected \(attempt.amount.formatted). Needs reconciliation.", now: now)
            throw KerkoError.amountMismatch
        }
        state.processedProviderEvents.insert(key)

        let target = event.state.attemptStatus
        var updatedAttempt = attempt
        if attempt.status == target || attempt.status.isTerminal || !attempt.status.canTransition(to: target) {
            // Out-of-order or repeated state (e.g. "pending" after "succeeded"): keep history, change nothing.
            let late = attempt.status == .cancelled || attempt.status == .expired
            record(late ? .providerEventRejected : .duplicateEventIgnored, request: request, attempt: attempt, from: nil, to: nil, source: "provider",
                   detail: late && target == .succeeded
                    ? "Payment reported as succeeded after the attempt was \(attempt.status.rawValue). RECONCILIATION REQUIRED."
                    : "Stale notification (\(event.state.rawValue)) ignored; attempt is \(attempt.status.rawValue)",
                   now: now)
            return .ignoredStale
        }

        updatedAttempt.status = target
        updatedAttempt.updatedAt = now
        state.attempts[attempt.id] = updatedAttempt
        record(.providerEventAccepted, request: request, attempt: updatedAttempt, from: nil, to: nil, source: "provider",
               detail: "Provider notification verified: \(event.state.rawValue)", now: now)

        let next = target.requestStatus
        let previous = request.status
        guard previous.canTransition(to: next) else {
            record(.providerEventRejected, request: request, attempt: updatedAttempt, from: previous, to: next, source: "system",
                   detail: "Request is \(previous.rawValue); cannot become \(next.rawValue). RECONCILIATION REQUIRED.", now: now)
            return .ignoredStale
        }
        request.status = next
        request.updatedAt = now
        if next == .succeeded { request.paidAt = event.occurredAt }
        state.requests[request.id] = request
        record(.statusChanged, request: request, attempt: updatedAttempt, from: previous, to: next, source: "provider",
               detail: "Request is now \(next.title.lowercased())", now: now)
        return .applied(next)
    }

    // MARK: Queries

    func events(forRequest id: UUID) -> [PaymentEvent] {
        state.events.filter { $0.requestID == id }.sorted { $0.createdAt < $1.createdAt }
    }

    func publicCheckout(token: String, now: Date = .now) -> PublicCheckout? {
        guard let r = request(forToken: token) else { return nil }
        return PublicCheckout(token: r.publicToken, recipientName: r.recipientName, amount: r.amount, description: r.description,
                              reference: r.reference, status: r.effectiveStatus(now: now), expiresAt: r.expiresAt,
                              requesterRef: Self.requesterRef(for: r.requesterID))
    }

    // MARK: Helpers

    /// Stable, opaque id for a requester (so payers can block them) that does not reveal the account id.
    static func requesterRef(for requesterID: UUID) -> String {
        String(Data(SHA256.hash(data: Data("kerko-requester|\(requesterID.uuidString)".utf8))).hexString.prefix(16))
    }

    private func hasPendingAttempt(requestID: UUID) -> Bool {
        state.attempts.values.contains { $0.requestID == requestID && $0.status == .pending }
    }

    static func explain(_ status: PaymentStatus) -> String {
        switch status {
        case .succeeded: loc("This request has already been paid.")
        case .pending: loc("A payment for this request is already in progress.")
        case .cancelled: loc("This request was cancelled by the requester.")
        case .expired: loc("This request has expired.")
        case .refunded: loc("This request was refunded.")
        default: loc("This request can't be paid right now.")
        }
    }

    private mutating func record(
        _ type: PaymentEventType, request: PaymentRequest, attempt: PaymentAttempt? = nil,
        from: PaymentStatus?, to: PaymentStatus?, source: String, detail: String, now: Date
    ) {
        state.events.append(PaymentEvent(
            id: UUID(), requestID: request.id, attemptID: attempt?.id, type: type,
            fromStatus: from, toStatus: to, source: source, detail: detail, createdAt: now
        ))
    }
}

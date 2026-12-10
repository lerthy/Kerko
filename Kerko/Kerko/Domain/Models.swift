import Foundation

nonisolated struct UserProfile: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var displayName: String
    var email: String
    let createdAt: Date
}

nonisolated struct PaymentRequest: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let requesterID: UUID
    var recipientName: String
    var amount: Money
    var description: String
    /// Short human-readable reference shown to the payer, e.g. "KRK-7F3Q9".
    var reference: String
    var status: PaymentStatus
    /// Unguessable token used in the public link. Never a sequential id.
    let publicToken: String
    let createdAt: Date
    var updatedAt: Date
    var expiresAt: Date
    var paidAt: Date?
    /// Set when one request was sent to several people: who this particular link is for.
    var payerLabel: String? = nil
    /// Requests created together ("ask four friends for 10 euros each") share a batch id.
    var batchID: UUID? = nil
    /// Storage path of the photo the requester attached (Supabase only). Never shown to anyone without a signed link.
    var receiptPath: String? = nil

    /// Status as the user should see it right now: an overdue open request is shown as expired
    /// even if the server sweep has not run yet. The server remains the source of truth.
    func effectiveStatus(now: Date = .now) -> PaymentStatus {
        if status.expiresWhenOverdue, expiresAt <= now { return .expired }
        return status
    }

    var isOpen: Bool { !status.isTerminal && status != .succeeded }
}

nonisolated struct PaymentAttempt: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let requestID: UUID
    var provider: String
    var providerReference: String
    var bankCode: String
    var amount: Money
    var status: AttemptStatus
    var authorizationURL: URL
    let idempotencyKey: String
    let createdAt: Date
    var updatedAt: Date
}

nonisolated enum PaymentEventType: String, Codable, Sendable, Hashable {
    case requestCreated = "request_created"
    case checkoutViewed = "checkout_viewed"
    case attemptCreated = "attempt_created"
    case providerEventAccepted = "provider_event_accepted"
    case providerEventRejected = "provider_event_rejected"
    case duplicateEventIgnored = "duplicate_event_ignored"
    case statusChanged = "status_changed"
    case requestCancelled = "request_cancelled"
    case requestExpired = "request_expired"
}

/// Append-only audit record. Never updated or deleted.
nonisolated struct PaymentEvent: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let requestID: UUID
    let attemptID: UUID?
    let type: PaymentEventType
    let fromStatus: PaymentStatus?
    let toStatus: PaymentStatus?
    /// "requester", "payer", "provider", "system"
    let source: String
    let detail: String
    let createdAt: Date

    /// The event in the current language. `detail` stays English for audit exports; the interface uses this.
    var localizedText: String {
        switch type {
        case .requestCreated: loc("Request created")
        case .checkoutViewed: loc("The payer opened the link")
        case .attemptCreated: loc("Payment attempt started")
        case .providerEventAccepted: loc("Provider notification verified")
        case .providerEventRejected:
            detail.contains("RECONCILIATION")
                ? loc("A payment was reported after the request was closed. Needs manual review.")
                : loc("A notification was rejected and needs review")
        case .duplicateEventIgnored: loc("Duplicate or out-of-order notification ignored")
        case .statusChanged:
            toStatus == .awaitingPayer
                ? loc("Awaiting payer authorization")
                : toStatus == .refunded && source == "requester"
                ? loc("Refund recorded by the requester. Kërko doesn't move or verify this money.")
                : loc("Request is now \((toStatus ?? .created).title.lowercased())")
        case .requestCancelled: loc("Cancelled by requester")
        case .requestExpired: loc("The request passed its expiry time")
        }
    }

    var sourceTitle: String {
        switch source {
        case "requester": loc("Requester")
        case "payer": loc("Payer")
        case "provider": loc("Provider")
        default: loc("System")
        }
    }
}

/// A bank shown on the payer checkout. In this build every bank is a clearly labelled simulation.
nonisolated struct Bank: Identifiable, Hashable, Codable, Sendable {
    var id: String { code }
    let code: String
    let name: String
    let isSimulation: Bool

    static let demoBanks: [Bank] = [
        Bank(code: "DEMO_DARDANIA", name: "Demo Bank Dardania", isSimulation: true),
        Bank(code: "DEMO_RUGOVA", name: "Demo Bank Rugova", isSimulation: true),
        Bank(code: "DEMO_SHARRI", name: "Demo Bank Sharri", isSimulation: true),
    ]
}

/// What the payer is allowed to see about a request. Deliberately minimal.
nonisolated struct PublicCheckout: Hashable, Codable, Sendable {
    let token: String
    let recipientName: String
    let amount: Money
    let description: String
    let reference: String
    let status: PaymentStatus
    let expiresAt: Date
    /// Opaque, stable id for "who is asking", so a payer can block a requester without ever seeing account ids.
    var requesterRef: String = ""

    var isPayable: Bool { status.acceptsPaymentAttempt && expiresAt > .now }
}

/// Returned to the payer after starting a bank authorization. Contains no proof of payment.
nonisolated struct CheckoutSession: Hashable, Codable, Sendable {
    let attemptID: UUID
    let providerReference: String
    let bankCode: String
    /// Where the payer authorizes. For the mock provider this is an in-app simulated bank screen.
    let authorizationURL: URL
}

nonisolated enum MockBankDecision: String, Codable, Sendable {
    case approve
    case decline
}

nonisolated enum KerkoError: LocalizedError, Equatable, Sendable {
    case invalidInput(String)
    case notAuthenticated
    case emailAlreadyRegistered
    case emailConfirmationRequired
    case groupsUnavailable
    case invalidCredentials
    case notFound
    case notPayable(String)
    case invalidTransition(from: PaymentStatus, to: PaymentStatus)
    case signatureInvalid
    case replayedNotification
    case amountMismatch
    case network(String)
    case server(String)
    case notConfigured
    case forbidden(String)
    case conflict(String)
    case rateLimited(retryAfter: Int)

    var errorDescription: String? {
        switch self {
        case .invalidInput(let m): m
        case .notAuthenticated: loc("Please sign in to continue.")
        case .emailAlreadyRegistered: loc("An account with this email already exists.")
        case .emailConfirmationRequired: loc("Check your email to confirm your account, then sign in.")
        case .groupsUnavailable: loc("Groups aren't on the live backend yet. They work in local demo mode.")
        case .invalidCredentials: loc("The email or password is incorrect.")
        case .notFound: loc("We couldn't find that payment request.")
        case .notPayable(let m): m
        case .invalidTransition(let from, let to): loc("This request is \(from.title.lowercased()), so it can't become \(to.title.lowercased()).")
        case .signatureInvalid: loc("The provider notification could not be verified.")
        case .replayedNotification: loc("This provider notification was already processed.")
        case .amountMismatch: loc("The reported amount does not match the request.")
        case .network(let m): loc("Network problem: \(m)")
        case .server(let m): loc("Server error: \(m)")
        case .notConfigured: loc("Supabase is not configured. Using local demo mode.")
        case .forbidden(let m): m
        case .conflict(let m): m
        case .rateLimited(let seconds): loc("Too many attempts. Try again in \(seconds) seconds.")
        }
    }
}

nonisolated enum ReportReason: String, Codable, CaseIterable, Identifiable, Sendable {
    case scam, impersonation, abusive, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .scam: loc("It looks like a scam")
        case .impersonation: loc("Someone is pretending to be another person")
        case .abusive: loc("It is abusive or harassing")
        case .other: loc("Something else")
        }
    }
}

/// A payer's report about a request. Reports are for human review; they never cancel a request automatically.
nonisolated struct RequestReport: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let requestID: UUID
    let reason: ReportReason
    let createdAt: Date
}

import Foundation
import Observation

/// Drives the public payer journey. It holds no authority over payment status: after the (mock) bank decision
/// it only **asks the server** for the verified status.
@Observable
final class CheckoutViewModel {
    enum Step: Equatable {
        case loading
        case summary
        case banks
        case authorizing
        case verifying
        case succeeded
        case failed
        case unavailable(String)
        case loadFailed(String)
    }

    private(set) var step: Step = .loading
    private(set) var checkout: PublicCheckout?
    private(set) var banks: [Bank] = []
    private(set) var selectedBank: Bank?
    private(set) var session: CheckoutSession?
    private(set) var isWorking = false
    private(set) var errorMessage: String?
    /// Confirmation shown after a report is sent (or why it failed).
    var notice: String?
    /// True when the provider has not yet given a final answer after waiting.
    private(set) var stillConfirming = false

    private let token: String
    private let repository: any CheckoutRepository
    private let safety: SafetyStore?
    private var idempotencyKey = UUID().uuidString
    private let pollAttempts: Int
    private let pollInterval: Duration

    init(token: String, repository: any CheckoutRepository, safety: SafetyStore? = nil, pollAttempts: Int = 12, pollInterval: Duration = .milliseconds(500)) {
        self.token = token
        self.repository = repository
        self.safety = safety
        self.pollAttempts = pollAttempts
        self.pollInterval = pollInterval
    }

    func load() async {
        step = .loading
        do {
            async let c = repository.checkout(token: token)
            async let b = repository.banks()
            let (loaded, banks) = try await (c, b)
            checkout = loaded
            self.banks = banks
            if let safety, safety.isBlocked(loaded.requesterRef) {
                step = .unavailable(loc("You blocked this requester. You can unblock them in Profile to pay this request."))
                return
            }
            step = loaded.isPayable ? .summary : .unavailable(Self.message(for: loaded))
        } catch KerkoError.notFound {
            step = .unavailable(loc("This payment link isn't valid. Ask the sender for a new one."))
        } catch {
            step = .loadFailed(error.localizedDescription)
        }
    }

    func continueToBanks() { step = .banks }

    /// Sends a report for human review. Reporting never cancels the request by itself.
    func report(_ reason: ReportReason) async {
        do {
            try await repository.report(token: token, reason: reason)
            notice = loc("Thanks. A person will review this request. Reporting doesn't cancel it automatically.")
        } catch {
            notice = error.localizedDescription
        }
    }

    func blockRequester() {
        guard let checkout, let safety else { return }
        safety.block(ref: checkout.requesterRef, name: checkout.recipientName)
        step = .unavailable(loc("You blocked this requester. You can unblock them in Profile to pay this request."))
    }

    func select(bank: Bank) async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        selectedBank = bank
        defer { isWorking = false }
        do {
            // The same key is reused for repeated taps on the same bank, so retries never create duplicate attempts.
            session = try await repository.initiate(token: token, bankCode: bank.code, idempotencyKey: idempotencyKey)
            step = .authorizing
        } catch {
            errorMessage = error.localizedDescription
            if case KerkoError.notPayable = error { await load() }
        }
    }

    func cancelAuthorization() {
        // A new bank choice is a new attempt.
        idempotencyKey = UUID().uuidString
        session = nil
        step = .banks
    }

    /// Simulation only: the payer pressed Approve/Decline on the mock bank screen.
    func submitMockDecision(_ decision: MockBankDecision) async {
        guard let session, !isWorking else { return }
        isWorking = true
        errorMessage = nil
        do {
            try await repository.submitMockBankDecision(session: session, decision: decision)
        } catch {
            errorMessage = error.localizedDescription
            isWorking = false
            return
        }
        isWorking = false
        await confirmWithServer()
    }

    /// Reads the verified status from the server. Never infers success from the bank screen.
    func confirmWithServer() async {
        step = .verifying
        stillConfirming = false
        for attempt in 0..<pollAttempts {
            if Task.isCancelled { return }
            if let latest = try? await repository.checkout(token: token) {
                checkout = latest
                switch latest.status {
                case .succeeded:
                    step = .succeeded
                    Haptics.success()
                    return
                case .failed:
                    step = .failed
                    Haptics.error()
                    return
                case .cancelled, .expired, .refunded:
                    step = .unavailable(Self.message(for: latest))
                    return
                case .created, .awaitingPayer, .pending:
                    break
                }
            }
            if attempt < pollAttempts - 1 { try? await Task.sleep(for: pollInterval) }
        }
        stillConfirming = true
    }

    func retryAfterFailure() {
        idempotencyKey = UUID().uuidString
        session = nil
        errorMessage = nil
        step = .banks
    }

    static func message(for checkout: PublicCheckout) -> String {
        if checkout.status.expiresWhenOverdue && checkout.expiresAt <= .now { return PaymentEngine.explain(.expired) }
        return PaymentEngine.explain(checkout.status)
    }
}

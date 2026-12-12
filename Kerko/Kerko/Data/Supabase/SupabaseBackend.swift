import Foundation
import Security

/// Supabase implementation of the data layer using plain REST (GoTrue, PostgREST, Edge Functions) over URLSession.
/// No SDK dependency. Uses **only** the public anon key; every table is protected by Row Level Security and all
/// payment status changes happen server-side. See `supabase/` and `docs/SUPABASE_SETUP.md`.
///
/// NOTE: written against the schema in `supabase/migrations`. It has not been exercised against a live project in
/// this repository's CI (no credentials available); treat it as untested until you follow the setup guide.
actor SupabaseBackend: AuthRepository, PaymentRequestRepository, CheckoutRepository {
    struct Configuration: Sendable {
        let projectURL: URL
        let anonKey: String
    }

    private struct StoredSession: Codable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        var userID: UUID
    }

    let config: Configuration
    private let http: URLSession
    private let keychain: KeychainStore
    private var session: StoredSession?
    private var profile: UserProfile?

    init(configuration: Configuration, urlSession: URLSession = .shared, keychain: KeychainStore = KeychainStore(service: "com.kerko.session")) {
        self.config = configuration
        self.http = urlSession
        self.keychain = keychain
        if let data = keychain.read(), let stored = try? Self.decoder.decode(StoredSession.self, from: data) {
            self.session = stored
        }
    }

    // MARK: Auth

    func restoreSession() async -> UserProfile? {
        guard session != nil else { return nil }
        do {
            let user = try await loadProfile()
            profile = user
            return user
        } catch {
            return nil
        }
    }

    func signUp(displayName: String, email: String, password: String) async throws -> UserProfile {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw KerkoError.invalidInput("Enter your name.") }
        guard password.count >= 8 else { throw KerkoError.invalidInput("Use a password with at least 8 characters.") }
        let body = try JSONSerialization.data(withJSONObject: ["email": email.trimmingCharacters(in: .whitespaces).lowercased(), "password": password, "data": ["display_name": name]])
        let data = try await send("POST", "/auth/v1/signup", body: body, auth: .anon)
        guard let auth = try? Self.decoder.decode(AuthResponse.self, from: data), auth.accessToken != nil else {
            throw KerkoError.emailConfirmationRequired
        }
        try store(auth)
        let user = try await loadProfile()
        profile = user
        return user
    }

    func signIn(email: String, password: String) async throws -> UserProfile {
        let body = try JSONSerialization.data(withJSONObject: ["email": email.trimmingCharacters(in: .whitespaces).lowercased(), "password": password])
        let data: Data
        do {
            data = try await send("POST", "/auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "password")], body: body, auth: .anon)
        } catch KerkoError.server {
            throw KerkoError.invalidCredentials
        }
        let auth = try Self.decoder.decode(AuthResponse.self, from: data)
        try store(auth)
        let user = try await loadProfile()
        profile = user
        return user
    }

    func requestPasswordReset(email: String, redirectTo: URL) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["email": email.trimmingCharacters(in: .whitespaces).lowercased()])
        _ = try await send("POST", "/auth/v1/recover", query: [URLQueryItem(name: "redirect_to", value: redirectTo.absoluteString)], body: body, auth: .anon)
    }

    func signOut() async {
        _ = try? await send("POST", "/auth/v1/logout", auth: .user)
        session = nil
        profile = nil
        keychain.delete()
    }

    func updateDisplayName(_ name: String) async throws -> UserProfile {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw KerkoError.invalidInput("Enter your name.") }
        guard let id = session?.userID else { throw KerkoError.notAuthenticated }
        let body = try JSONSerialization.data(withJSONObject: ["display_name": trimmed])
        _ = try await send("PATCH", "/rest/v1/profiles", query: [URLQueryItem(name: "id", value: "eq.\(id.uuidString)")], body: body, auth: .user)
        let user = try await loadProfile()
        profile = user
        return user
    }

    private func loadProfile() async throws -> UserProfile {
        guard let id = session?.userID else { throw KerkoError.notAuthenticated }
        let data = try await send("GET", "/rest/v1/profiles",
                                  query: [URLQueryItem(name: "id", value: "eq.\(id.uuidString)"), URLQueryItem(name: "select", value: "id,display_name,email,created_at")],
                                  auth: .user)
        guard let dto = try Self.decoder.decode([ProfileDTO].self, from: data).first else { throw KerkoError.notAuthenticated }
        return UserProfile(id: dto.id, displayName: dto.displayName, email: dto.email ?? "", createdAt: dto.createdAt)
    }

    // MARK: Payment requests

    func list() async throws -> [PaymentRequest] {
        let data = try await send("GET", "/rest/v1/payment_requests",
                                  query: [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "order", value: "created_at.desc")], auth: .user)
        return try Self.decoder.decode([PaymentRequestDTO].self, from: data).map(\.model)
    }

    func request(id: UUID) async throws -> PaymentRequest {
        let data = try await send("GET", "/rest/v1/payment_requests",
                                  query: [URLQueryItem(name: "id", value: "eq.\(id.uuidString)"), URLQueryItem(name: "select", value: "*")], auth: .user)
        guard let dto = try Self.decoder.decode([PaymentRequestDTO].self, from: data).first else { throw KerkoError.notFound }
        return dto.model
    }

    func create(recipientName: String, amount: Money, description: String, expiresInDays: Int) async throws -> PaymentRequest {
        let body = try JSONSerialization.data(withJSONObject: [
            "p_recipient_name": recipientName, "p_amount_minor": amount.minorUnits,
            "p_description": description, "p_expires_in_days": expiresInDays,
        ] as [String: Any])
        let data = try await send("POST", "/rest/v1/rpc/create_payment_request", body: body, auth: .user)
        return try Self.decoder.decode(PaymentRequestDTO.self, from: data).model
    }

    func cancel(id: UUID) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["p_request_id": id.uuidString])
        _ = try await send("POST", "/rest/v1/rpc/cancel_payment_request", body: body, auth: .user)
    }

    func events(requestID: UUID) async throws -> [PaymentEvent] {
        let data = try await send("GET", "/rest/v1/payment_events",
                                  query: [URLQueryItem(name: "request_id", value: "eq.\(requestID.uuidString)"),
                                          URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "order", value: "created_at.asc")], auth: .user)
        return try Self.decoder.decode([PaymentEventDTO].self, from: data).map(\.model)
    }

    // MARK: Checkout (anonymous)

    func banks() async throws -> [Bank] {
        let data = try await send("GET", "/rest/v1/supported_banks",
                                  query: [URLQueryItem(name: "is_active", value: "eq.true"), URLQueryItem(name: "select", value: "code,name,is_simulation"),
                                          URLQueryItem(name: "order", value: "name.asc")], auth: .anon)
        return try Self.decoder.decode([BankDTO].self, from: data).map { Bank(code: $0.code, name: $0.name, isSimulation: $0.isSimulation) }
    }

    func checkout(token: String) async throws -> PublicCheckout {
        guard SecureToken.isWellFormed(token) else { throw KerkoError.notFound }
        let body = try JSONSerialization.data(withJSONObject: ["p_token": token])
        let data = try await send("POST", "/rest/v1/rpc/get_public_checkout", body: body, auth: .anon)
        guard let dto = try? Self.decoder.decode(PublicCheckoutDTO.self, from: data) else { throw KerkoError.notFound }
        return PublicCheckout(token: token, recipientName: dto.recipientName, amount: Money(minorUnits: dto.amountMinor),
                              description: dto.description ?? "", reference: dto.reference, status: dto.status, expiresAt: dto.expiresAt)
    }

    func initiate(token: String, bankCode: String, idempotencyKey: String) async throws -> CheckoutSession {
        let body = try JSONSerialization.data(withJSONObject: ["token": token, "bank_code": bankCode, "idempotency_key": idempotencyKey])
        let data = try await send("POST", "/functions/v1/checkout-initiate", body: body, auth: .anon)
        let dto = try Self.decoder.decode(SessionDTO.self, from: data)
        guard let url = URL(string: dto.authorizationUrl) else { throw KerkoError.server("Invalid authorization URL") }
        return CheckoutSession(attemptID: dto.attemptId, providerReference: dto.providerReference, bankCode: dto.bankCode, authorizationURL: url)
    }

    func submitMockBankDecision(session: CheckoutSession, decision: MockBankDecision) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["provider_reference": session.providerReference, "decision": decision.rawValue])
        _ = try await send("POST", "/functions/v1/mock-bank-decision", body: body, auth: .anon)
    }

    // MARK: HTTP

    enum AuthKind { case anon, user }

    /// The signed-in user id (storage paths start with it).
    func currentUserID() throws -> UUID {
        guard let id = session?.userID else { throw KerkoError.notAuthenticated }
        return id
    }

    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
                      auth: AuthKind, contentType: String = "application/json", retriedAfterRefresh: Bool = false) async throws -> Data {
        guard var components = URLComponents(url: config.projectURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw KerkoError.server("Invalid URL")
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw KerkoError.server("Invalid URL") }

        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        switch auth {
        case .anon:
            // Legacy anon keys are JWTs and double as a bearer token. Newer publishable keys ("sb_publishable_…")
            // are not JWTs and must only be sent in the `apikey` header.
            if config.anonKey.hasPrefix("eyJ") { request.setValue("Bearer \(config.anonKey)", forHTTPHeaderField: "Authorization") }
        case .user:
            guard session != nil else { throw KerkoError.notAuthenticated }
            try await refreshIfNeeded()
            guard let token = session?.accessToken else { throw KerkoError.notAuthenticated }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await http.data(for: request)
        } catch {
            throw KerkoError.network((error as? URLError)?.localizedDescription ?? error.localizedDescription)
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw KerkoError.server("No response") }
        if (200..<300).contains(status) { return data }

        if status == 401, auth == .user, !retriedAfterRefresh {
            // Another call may already have refreshed (tokens rotate); only refresh if ours is still the current one.
            if session?.accessToken == request.value(forHTTPHeaderField: "Authorization")?.replacingOccurrences(of: "Bearer ", with: "") { try await refresh() }
            return try await send(method, path, query: query, body: body, auth: auth, contentType: contentType, retriedAfterRefresh: true)
        }
        throw Self.mapError(status: status, data: data)
    }

    private static func mapError(status: Int, data: Data) -> KerkoError {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = (object?["message"] ?? object?["msg"] ?? object?["error_description"] ?? object?["error"]) as? String ?? "HTTP \(status)"
        // Database functions raise `kerko:<code>:<detail>`; Edge Functions return the same in `error`.
        if let range = message.range(of: "kerko:") {
            let parts = message[range.upperBound...].split(separator: ":", maxSplits: 1).map(String.init)
            let detail = parts.count > 1 ? parts[1] : ""
            switch parts.first {
            case "not_found": return .notFound
            case "not_payable": return .notPayable(detail.isEmpty ? "This request can't be paid right now." : detail)
            case "invalid_input": return .invalidInput(detail)
            case "not_authenticated": return .notAuthenticated
            case "forbidden": return .forbidden(detail)
            case "conflict": return .conflict(detail)
            default: break
            }
        }
        if status == 401 || status == 403 { return .notAuthenticated }
        if message.localizedCaseInsensitiveContains("already registered") { return .emailAlreadyRegistered }
        return .server(message)
    }

    // MARK: Tokens

    private func store(_ auth: AuthResponse) throws {
        guard let access = auth.accessToken, let refresh = auth.refreshToken, let user = auth.user else { throw KerkoError.invalidCredentials }
        let stored = StoredSession(accessToken: access, refreshToken: refresh,
                                   expiresAt: Date().addingTimeInterval(TimeInterval(auth.expiresIn ?? 3600)), userID: user.id)
        session = stored
        if let data = try? Self.encoder.encode(stored) { keychain.write(data) }
    }

    private func refreshIfNeeded() async throws {
        if let s = session, s.expiresAt.timeIntervalSinceNow < 60 { try await refresh() }
    }

    private func refresh() async throws {
        guard let refreshToken = session?.refreshToken else { throw KerkoError.notAuthenticated }
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])
        do {
            let data = try await send("POST", "/auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "refresh_token")], body: body, auth: .anon)
            try store(try Self.decoder.decode(AuthResponse.self, from: data))
        } catch {
            // Only drop the session if it is still the one that failed: a stale request must not wipe a newer sign-in.
            if session?.refreshToken == refreshToken {
                session = nil
                keychain.delete()
            }
            throw KerkoError.notAuthenticated
        }
    }

    // MARK: Coding

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            if let date = SupabaseDate.parse(raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(raw)"))
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()
}

nonisolated enum SupabaseDate {
    /// Postgres emits microseconds ("…:33.123456+00:00"); ISO8601DateFormatter only needs milliseconds.
    static func parse(_ raw: String) -> Date? {
        var text = raw
        if let dot = text.firstIndex(of: "."), let tz = text[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let fraction = text[text.index(after: dot)..<tz].prefix(3)
            text = String(text[..<dot]) + "." + fraction + String(text[tz...])
        }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFraction.date(from: text) { return d }
        return ISO8601DateFormatter().date(from: raw)
    }
}

// MARK: - DTOs

private nonisolated struct AuthResponse: Decodable {
    struct User: Decodable { let id: UUID }
    let accessToken: String?
    let refreshToken: String?
    let expiresIn: Int?
    let user: User?
}

private nonisolated struct ProfileDTO: Decodable {
    let id: UUID
    let displayName: String
    let email: String?
    let createdAt: Date
}

private nonisolated struct PaymentRequestDTO: Decodable {
    let id: UUID
    let requesterId: UUID
    let recipientName: String
    let amountMinor: Int
    let description: String?
    let reference: String
    let status: PaymentStatus
    let publicToken: String
    let createdAt: Date
    let updatedAt: Date
    let expiresAt: Date
    let paidAt: Date?
    let receiptPath: String?

    var model: PaymentRequest {
        PaymentRequest(id: id, requesterID: requesterId, recipientName: recipientName, amount: Money(minorUnits: amountMinor),
                       description: description ?? "", reference: reference, status: status, publicToken: publicToken,
                       createdAt: createdAt, updatedAt: updatedAt, expiresAt: expiresAt, paidAt: paidAt, receiptPath: receiptPath)
    }
}

private nonisolated struct PaymentEventDTO: Decodable {
    let id: UUID
    let requestId: UUID
    let attemptId: UUID?
    let eventType: PaymentEventType
    let fromStatus: PaymentStatus?
    let toStatus: PaymentStatus?
    let source: String
    let detail: String?
    let createdAt: Date

    var model: PaymentEvent {
        PaymentEvent(id: id, requestID: requestId, attemptID: attemptId, type: eventType, fromStatus: fromStatus,
                     toStatus: toStatus, source: source, detail: detail ?? "", createdAt: createdAt)
    }
}

private nonisolated struct BankDTO: Decodable {
    let code: String
    let name: String
    let isSimulation: Bool
}

private nonisolated struct PublicCheckoutDTO: Decodable {
    let recipientName: String
    let amountMinor: Int
    let description: String?
    let reference: String
    let status: PaymentStatus
    let expiresAt: Date
}

private nonisolated struct SessionDTO: Decodable {
    let attemptId: UUID
    let providerReference: String
    let bankCode: String
    let authorizationUrl: String
}

// MARK: - Keychain

/// Minimal Keychain wrapper for the Supabase session (access + refresh token).
nonisolated struct KeychainStore: Sendable {
    let service: String

    private func query() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "session"]
    }

    func read() -> Data? {
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    func write(_ data: Data) {
        delete()
        var q = query()
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    func delete() { SecItemDelete(query() as CFDictionary) }
}

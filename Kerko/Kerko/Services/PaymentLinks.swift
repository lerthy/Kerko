import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Security

nonisolated enum SecureToken {
    /// 192 bits of cryptographic randomness, base64url encoded (32 characters). Unguessable and non-sequential.
    static func generate() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(status == errSecSuccess, "Secure random generation failed")
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Short human-readable reference such as "KRK-7F3Q9" (no ambiguous characters).
    static func reference() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var bytes = [UInt8](repeating: 0, count: 5)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return "KRK-" + String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }

    static func isWellFormed(_ token: String) -> Bool {
        token.count >= 20 && token.count <= 64 && token.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}

/// Builds and parses payment links.
/// Public form: `https://<host>/r/<token>`. Also accepts the app scheme `kerko://pay/<token>`.
nonisolated struct PaymentLinkService: Sendable {
    let baseURL: URL

    func link(forToken token: String) -> URL {
        baseURL.appendingPathComponent("r").appendingPathComponent(token)
    }

    func inviteLink(forToken token: String) -> URL {
        baseURL.appendingPathComponent("g").appendingPathComponent(token)
    }

    /// The page a password-reset email sends people to.
    var passwordResetURL: URL { baseURL.appendingPathComponent("reset") }

    /// The read-only page for a person added by name.
    func memberLink(forToken token: String) -> URL {
        baseURL.appendingPathComponent("m").appendingPathComponent(token)
    }

    /// What a link points at. Payment links use `/r/<token>`, group invites use `/g/<token>` or `kerko://join/<token>`.
    enum Target: Equatable { case payment(String), invite(String) }

    func target(from input: String) -> Target? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), let target = target(from: url) { return target }
        if SecureToken.isWellFormed(trimmed) { return .payment(trimmed) }
        return nil
    }

    func target(from url: URL) -> Target? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.scheme == "kerko", url.host == "join", let t = parts.first, SecureToken.isWellFormed(t) { return .invite(t) }
        if let i = parts.firstIndex(of: "g"), parts.indices.contains(i + 1), SecureToken.isWellFormed(parts[i + 1]) { return .invite(parts[i + 1]) }
        return token(from: url).map(Target.payment)
    }

    func appLink(forToken token: String) -> URL {
        URL(string: "kerko://pay/\(token)")!
    }

    /// Extracts a token from a pasted link, an incoming URL, or a bare token. Returns nil if it isn't well formed.
    func token(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if SecureToken.isWellFormed(trimmed) { return trimmed }
        guard let url = URL(string: trimmed) else { return nil }
        return token(from: url)
    }

    func token(from url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        let candidate: String?
        if url.scheme == "kerko", url.host == "pay" {
            candidate = parts.first
        } else if let i = parts.firstIndex(of: "r"), parts.indices.contains(i + 1) {
            candidate = parts[i + 1]
        } else {
            candidate = nil
        }
        guard let candidate, SecureToken.isWellFormed(candidate) else { return nil }
        return candidate
    }
}

nonisolated enum QRCodeGenerator {
    static func cgImage(for string: String, scale: CGFloat = 10) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}

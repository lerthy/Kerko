import CryptoKit
import Foundation

/// HMAC-SHA256 signing for provider notifications: `X-Kerko-Signature: t=<unix>,v1=<hex>`
/// where the signed payload is `"<t>.<raw body>"`. Mirrors `supabase/functions/_shared/signature.ts`.
nonisolated enum WebhookSigner {
    static let headerName = "X-Kerko-Signature"
    static let tolerance: TimeInterval = 300

    static func sign(body: Data, secret: Data, timestamp: Date) -> String {
        let t = Int(timestamp.timeIntervalSince1970)
        return "t=\(t),v1=\(hmac(body: body, secret: secret, t: t))"
    }

    /// Throws ``KerkoError/signatureInvalid`` for malformed, stale, future-dated or forged signatures.
    static func verify(header: String?, body: Data, secret: Data, now: Date) throws {
        guard let header else { throw KerkoError.signatureInvalid }
        var t: Int?
        var v1: String?
        for part in header.split(separator: ",") {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count == 2 else { continue }
            if kv[0] == "t" { t = Int(kv[1]) } else if kv[0] == "v1" { v1 = kv[1] }
        }
        guard let t, let v1, let provided = Data(hex: v1) else { throw KerkoError.signatureInvalid }
        guard abs(now.timeIntervalSince1970 - TimeInterval(t)) <= tolerance else { throw KerkoError.signatureInvalid }

        let key = SymmetricKey(data: secret)
        let message = Data("\(t).".utf8) + body
        // Constant-time comparison.
        guard HMAC<SHA256>.isValidAuthenticationCode(provided, authenticating: message, using: key) else {
            throw KerkoError.signatureInvalid
        }
    }

    private static func hmac(body: Data, secret: Data, t: Int) -> String {
        let key = SymmetricKey(data: secret)
        let message = Data("\(t).".utf8) + body
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: key)).hexString
    }
}

nonisolated extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }

    init?(hex: String) {
        guard hex.count % 2 == 0 else { return nil }
        var data = Data(capacity: hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        self = data
    }
}

import CommonCrypto
import Foundation

/// Token bucket: allows short bursts up to `capacity`, then a steady `refillPerSecond`.
/// O(1) per request. Time is passed in, so behaviour is deterministic and testable.
nonisolated struct TokenBucket: Sendable {
    let capacity: Double
    let refillPerSecond: Double
    private(set) var tokens: Double
    private(set) var lastRefill: Date

    init(capacity: Double, refillPerSecond: Double, now: Date) {
        self.capacity = capacity
        self.refillPerSecond = refillPerSecond
        self.tokens = capacity
        self.lastRefill = now
    }

    /// Takes one token. Returns `nil` when allowed, or the seconds to wait until a token is available.
    mutating func take(now: Date) -> TimeInterval? {
        let elapsed = max(0, now.timeIntervalSince(lastRefill))
        tokens = min(capacity, tokens + elapsed * refillPerSecond)
        lastRefill = now
        if tokens >= 1 {
            tokens -= 1
            return nil
        }
        return (1 - tokens) / refillPerSecond
    }

    var isFull: Bool { tokens >= capacity }
}

/// One bucket per key (an email, a payment token…). Idle full buckets are pruned so memory stays bounded.
nonisolated struct RateLimiter: Sendable {
    let capacity: Double
    let refillPerSecond: Double
    private var buckets: [String: TokenBucket] = [:]

    init(capacity: Double, refillPerSecond: Double) {
        self.capacity = capacity
        self.refillPerSecond = refillPerSecond
    }

    /// Throws `KerkoError.rateLimited` with a retry hint when `key` has used up its allowance.
    mutating func check(_ key: String, now: Date) throws {
        var bucket = buckets[key] ?? TokenBucket(capacity: capacity, refillPerSecond: refillPerSecond, now: now)
        let wait = bucket.take(now: now)
        buckets[key] = bucket
        if buckets.count > 5_000 { prune(now: now) }
        if let wait { throw KerkoError.rateLimited(retryAfter: max(1, Int(wait.rounded(.up)))) }
    }

    mutating func reset(_ key: String) { buckets[key] = nil }

    private mutating func prune(now: Date) {
        for (key, var bucket) in buckets {
            _ = bucket.take(now: now)          // refill; give the token back by checking fullness below
            if bucket.tokens + 1 >= bucket.capacity { buckets[key] = nil }
        }
    }
}

/// Password hashing for the **local demo accounts** (PBKDF2-HMAC-SHA256). Real accounts use Supabase Auth.
nonisolated enum PasswordHasher {
    static let iterations = 120_000
    static let prefix = "pbkdf2-sha256"

    static func hash(_ password: String, salt: String, iterations: Int = iterations) -> String {
        "\(prefix)$\(iterations)$" + derive(password, salt: salt, iterations: iterations).hexString
    }

    /// Verifies the current format and the older salted SHA-256 format (so existing demo accounts keep working).
    /// `needsUpgrade` is true for the older format.
    static func verify(_ password: String, salt: String, stored: String) -> (ok: Bool, needsUpgrade: Bool) {
        if stored.hasPrefix(prefix + "$") {
            let parts = stored.split(separator: "$")
            guard parts.count == 3, let n = Int(parts[1]) else { return (false, false) }
            let expected = derive(password, salt: salt, iterations: n).hexString
            return (constantTimeEqual(expected, String(parts[2])), n < iterations)
        }
        let legacy = Data(legacySHA256(salt + password)).hexString
        return (constantTimeEqual(legacy, stored), true)
    }

    private static func derive(_ password: String, salt: String, iterations: Int) -> Data {
        var out = [UInt8](repeating: 0, count: 32)
        let saltBytes = Array(salt.utf8)
        _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, saltBytes, saltBytes.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &out, out.count)
        return Data(out)
    }

    private static func legacySHA256(_ text: String) -> [UInt8] {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        let bytes = Array(text.utf8)
        CC_SHA256(bytes, CC_LONG(bytes.count), &digest)
        return digest
    }

    private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }
}

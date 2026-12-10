import Foundation

/// Photo attachments (Supabase only). The bucket is private; the app uploads under "<my user id>/", the database records the
/// path, and anyone who may see a photo gets a short-lived signed link. Photos are the user's own uploads, not verified by Kërko.
nonisolated protocol ReceiptService: Sendable {
    /// Uploads a JPEG and returns its storage path.
    func uploadReceipt(jpeg: Data) async throws -> String
    func attachRequestReceipt(requestID: UUID, jpeg: Data) async throws
    /// A link that opens the photo for a few minutes.
    func receiptURL(path: String) async throws -> URL
}

extension SupabaseBackend: ReceiptService {
    func uploadReceipt(jpeg: Data) async throws -> String {
        guard jpeg.count <= 2_000_000 else { throw KerkoError.invalidInput(loc("That photo is too large.")) }
        let uid = try currentUserID().uuidString.lowercased()
        let path = "\(uid)/\(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")).jpg"
        _ = try await send("POST", "/storage/v1/object/receipts/\(path)", body: jpeg, auth: .user, contentType: "image/jpeg")
        return path
    }

    func attachRequestReceipt(requestID: UUID, jpeg: Data) async throws {
        let path = try await uploadReceipt(jpeg: jpeg)
        let body = try JSONSerialization.data(withJSONObject: ["p_request": requestID.uuidString, "p_path": path])
        _ = try await send("POST", "/rest/v1/rpc/attach_request_receipt", body: body, auth: .user)
    }

    func receiptURL(path: String) async throws -> URL {
        let body = try JSONSerialization.data(withJSONObject: ["expiresIn": 300])
        let data = try await send("POST", "/storage/v1/object/sign/receipts/\(path)", body: body, auth: .user)
        struct Signed: Decodable { let signedURL: String }
        guard let signed = try? JSONDecoder().decode(Signed.self, from: data),
              let url = URL(string: config.projectURL.absoluteString + "/storage/v1" + signed.signedURL) else {
            throw KerkoError.server("Unexpected response")
        }
        return url
    }
}

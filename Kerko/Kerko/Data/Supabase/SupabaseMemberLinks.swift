import Foundation

/// A personal link for someone added by name (Supabase only). Opens a read-only page with just their balance; no account needed.
nonisolated protocol MemberLinkService: Sendable {
    /// The secret token for a person added by name; created on first use and stable afterwards.
    func viewToken(groupID: UUID, memberID: UUID) async throws -> String
}

extension SupabaseBackend: MemberLinkService {
    func viewToken(groupID: UUID, memberID: UUID) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["p_group": groupID.uuidString, "p_member": memberID.uuidString])
        let data = try await send("POST", "/rest/v1/rpc/group_member_link", body: body, auth: .user)
        guard let token = try? Self.decoder.decode(String.self, from: data), !token.isEmpty else { throw KerkoError.server("Unexpected response from group_member_link") }
        return token
    }
}

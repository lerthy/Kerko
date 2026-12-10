import Foundation

/// Groups on Supabase. The server (`supabase/migrations/…_groups.sql`) enforces membership, roles, limits, "shares add
/// up to the total" and settlement amounts; this client only computes the split (rounding) and the settle-up
/// suggestions with the same pure code the local backend uses, then sends/reads through `group_*` functions.
extension SupabaseBackend: GroupRepository {
    // MARK: Reads

    func summaries() async throws -> [GroupSummary] {
        try await rpc("group_list", [:], as: [SummaryDTO].self).map {
            GroupSummary(group: $0.group.model, activeMemberCount: $0.activeMemberCount, myNet: $0.myNet, totalSpent: Money(minorUnits: $0.totalSpentMinor))
        }
    }

    func detail(groupID: UUID) async throws -> GroupDetail {
        let d = try await rpc("group_detail", ["p_group": groupID.uuidString], as: DetailDTO.self)
        let group = d.group.model
        let members = d.members.map(\.model)
        let expenses = d.expenses.map(\.model)
        let settlements = d.settlements.map(\.model)
        let balances = SettlementEngine.balances(memberIDs: members.map(\.id), expenses: expenses, settlements: settlements)
        return GroupDetail(group: group, members: members, expenses: expenses, settlements: settlements, balances: balances,
                           suggestions: group.isArchived ? [] : SettlementEngine.suggestions(balances: balances),
                           events: d.events.map(\.model), myMemberID: d.myMemberId, myRole: d.myRole,
                           totalSpent: Money(minorUnits: expenses.reduce(0) { $0 + $1.total.minorUnits }))
    }

    func recentActivity(limit: Int) async throws -> [GroupActivityItem] {
        try await rpc("group_recent_activity", ["p_limit": limit], as: [EventDTO].self).map {
            GroupActivityItem(event: $0.model, groupName: $0.groupName ?? "")
        }
    }

    // MARK: Writes

    func createGroup(name: String) async throws -> ExpenseGroup {
        try await rpc("group_create", ["p_name": name], as: GroupDTO.self).model
    }

    func join(inviteToken: String) async throws -> ExpenseGroup {
        try await rpc("group_join", ["p_token": inviteToken], as: GroupDTO.self).model
    }

    func addGuest(groupID: UUID, name: String) async throws {
        try await call("group_add_guest", ["p_group": groupID.uuidString, "p_name": name])
    }

    func removeMember(groupID: UUID, memberID: UUID) async throws {
        try await call("group_remove_member", ["p_group": groupID.uuidString, "p_member": memberID.uuidString])
    }

    func setAdmin(groupID: UUID, memberID: UUID, isAdmin: Bool) async throws {
        try await call("group_set_admin", ["p_group": groupID.uuidString, "p_member": memberID.uuidString, "p_is_admin": isAdmin])
    }

    func archive(groupID: UUID, force: Bool) async throws {
        try await call("group_archive", ["p_group": groupID.uuidString, "p_force": force])
    }

    func addExpense(groupID: UUID, draft: ExpenseDraft) async throws {
        var params = try Self.expenseParams(draft)
        params["p_group"] = groupID.uuidString
        let expenseID = try await rpc("group_add_expense", params, as: UUID.self)
        try await attachReceipt(draft.receipt, to: expenseID)
    }

    func updateExpense(expenseID: UUID, draft: ExpenseDraft) async throws {
        var params = try Self.expenseParams(draft)
        params["p_expense"] = expenseID.uuidString
        try await call("group_update_expense", params)
        try await attachReceipt(draft.receipt, to: expenseID)
    }

    func deleteExpense(expenseID: UUID) async throws {
        try await call("group_delete_expense", ["p_expense": expenseID.uuidString])
    }

    func recordSettlement(groupID: UUID, from: UUID, to: UUID, amount: Money, note: String) async throws {
        try await call("group_record_settlement", ["p_group": groupID.uuidString, "p_from": from.uuidString, "p_to": to.uuidString,
                                                    "p_amount": amount.minorUnits, "p_note": note])
    }

    func resolveSettlement(settlementID: UUID, confirm: Bool) async throws {
        try await call("group_resolve_settlement", ["p_settlement": settlementID.uuidString, "p_confirm": confirm])
    }

    // MARK: Plumbing

    /// The expense is already saved at this point; a failed upload says so instead of losing the expense.
    private func attachReceipt(_ jpeg: Data?, to expenseID: UUID) async throws {
        guard let jpeg else { return }
        do {
            let path = try await uploadReceipt(jpeg: jpeg)
            try await call("attach_expense_receipt", ["p_expense": expenseID.uuidString, "p_path": path])
        } catch {
            throw KerkoError.server(loc("The expense was saved, but the photo could not be attached."))
        }
    }

    private func call(_ function: String, _ params: [String: Any]) async throws {
        _ = try await send("POST", "/rest/v1/rpc/\(function)", body: try JSONSerialization.data(withJSONObject: params), auth: .user)
    }

    private func rpc<T: Decodable>(_ function: String, _ params: [String: Any], as type: T.Type) async throws -> T {
        let data = try await send("POST", "/rest/v1/rpc/\(function)", body: try JSONSerialization.data(withJSONObject: params), auth: .user)
        do { return try Self.decoder.decode(T.self, from: data) } catch { throw KerkoError.server("Unexpected response from \(function)") }
    }

    /// The split is computed here (same rounding code as the local backend); the server re-checks that it is valid.
    private nonisolated static func expenseParams(_ draft: ExpenseDraft) throws -> [String: Any] {
        let shares: [UUID: Int]
        do {
            switch draft.method {
            case .equal: shares = try SplitCalculator.equal(total: draft.total, participants: draft.participants, rotation: Int(UUID().uuid.0))
            case .amounts: shares = try SplitCalculator.amounts(total: draft.total, amounts: draft.values)
            case .percentages: shares = try SplitCalculator.percentages(total: draft.total, basisPoints: draft.values)
            }
        } catch let error as SplitError {
            throw KerkoError.invalidInput(error.localizedDescription)
        }
        // A zero share means "not part of this expense", which the server represents by leaving the person out.
        let kept = shares.filter { $0.value > 0 }
        return [
            "p_title": draft.title, "p_note": draft.note, "p_category": draft.category.rawValue, "p_total": draft.total.minorUnits,
            "p_paid_by": draft.paidBy.uuidString, "p_method": draft.method.rawValue,
            "p_shares": Dictionary(uniqueKeysWithValues: kept.map { ($0.key.uuidString.lowercased(), $0.value) }),
            "p_date": ISO8601DateFormatter().string(from: draft.date),
        ]
    }
}

// MARK: - DTOs (the server uses snake_case; the domain models are not Decodable that way)

private nonisolated struct GroupDTO: Decodable {
    let id: UUID, name: String, ownerUserId: UUID, inviteToken: String, createdAt: Date, archivedAt: Date?
    var model: ExpenseGroup { ExpenseGroup(id: id, name: name, ownerUserID: ownerUserId, inviteToken: inviteToken, createdAt: createdAt, archivedAt: archivedAt) }
}

private nonisolated struct SummaryDTO: Decodable {
    let group: GroupDTO
    let activeMemberCount: Int
    let myNet: Int
    let totalSpentMinor: Int
}

private nonisolated struct MemberDTO: Decodable {
    let id: UUID, groupId: UUID, userId: UUID?, displayName: String, role: GroupRole, joinedAt: Date, isRemoved: Bool
    var model: GroupMember { GroupMember(id: id, groupID: groupId, userID: userId, displayName: displayName, role: role, joinedAt: joinedAt, isRemoved: isRemoved) }
}

private nonisolated struct ExpenseDTO: Decodable {
    let id: UUID, groupId: UUID, title: String, note: String, category: ExpenseCategory, totalMinor: Int, paidBy: UUID
    let splitMethod: SplitMethod, shares: [String: Int], createdBy: UUID, expenseDate: Date, createdAt: Date, receiptPath: String?
    var model: GroupExpense {
        GroupExpense(id: id, groupID: groupId, title: title, note: note, category: category, total: Money(minorUnits: totalMinor), paidBy: paidBy,
                     splitMethod: splitMethod, shares: Dictionary(uniqueKeysWithValues: shares.compactMap { k, v in UUID(uuidString: k).map { ($0, v) } }),
                     createdBy: createdBy, date: expenseDate, createdAt: createdAt, isDeleted: false, receiptPath: receiptPath)
    }
}

private nonisolated struct SettlementDTO: Decodable {
    let id: UUID, groupId: UUID, fromMember: UUID, toMember: UUID, amountMinor: Int, note: String
    let status: SettlementStatus, createdBy: UUID, createdAt: Date, resolvedAt: Date?
    var model: GroupSettlement {
        GroupSettlement(id: id, groupID: groupId, from: fromMember, to: toMember, amount: Money(minorUnits: amountMinor), note: note,
                        status: status, createdBy: createdBy, createdAt: createdAt, resolvedAt: resolvedAt)
    }
}

private nonisolated struct EventDTO: Decodable {
    let id: UUID, groupId: UUID, type: GroupEventType, actorMemberId: UUID?, detail: String, args: [String], createdAt: Date
    let groupName: String?
    var model: GroupEvent {
        // The server stores an amount as "#<cents>" so it is formatted here, in the user's locale.
        // shortcut: a member literally named "#123" would show as money, rename or escape if that ever matters.
        let shown = args.map { a -> String in
            guard a.hasPrefix("#"), let cents = Int(a.dropFirst()) else { return a }
            return Money(minorUnits: cents).formatted
        }
        return GroupEvent(id: id, groupID: groupId, type: type, actorMemberID: actorMemberId, detail: detail, args: shown, createdAt: createdAt)
    }
}

private nonisolated struct DetailDTO: Decodable {
    let group: GroupDTO, myMemberId: UUID, myRole: GroupRole
    let members: [MemberDTO], expenses: [ExpenseDTO], settlements: [SettlementDTO], events: [EventDTO]
}

import Foundation

nonisolated struct GroupLedger: Codable, Sendable {
    var groups: [UUID: ExpenseGroup] = [:]
    var members: [UUID: GroupMember] = [:]
    var expenses: [UUID: GroupExpense] = [:]
    var settlements: [UUID: GroupSettlement] = [:]
    var events: [GroupEvent] = []
}

nonisolated struct GroupActor: Sendable {
    let userID: UUID
    let displayName: String
}

nonisolated enum GroupLimits {
    static let maxGroupNameLength = 50
    static let maxMemberNameLength = 40
    static let maxTitleLength = 80
    static let maxNoteLength = 300
    static let maxMembers = 50
    static let minExpense = Money(minorUnits: 1)
    static let maxExpense = Money(minorUnits: 1_000_000) // €10,000
}

/// Trusted-layer rules for groups, expenses and settlements. Pure value logic over `GroupLedger`.
/// Every check that matters for money or permissions lives here (and in the SQL twin), never in the UI.
nonisolated struct GroupEngine: Sendable {
    var ledger: GroupLedger

    init(ledger: GroupLedger = GroupLedger()) { self.ledger = ledger }

    // MARK: Groups & membership

    mutating func createGroup(name: String, actor: GroupActor, now: Date = .now) throws -> ExpenseGroup {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= GroupLimits.maxGroupNameLength else {
            throw KerkoError.invalidInput(loc("Give the group a name (up to \(GroupLimits.maxGroupNameLength) characters)."))
        }
        let group = ExpenseGroup(id: UUID(), name: trimmed, ownerUserID: actor.userID, inviteToken: SecureToken.generate(), createdAt: now, archivedAt: nil)
        ledger.groups[group.id] = group
        let owner = GroupMember(id: UUID(), groupID: group.id, userID: actor.userID, displayName: actor.displayName, role: .owner, joinedAt: now, isRemoved: false)
        ledger.members[owner.id] = owner
        log(.groupCreated, group.id, owner.id, "Created the group", now)
        return group
    }

    func group(forInviteToken token: String) -> ExpenseGroup? {
        ledger.groups.values.first { $0.inviteToken == token }
    }

    @discardableResult
    mutating func join(inviteToken: String, actor: GroupActor, now: Date = .now) throws -> ExpenseGroup {
        guard let group = group(forInviteToken: inviteToken) else { throw KerkoError.notFound }
        guard !group.isArchived else { throw KerkoError.conflict(loc("This group has been archived and no longer accepts new members.")) }
        if let existing = ledger.members.values.first(where: { $0.groupID == group.id && $0.userID == actor.userID }) {
            if existing.isRemoved {
                try checkCapacity(group.id)
                var back = existing
                back.isRemoved = false
                ledger.members[back.id] = back
                log(.memberJoined, group.id, back.id, "\(back.displayName) rejoined", now, args: [back.displayName])
            }
            return group
        }
        try checkCapacity(group.id)
        let member = GroupMember(id: UUID(), groupID: group.id, userID: actor.userID, displayName: actor.displayName, role: .member, joinedAt: now, isRemoved: false)
        ledger.members[member.id] = member
        log(.memberJoined, group.id, member.id, "\(member.displayName) joined", now, args: [member.displayName])
        return group
    }

    /// Adds someone by name who has no account ("guest"). Admins and the owner only.
    @discardableResult
    mutating func addGuest(groupID: UUID, name: String, actor: GroupActor, now: Date = .now) throws -> GroupMember {
        let (group, me) = try writableContext(groupID, actor)
        guard me.role.canManage else { throw KerkoError.forbidden(loc("Only admins can add people by name.")) }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= GroupLimits.maxMemberNameLength else {
            throw KerkoError.invalidInput(loc("Enter a name (up to \(GroupLimits.maxMemberNameLength) characters)."))
        }
        guard !activeMembers(group.id).contains(where: { $0.displayName.caseInsensitiveCompare(trimmed) == .orderedSame }) else {
            throw KerkoError.conflict(loc("Someone named \(trimmed) is already in this group."))
        }
        try checkCapacity(group.id)
        let member = GroupMember(id: UUID(), groupID: group.id, userID: nil, displayName: trimmed, role: .member, joinedAt: now, isRemoved: false)
        ledger.members[member.id] = member
        log(.memberAdded, group.id, me.id, "Added \(trimmed)", now, args: [trimmed])
        return member
    }

    /// Admins can remove others; anyone can leave. The owner can't be removed, and balances must be settled first.
    mutating func removeMember(groupID: UUID, memberID: UUID, actor: GroupActor, now: Date = .now) throws {
        let (group, me) = try writableContext(groupID, actor)
        guard var target = ledger.members[memberID], target.groupID == group.id, !target.isRemoved else { throw KerkoError.notFound }
        guard target.role != .owner else { throw KerkoError.forbidden(loc("The owner can't be removed. Archive the group instead.")) }
        guard me.id == target.id || me.role.canManage else { throw KerkoError.forbidden(loc("Only admins can remove other members.")) }
        if target.role == .admin && me.role != .owner && me.id != target.id {
            throw KerkoError.forbidden(loc("Only the owner can remove an admin."))
        }
        guard (balances(for: group.id)[target.id]?.net ?? 0) == 0 else {
            throw KerkoError.conflict(loc("\(target.displayName) still has an unsettled balance. Settle up before removing them."))
        }
        guard !ledger.settlements.values.contains(where: { $0.groupID == group.id && $0.status == .pending && ($0.from == target.id || $0.to == target.id) }) else {
            throw KerkoError.conflict(loc("\(target.displayName) has a settlement waiting for confirmation."))
        }
        target.isRemoved = true
        ledger.members[target.id] = target
        log(me.id == target.id ? .memberLeft : .memberRemoved, group.id, me.id, me.id == target.id ? "\(target.displayName) left" : "Removed \(target.displayName)", now, args: [target.displayName])
    }

    mutating func setAdmin(groupID: UUID, memberID: UUID, isAdmin: Bool, actor: GroupActor) throws {
        let (group, me) = try writableContext(groupID, actor)
        guard me.role == .owner else { throw KerkoError.forbidden(loc("Only the owner can change roles.")) }
        guard var target = ledger.members[memberID], target.groupID == group.id, !target.isRemoved, target.role != .owner else { throw KerkoError.notFound }
        target.role = isAdmin ? .admin : .member
        ledger.members[target.id] = target
    }

    /// Archives the group (read-only). Refuses if money is still owed, unless `force` is set.
    mutating func archive(groupID: UUID, actor: GroupActor, force: Bool = false, now: Date = .now) throws {
        let (group, me) = try writableContext(groupID, actor)
        guard me.role == .owner else { throw KerkoError.forbidden(loc("Only the owner can archive the group.")) }
        if !force, balances(for: group.id).values.contains(where: { $0.net != 0 }) {
            throw KerkoError.conflict(loc("Some balances aren't settled yet."))
        }
        var closed = group
        closed.archivedAt = now
        ledger.groups[group.id] = closed
        log(.groupArchived, group.id, me.id, "Archived the group", now)
    }

    // MARK: Expenses

    @discardableResult
    mutating func addExpense(groupID: UUID, draft: ExpenseDraft, actor: GroupActor, now: Date = .now) throws -> GroupExpense {
        let (group, me) = try writableContext(groupID, actor)
        let id = UUID()
        let built = try validatedExpense(id: id, group: group, draft: draft, createdBy: me.id, createdAt: now)
        ledger.expenses[id] = built
        log(.expenseAdded, group.id, me.id, "\(name(draft.paidBy)) paid \(draft.total.formatted) for \(built.title)", now,
            args: [name(draft.paidBy), draft.total.formatted, built.title])
        return built
    }

    /// Creator, admins and the owner can edit. Shares are recomputed here, so an edit can never break "shares add up".
    /// Confirmed settlements are kept as they are; if an edit lowers what someone owes they simply end up in credit.
    @discardableResult
    mutating func updateExpense(expenseID: UUID, draft: ExpenseDraft, actor: GroupActor, now: Date = .now) throws -> GroupExpense {
        guard let existing = ledger.expenses[expenseID], !existing.isDeleted else { throw KerkoError.notFound }
        let (group, me) = try writableContext(existing.groupID, actor)
        guard me.id == existing.createdBy || me.role.canManage else {
            throw KerkoError.forbidden(loc("Only the person who added it, or an admin, can edit an expense."))
        }
        var edited = try validatedExpense(id: existing.id, group: group, draft: draft, createdBy: existing.createdBy, createdAt: existing.createdAt)
        edited.isDeleted = false
        ledger.expenses[expenseID] = edited
        log(.expenseEdited, group.id, me.id, "Edited \(edited.title)", now, args: [edited.title])
        return edited
    }

    /// The one place that validates an expense and computes its shares (used by add and edit).
    private func validatedExpense(id: UUID, group: ExpenseGroup, draft: ExpenseDraft, createdBy: UUID, createdAt: Date) throws -> GroupExpense {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= GroupLimits.maxTitleLength else {
            throw KerkoError.invalidInput(loc("Add a short title (up to \(GroupLimits.maxTitleLength) characters)."))
        }
        guard note.count <= GroupLimits.maxNoteLength else { throw KerkoError.invalidInput(loc("Notes are limited to \(GroupLimits.maxNoteLength) characters.")) }
        guard draft.total >= GroupLimits.minExpense, draft.total <= GroupLimits.maxExpense else {
            throw KerkoError.invalidInput(loc("The amount must be between \(GroupLimits.minExpense.formatted) and \(GroupLimits.maxExpense.formatted)."))
        }
        let active = Set(activeMembers(group.id).map(\.id))
        guard active.contains(draft.paidBy) else { throw KerkoError.invalidInput(loc("Choose who paid from the group's members.")) }

        let shares: [UUID: Int]
        do {
            switch draft.method {
            case .equal:
                shares = try SplitCalculator.equal(total: draft.total, participants: draft.participants, rotation: Int(id.uuid.0))
            case .amounts:
                shares = try SplitCalculator.amounts(total: draft.total, amounts: draft.values)
            case .percentages:
                shares = try SplitCalculator.percentages(total: draft.total, basisPoints: draft.values)
            }
        } catch let error as SplitError {
            throw KerkoError.invalidInput(error.localizedDescription)
        }
        guard Set(shares.keys).isSubset(of: active) else { throw KerkoError.invalidInput(loc("Only current members can share an expense.")) }
        precondition(shares.values.reduce(0, +) == draft.total.minorUnits, "split must add up to the total")

        return GroupExpense(id: id, groupID: group.id, title: title, note: note, category: draft.category, total: draft.total,
                            paidBy: draft.paidBy, splitMethod: draft.method, shares: shares, createdBy: createdBy,
                            date: draft.date, createdAt: createdAt, isDeleted: false)
    }

    /// Creator, admins and the owner can delete. The expense stays in the ledger (soft delete) for the audit trail.
    mutating func deleteExpense(expenseID: UUID, actor: GroupActor, now: Date = .now) throws {
        guard var expense = ledger.expenses[expenseID], !expense.isDeleted else { throw KerkoError.notFound }
        let (group, me) = try writableContext(expense.groupID, actor)
        guard me.id == expense.createdBy || me.role.canManage else { throw KerkoError.forbidden(loc("Only the person who added it, or an admin, can delete an expense.")) }
        // Deleting must not leave anyone with a confirmed settlement larger than what they now owe? It can (they
        // overpaid); that simply shows as a credit. Balances stay mathematically consistent.
        expense.isDeleted = true
        ledger.expenses[expense.id] = expense
        log(.expenseDeleted, group.id, me.id, "Deleted \(expense.title)", now, args: [expense.title])
    }

    // MARK: Settlements

    /// Records a repayment `from` → `to`. The receiver recording it is confirmed immediately ("I received it");
    /// otherwise it waits for the receiver to confirm. Amounts are validated against current balances here,
    /// never in the UI.
    @discardableResult
    mutating func recordSettlement(groupID: UUID, from: UUID, to: UUID, amount: Money, note: String = "", actor: GroupActor, now: Date = .now) throws -> GroupSettlement {
        let (group, me) = try writableContext(groupID, actor)
        guard from != to else { throw KerkoError.invalidInput(loc("A payment needs two different people.")) }
        let active = Set(activeMembers(group.id).map(\.id))
        guard active.contains(from), active.contains(to) else { throw KerkoError.invalidInput(loc("Both people must be group members.")) }
        guard me.id == from || me.id == to || me.role.canManage else { throw KerkoError.forbidden(loc("You can only record payments you made or received.")) }
        guard amount.minorUnits > 0 else { throw KerkoError.invalidInput(loc("Enter an amount greater than zero.")) }
        try validateSettlementAmount(group.id, from: from, to: to, amount: amount.minorUnits, excluding: nil)

        let confirmed = me.id == to || (ledger.members[to]?.userID == nil && me.role.canManage && me.id != from)
        let settlement = GroupSettlement(id: UUID(), groupID: group.id, from: from, to: to, amount: amount,
                                         note: String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140)),
                                         status: confirmed ? .confirmed : .pending, createdBy: me.id, createdAt: now,
                                         resolvedAt: confirmed ? now : nil)
        ledger.settlements[settlement.id] = settlement
        log(confirmed ? .settlementConfirmed : .settlementRecorded, group.id, me.id,
            "\(name(from)) paid \(name(to)) \(amount.formatted)" + (confirmed ? "" : " — waiting for confirmation"), now,
            args: confirmed ? [name(to), amount.formatted, name(from)] : [name(from), name(to), amount.formatted])
        return settlement
    }

    /// The receiver (or an admin for a guest receiver) confirms or rejects; the payer can cancel their own pending payment.
    mutating func resolveSettlement(settlementID: UUID, confirm: Bool, actor: GroupActor, now: Date = .now) throws {
        guard var settlement = ledger.settlements[settlementID] else { throw KerkoError.notFound }
        let (group, me) = try writableContext(settlement.groupID, actor)
        guard settlement.status == .pending else { throw KerkoError.conflict(loc("This payment was already \(settlement.status.title.lowercased()).")) }
        let receiver = ledger.members[settlement.to]
        let canResolve = me.id == settlement.to || (receiver?.userID == nil && me.role.canManage)
        if confirm {
            guard canResolve else { throw KerkoError.forbidden(loc("Only the person receiving the money can confirm it.")) }
            try validateSettlementAmount(group.id, from: settlement.from, to: settlement.to, amount: settlement.amount.minorUnits, excluding: settlement.id)
            settlement.status = .confirmed
            log(.settlementConfirmed, group.id, me.id, "\(name(settlement.to)) confirmed \(settlement.amount.formatted) from \(name(settlement.from))", now, args: [name(settlement.to), settlement.amount.formatted, name(settlement.from)])
        } else {
            guard canResolve || me.id == settlement.from else { throw KerkoError.forbidden(loc("You can't change this payment.")) }
            settlement.status = me.id == settlement.from ? .cancelled : .rejected
            log(settlement.status == .cancelled ? .settlementCancelled : .settlementRejected, group.id, me.id, "\(settlement.status == .cancelled ? "Cancelled" : "Rejected") \(settlement.amount.formatted) from \(name(settlement.from))", now, args: [settlement.amount.formatted, name(settlement.from)])
        }
        settlement.resolvedAt = now
        ledger.settlements[settlement.id] = settlement
    }

    // MARK: Queries

    func member(of groupID: UUID, userID: UUID) -> GroupMember? {
        ledger.members.values.first { $0.groupID == groupID && $0.userID == userID && !$0.isRemoved }
    }

    func activeMembers(_ groupID: UUID) -> [GroupMember] {
        ledger.members.values.filter { $0.groupID == groupID && !$0.isRemoved }.sorted { $0.joinedAt != $1.joinedAt ? $0.joinedAt < $1.joinedAt : $0.id.uuidString < $1.id.uuidString }
    }

    func balances(for groupID: UUID) -> [UUID: MemberBalance] {
        let ids = ledger.members.values.filter { $0.groupID == groupID }.map(\.id)
        return SettlementEngine.balances(
            memberIDs: ids,
            expenses: ledger.expenses.values.filter { $0.groupID == groupID },
            settlements: ledger.settlements.values.filter { $0.groupID == groupID }
        )
    }

    func detail(groupID: UUID, actor: GroupActor) throws -> GroupDetail {
        guard let group = ledger.groups[groupID], let me = member(of: groupID, userID: actor.userID) else { throw KerkoError.notFound }
        let balances = balances(for: groupID)
        let expenses = ledger.expenses.values.filter { $0.groupID == groupID && !$0.isDeleted }.sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }
        return GroupDetail(
            group: group,
            members: ledger.members.values.filter { $0.groupID == groupID }.sorted { $0.joinedAt < $1.joinedAt },
            expenses: expenses,
            settlements: ledger.settlements.values.filter { $0.groupID == groupID }.sorted { $0.createdAt > $1.createdAt },
            balances: balances,
            suggestions: group.isArchived ? [] : SettlementEngine.suggestions(balances: balances),
            events: ledger.events.filter { $0.groupID == groupID }.sorted { $0.createdAt > $1.createdAt },
            myMemberID: me.id, myRole: me.role,
            totalSpent: Money(minorUnits: expenses.reduce(0) { $0 + $1.total.minorUnits })
        )
    }

    func summaries(actor: GroupActor) -> [GroupSummary] {
        ledger.groups.values.compactMap { group -> GroupSummary? in
            guard let me = member(of: group.id, userID: actor.userID) else { return nil }
            let expenses = ledger.expenses.values.filter { $0.groupID == group.id && !$0.isDeleted }
            return GroupSummary(group: group, activeMemberCount: activeMembers(group.id).count,
                                myNet: balances(for: group.id)[me.id]?.net ?? 0,
                                totalSpent: Money(minorUnits: expenses.reduce(0) { $0 + $1.total.minorUnits }))
        }
        .sorted { ($0.group.isArchived ? 1 : 0, $1.group.createdAt) < ($1.group.isArchived ? 1 : 0, $0.group.createdAt) }
    }

    func recentEvents(actor: GroupActor, limit: Int) -> [GroupActivityItem] {
        let mine = Set(ledger.groups.keys.filter { member(of: $0, userID: actor.userID) != nil })
        return ledger.events.filter { mine.contains($0.groupID) }
            .sorted { $0.createdAt > $1.createdAt }.prefix(limit)
            .compactMap { event in ledger.groups[event.groupID].map { GroupActivityItem(event: event, groupName: $0.name) } }
    }

    // MARK: Account deletion

    /// Reasons a user can't delete their account yet (unsettled money, pending payments, groups they own with others).
    func deletionBlockers(userID: UUID) -> [String] {
        var reasons: [String] = []
        for group in ledger.groups.values where !group.isArchived {
            guard let me = member(of: group.id, userID: userID) else { continue }
            if (balances(for: group.id)[me.id]?.net ?? 0) != 0 {
                reasons.append(loc("Settle your balance in \"\(group.name)\" before deleting your account."))
            }
            if ledger.settlements.values.contains(where: { $0.groupID == group.id && $0.status == .pending && ($0.from == me.id || $0.to == me.id) }) {
                reasons.append(loc("A payment in \"\(group.name)\" is waiting for confirmation."))
            }
            if me.role == .owner, activeMembers(group.id).count > 1 {
                reasons.append(loc("Archive \"\(group.name)\" or remove the other members first."))
            }
        }
        return reasons
    }

    /// Leaves every group (archiving ones the user alone remains in) and erases the person's name from the ledger.
    mutating func eraseUser(userID: UUID, displayName: String, now: Date = .now) {
        let actor = GroupActor(userID: userID, displayName: displayName)
        for group in ledger.groups.values where !group.isArchived {
            guard let me = member(of: group.id, userID: userID) else { continue }
            if me.role == .owner { try? archive(groupID: group.id, actor: actor, force: true, now: now) }
            else { try? removeMember(groupID: group.id, memberID: me.id, actor: actor, now: now) }
        }
        let deleted = loc("Deleted user")
        for (id, var m) in ledger.members where m.userID == userID {
            m.userID = nil
            m.displayName = deleted
            ledger.members[id] = m
        }
        // Names also appear inside saved event text.
        ledger.events = ledger.events.map { e in
            GroupEvent(id: e.id, groupID: e.groupID, type: e.type, actorMemberID: e.actorMemberID,
                       detail: e.detail.replacingOccurrences(of: displayName, with: deleted),
                       args: e.args?.map { $0 == displayName ? deleted : $0 }, createdAt: e.createdAt)
        }
    }

    // MARK: Helpers

    private func writableContext(_ groupID: UUID, _ actor: GroupActor) throws -> (ExpenseGroup, GroupMember) {
        guard let group = ledger.groups[groupID], let me = member(of: groupID, userID: actor.userID) else { throw KerkoError.notFound }
        guard !group.isArchived else { throw KerkoError.conflict(loc("This group is archived and read-only.")) }
        return (group, me)
    }

    private func checkCapacity(_ groupID: UUID) throws {
        guard activeMembers(groupID).count < GroupLimits.maxMembers else {
            throw KerkoError.conflict(loc("A group can have up to \(GroupLimits.maxMembers) people."))
        }
    }

    /// `amount` must not exceed what `from` owes or what `to` is owed, counting other pending payments so two
    /// pending payments can't together overpay.
    private func validateSettlementAmount(_ groupID: UUID, from: UUID, to: UUID, amount: Int, excluding: UUID?) throws {
        let nets = balances(for: groupID)
        let pending = ledger.settlements.values.filter { $0.groupID == groupID && $0.status == .pending && $0.id != excluding }
        let pendingOut = pending.filter { $0.from == from }.reduce(0) { $0 + $1.amount.minorUnits }
        let pendingIn = pending.filter { $0.to == to }.reduce(0) { $0 + $1.amount.minorUnits }
        let debt = max(0, -(nets[from]?.net ?? 0)) - pendingOut
        let credit = max(0, nets[to]?.net ?? 0) - pendingIn
        guard amount <= debt else {
            throw KerkoError.invalidInput(loc("\(name(from)) only owes \(Money(minorUnits: max(0, debt)).formatted) right now."))
        }
        guard amount <= credit else {
            throw KerkoError.invalidInput(loc("\(name(to)) is only owed \(Money(minorUnits: max(0, credit)).formatted) right now."))
        }
    }

    private func name(_ memberID: UUID) -> String { ledger.members[memberID]?.displayName ?? "Someone" }

    private mutating func log(_ type: GroupEventType, _ groupID: UUID, _ actor: UUID?, _ detail: String, _ now: Date, args: [String] = []) {
        ledger.events.append(GroupEvent(id: UUID(), groupID: groupID, type: type, actorMemberID: actor, detail: detail, args: args, createdAt: now))
    }
}

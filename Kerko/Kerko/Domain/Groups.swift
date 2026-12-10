import Foundation

nonisolated enum GroupRole: String, Codable, Sendable, Hashable {
    case owner, admin, member
    var canManage: Bool { self != .member }
}

nonisolated struct ExpenseGroup: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var name: String
    let ownerUserID: UUID
    /// Unguessable token in the invite link. Anyone with the link can join while the group is active.
    let inviteToken: String
    let createdAt: Date
    var archivedAt: Date?
    var isArchived: Bool { archivedAt != nil }
}

nonisolated struct GroupMember: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let groupID: UUID
    /// `nil` for a "guest": someone added by name who has no Kërko account.
    var userID: UUID?
    var displayName: String
    var role: GroupRole
    let joinedAt: Date
    /// Removed members stay in the ledger so past expenses and balances remain correct.
    var isRemoved: Bool
}

nonisolated enum ExpenseCategory: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case general, food, groceries, transport, stay, entertainment, utilities, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: loc("General")
        case .food: loc("Food & drinks")
        case .groceries: loc("Groceries")
        case .transport: loc("Transport")
        case .stay: loc("Stay")
        case .entertainment: loc("Fun")
        case .utilities: loc("Bills")
        case .other: loc("Other")
        }
    }

    var symbol: String {
        switch self {
        case .general: "square.grid.2x2"
        case .food: "fork.knife"
        case .groceries: "cart"
        case .transport: "car"
        case .stay: "bed.double"
        case .entertainment: "ticket"
        case .utilities: "bolt"
        case .other: "ellipsis.circle"
        }
    }
}

nonisolated struct GroupExpense: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let groupID: UUID
    var title: String
    var note: String
    var category: ExpenseCategory
    var total: Money
    /// Member id of whoever paid the bill up front.
    var paidBy: UUID
    var splitMethod: SplitMethod
    /// Member id → share in cents. Always sums exactly to `total`. Computed by the trusted layer.
    var shares: [UUID: Int]
    let createdBy: UUID
    var date: Date
    let createdAt: Date
    var isDeleted: Bool
    /// Storage path of an attached receipt photo (Supabase only).
    var receiptPath: String? = nil
}

nonisolated enum SettlementStatus: String, Codable, Sendable, Hashable {
    /// Payer says they paid; waiting for the receiver to confirm. Does not change balances.
    case pending
    /// Receiver confirmed. Counts in balances.
    case confirmed
    case rejected
    case cancelled

    var title: String {
        switch self {
        case .pending: loc("Pending")
        case .confirmed: loc("Confirmed")
        case .rejected: loc("Rejected")
        case .cancelled: loc("Cancelled")
        }
    }
}

/// A repayment between two members, **recorded by people**, not verified by a payment provider.
nonisolated struct GroupSettlement: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let groupID: UUID
    let from: UUID
    let to: UUID
    let amount: Money
    var note: String
    var status: SettlementStatus
    let createdBy: UUID
    let createdAt: Date
    var resolvedAt: Date?
}

nonisolated enum GroupEventType: String, Codable, Sendable, Hashable {
    case groupCreated = "group_created"
    case memberJoined = "member_joined"
    case memberAdded = "member_added"
    case memberRemoved = "member_removed"
    case memberLeft = "member_left"
    case expenseAdded = "expense_added"
    case expenseDeleted = "expense_deleted"
    case expenseEdited = "expense_edited"
    case settlementRecorded = "settlement_recorded"
    case settlementConfirmed = "settlement_confirmed"
    case settlementRejected = "settlement_rejected"
    case settlementCancelled = "settlement_cancelled"
    case groupArchived = "group_archived"
}

nonisolated struct GroupEvent: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let groupID: UUID
    let type: GroupEventType
    let actorMemberID: UUID?
    /// English audit text, kept for exports and for events saved before `args` existed.
    let detail: String
    /// The pieces of the sentence (names, formatted amounts) so it can be shown in the user's language.
    var args: [String]?
    let createdAt: Date

    /// The event as a sentence in the current language. Falls back to `detail` for older saved events.
    var localizedText: String {
        let a = args ?? []
        func arg(_ i: Int) -> String { a.indices.contains(i) ? a[i] : "" }
        if a.isEmpty && type != .groupCreated && type != .groupArchived { return detail }
        switch type {
        case .groupCreated: return loc("Created the group")
        case .groupArchived: return loc("Archived the group")
        case .memberJoined: return loc("\(arg(0)) joined")
        case .memberAdded: return loc("Added \(arg(0))")
        case .memberRemoved: return loc("Removed \(arg(0))")
        case .memberLeft: return loc("\(arg(0)) left")
        case .expenseAdded: return loc("\(arg(0)) paid \(arg(1)) for \(arg(2))")
        case .expenseDeleted: return loc("Deleted \(arg(0))")
        case .expenseEdited: return loc("Edited \(arg(0))")
        case .settlementRecorded: return loc("\(arg(0)) paid \(arg(1)) \(arg(2)) — waiting for confirmation")
        case .settlementConfirmed: return loc("\(arg(0)) received \(arg(1)) from \(arg(2))")
        case .settlementRejected: return loc("Rejected \(arg(0)) from \(arg(1))")
        case .settlementCancelled: return loc("Cancelled \(arg(0)) from \(arg(1))")
        }
    }
}

nonisolated struct ExpenseDraft: Sendable {
    var title: String
    var note: String = ""
    var category: ExpenseCategory = .general
    var total: Money
    var paidBy: UUID
    var method: SplitMethod = .equal
    /// Used by `.equal`: who shares the expense.
    var participants: [UUID] = []
    /// Used by `.amounts` (cents) and `.percentages` (basis points).
    var values: [UUID: Int] = [:]
    var date: Date = .now
    /// A new receipt photo (JPEG) to upload with this expense. `nil` keeps whatever is attached.
    var receipt: Data? = nil
}

// MARK: - Read models returned by the repository

nonisolated struct GroupSummary: Identifiable, Hashable, Sendable {
    var id: UUID { group.id }
    let group: ExpenseGroup
    let activeMemberCount: Int
    /// The caller's net position in this group in cents (positive: owed to them).
    let myNet: Int
    let totalSpent: Money
}

nonisolated struct GroupDetail: Sendable {
    let group: ExpenseGroup
    let members: [GroupMember]
    let expenses: [GroupExpense]
    let settlements: [GroupSettlement]
    let balances: [UUID: MemberBalance]
    let suggestions: [SuggestedTransfer]
    let events: [GroupEvent]
    let myMemberID: UUID
    let myRole: GroupRole
    let totalSpent: Money

    func member(_ id: UUID) -> GroupMember? { members.first { $0.id == id } }
    func name(_ id: UUID) -> String { member(id)?.displayName ?? "Former member" }
    var activeMembers: [GroupMember] { members.filter { !$0.isRemoved } }
    var myNet: Int { balances[myMemberID]?.net ?? 0 }
}

nonisolated struct GroupActivityItem: Identifiable, Hashable, Sendable {
    var id: UUID { event.id }
    let event: GroupEvent
    let groupName: String
}

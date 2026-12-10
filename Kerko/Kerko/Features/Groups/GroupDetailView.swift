import SwiftUI

@Observable
final class GroupDetailViewModel {
    private(set) var detail: GroupDetail?
    private(set) var errorMessage: String?
    private(set) var isWorking = false

    let groupID: UUID
    private let repository: any GroupRepository

    init(groupID: UUID, repository: any GroupRepository) {
        self.groupID = groupID
        self.repository = repository
    }

    func load() async {
        do {
            detail = try await repository.detail(groupID: groupID)
            errorMessage = nil
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Runs a mutation, then reloads. Returns false (and shows the message) when the trusted layer rejects it.
    @discardableResult
    func perform(_ work: () async throws -> Void) async -> Bool {
        isWorking = true
        defer { isWorking = false }
        do {
            try await work()
            await load()
            Haptics.success()
            return true
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
            return false
        }
    }

    func clearError() { errorMessage = nil }

    // Intent wrappers
    func record(from: UUID, to: UUID, amount: Money, note: String = "") async {
        await perform { try await repository.recordSettlement(groupID: groupID, from: from, to: to, amount: amount, note: note) }
    }
    func resolve(_ id: UUID, confirm: Bool) async { await perform { try await repository.resolveSettlement(settlementID: id, confirm: confirm) } }
    func delete(_ expense: GroupExpense) async { await perform { try await repository.deleteExpense(expenseID: expense.id) } }
    @discardableResult func archive(force: Bool) async -> Bool { await perform { try await repository.archive(groupID: groupID, force: force) } }
    func addGuest(_ name: String) async -> Bool { await perform { try await repository.addGuest(groupID: groupID, name: name) } }
    func remove(_ member: GroupMember) async { await perform { try await repository.removeMember(groupID: groupID, memberID: member.id) } }
    func setAdmin(_ member: GroupMember, _ isAdmin: Bool) async { await perform { try await repository.setAdmin(groupID: groupID, memberID: member.id, isAdmin: isAdmin) } }
}

struct GroupDetailView: View {
    let groupID: UUID
    @Environment(AppEnvironment.self) private var environment
    @Environment(GroupsStore.self) private var store
    @State private var model: GroupDetailViewModel?
    @State private var tab: Tab = .expenses
    @State private var showingAdd = false
    @State private var editingExpense: GroupExpense?
    @State private var showingInvite = false
    @State private var showingMembers = false
    @State private var confirmArchive = false
    @State private var categoryFilter: ExpenseCategory?
    @State private var memberFilter: UUID?
    @State private var searchText = ""

    enum Tab: String, CaseIterable, Identifiable {
        case expenses, balances, activity
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .expenses: "Expenses"
            case .balances: "Balances"
            case .activity: "Activity"
            }
        }
    }

    var body: some View {
        KScreen {
            if let model, let detail = model.detail {
                content(model, detail)
            } else if let message = model?.errorMessage {
                EmptyStateView(symbol: "exclamationmark.triangle", title: "Couldn't open group", verbatimMessage: message)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(model?.detail?.group.name ?? loc("Group"))
        .kInlineNavigationTitle()
        .task(id: groupID) {
            let m = GroupDetailViewModel(groupID: groupID, repository: environment.groups)
            model = m
            await m.load()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-KERKO_OPEN_ADD_EXPENSE") { try? await Task.sleep(for: .seconds(1)); showingAdd = true }
            #endif
        }
        .onDisappear { Task { await store.refresh() } }
    }

    @ViewBuilder private func content(_ model: GroupDetailViewModel, _ detail: GroupDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KSpacing.l) {
                header(detail).kAppear(0)
                if let message = model.errorMessage { ErrorBanner(message: message) }
                Picker("Section", selection: $tab) { ForEach(Tab.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden()
                switch tab {
                case .expenses: expensesSection(model, detail)
                case .balances: BalancesSection(model: model, detail: detail)
                case .activity: activitySection(detail)
                }
            }
            .padding(.horizontal, KSpacing.screenMargin)
            .padding(.top, KSpacing.s)
            .padding(.bottom, 100)
        }
        .refreshable { await model.load() }
        .safeAreaInset(edge: .bottom) {
            if !detail.group.isArchived {
                Button { showingAdd = true } label: { Label("Add expense", systemImage: "plus") }
                    .buttonStyle(.kPrimary)
                    .padding(.horizontal, KSpacing.screenMargin)
                    .padding(.vertical, KSpacing.m)
                    .background(.bar)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if !detail.group.isArchived {
                        Button { showingInvite = true } label: { Label("Invite people", systemImage: "person.badge.plus") }
                    }
                    Button { showingMembers = true } label: { Label("Members", systemImage: "person.2") }
                    if detail.myRole == .owner && !detail.group.isArchived {
                        Divider()
                        Button(role: .destructive) { confirmArchive = true } label: { Label("Archive group", systemImage: "archivebox") }
                    }
                } label: { Label("Options", systemImage: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $showingAdd) {
            AddExpenseView(detail: detail) { draft in
                await model.perform { try await environment.groups.addExpense(groupID: groupID, draft: draft) }
            }
        }
        .sheet(item: $editingExpense) { expense in
            AddExpenseView(detail: detail, editing: expense) { draft in
                await model.perform { try await environment.groups.updateExpense(expenseID: expense.id, draft: draft) }
            }
        }
        .sheet(isPresented: $showingInvite) { GroupInviteView(group: detail.group) }
        .sheet(isPresented: $showingMembers) { MembersView(model: model, detail: detail) }
        .confirmationDialog("Archive this group?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archive", role: .destructive) {
                Task {
                    let unsettled = detail.balances.values.contains { $0.net != 0 }
                    await model.archive(force: unsettled)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if detail.balances.values.contains(where: { $0.net != 0 }) {
                Text("Some balances aren't settled. The group becomes read-only and the invite link stops working.")
            } else {
                Text("Everyone is settled. The group becomes read-only and the invite link stops working.")
            }
        }
    }

    // MARK: Header

    private func header(_ detail: GroupDetail) -> some View {
        VStack(alignment: .leading, spacing: KSpacing.l) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total spent").font(.kCaption).foregroundStyle(.white.opacity(0.7))
                    Text(detail.totalSpent.formatted).font(.kAmount(.largeTitle)).foregroundStyle(.white)
                        .contentTransition(.numericText()).animation(.snappy, value: detail.totalSpent.minorUnits)
                }
                Spacer()
                if detail.group.isArchived {
                    Label("Archived", systemImage: "archivebox").font(.kCaption).foregroundStyle(.white.opacity(0.7))
                }
            }
            HStack {
                Text(balanceSentence(detail.myNet)).font(.kHeadline)
                    .foregroundStyle(detail.myNet > 0 ? KBrand.mint : detail.myNet < 0 ? Color(red: 1, green: 0.62, blue: 0.64) : .white)
                Spacer()
                Text("\(detail.activeMembers.count) people").font(.kCallout).foregroundStyle(.white.opacity(0.7))
            }
            .padding(.horizontal, KSpacing.m).frame(minHeight: 44)
            .background(.white.opacity(0.12), in: Capsule())
            if detail.myNet != 0, !detail.group.isArchived {
                // The way to act on the balance above: the Balances tab has the suggested payments and "I paid".
                Button { withAnimation { tab = .balances } } label: {
                    Text(detail.myNet < 0 ? "Settle up" : "See who owes you")
                        .font(.system(.headline, design: .rounded, weight: .semibold)).foregroundStyle(KBrand.navy)
                        .frame(maxWidth: .infinity, minHeight: 50).background(.white, in: Capsule())
                }
            }
        }
        .padding(KSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [KBrand.navyLift, KBrand.navy], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(KBrand.mint.opacity(0.2)).frame(width: 200).blur(radius: 55).offset(x: 60, y: -50)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: Expenses

    private func filtered(_ detail: GroupDetail) -> [GroupExpense] {
        detail.expenses.filter { e in
            (categoryFilter == nil || e.category == categoryFilter)
            && (memberFilter == nil || e.paidBy == memberFilter || e.shares[memberFilter!] != nil)
            && (searchText.isEmpty || e.title.matchesSearch(searchText) || e.note.matchesSearch(searchText))
        }
    }

    @ViewBuilder private func expensesSection(_ model: GroupDetailViewModel, _ detail: GroupDetail) -> some View {
        let expenses = filtered(detail)
        VStack(alignment: .leading, spacing: KSpacing.m) {
            HStack(spacing: KSpacing.s) {
                TextField("Search expenses", text: $searchText)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, KSpacing.m).frame(minHeight: 44)
                    .background(KColor.surface, in: RoundedRectangle(cornerRadius: KRadius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: KRadius.control, style: .continuous).stroke(KColor.separator, lineWidth: 1))
                Menu {
                    Picker("Category", selection: $categoryFilter) {
                        Text("All categories").tag(ExpenseCategory?.none)
                        ForEach(ExpenseCategory.allCases) { Label($0.title, systemImage: $0.symbol).tag(ExpenseCategory?.some($0)) }
                    }
                    Picker("Person", selection: $memberFilter) {
                        Text("Everyone").tag(UUID?.none)
                        ForEach(detail.activeMembers) { Text($0.displayName).tag(UUID?.some($0.id)) }
                    }
                } label: {
                    Image(systemName: categoryFilter != nil || memberFilter != nil ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Filter expenses")
            }

            if detail.expenses.isEmpty {
                KCard { EmptyStateView(symbol: "receipt", title: "No expenses yet", message: "Add the first one — who paid and who shares it.") }
            } else if expenses.isEmpty {
                KCard { EmptyStateView(symbol: "magnifyingglass", title: "Nothing matches", message: "Try a different search or clear the filters.") }
            } else {
                KCard(padding: KSpacing.m) {
                    VStack(spacing: 0) {
                        ForEach(Array(expenses.enumerated()), id: \.element.id) { index, expense in
                            ExpenseRow(expense: expense, detail: detail)
                                .contextMenu {
                                    if !detail.group.isArchived && (expense.createdBy == detail.myMemberID || detail.myRole.canManage) {
                                        Button { editingExpense = expense } label: { Label("Edit", systemImage: "pencil") }
                                        Button(role: .destructive) { Task { await model.delete(expense) } } label: { Label("Delete", systemImage: "trash") }
                                    }
                                }
                            if index < expenses.count - 1 { Divider().overlay(KColor.separator) }
                        }
                    }
                }
                Text("Touch and hold an expense to edit or delete it.").font(.kCaption).foregroundStyle(KColor.textSecondary)
            }
        }
    }

    private func activitySection(_ detail: GroupDetail) -> some View {
        KCard {
            VStack(alignment: .leading, spacing: KSpacing.l) {
                ForEach(detail.events.prefix(60)) { event in
                    HStack(alignment: .top, spacing: KSpacing.m) {
                        Circle().fill(KColor.accent).frame(width: 8, height: 8).padding(.top, 6).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: event.localizedText)
                                .font(.kCallout).foregroundStyle(KColor.textPrimary)
                            Text(event.createdAt.kRelative()).font(.kCaption).foregroundStyle(KColor.textSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

struct ExpenseRow: View {
    let expense: GroupExpense
    let detail: GroupDetail

    /// What this expense means for me, so "who owes whom" is visible without opening the Balances tab.
    private var myPart: (text: String, color: Color)? {
        let me = detail.myMemberID
        let share = expense.shares[me] ?? 0
        if expense.paidBy == me {
            let lent = expense.total.minorUnits - share
            return lent > 0 ? (loc("You lent \(Money(minorUnits: lent).formatted)"), KColor.success) : nil
        }
        return share > 0 ? (loc("You owe \(Money(minorUnits: share).formatted)"), KColor.danger) : (loc("Not in this one"), KColor.textSecondary)
    }

    var body: some View {
        HStack(spacing: KSpacing.m) {
            CategoryIcon(category: expense.category)
            VStack(alignment: .leading, spacing: 2) {
                Text(expense.title).font(.kHeadline).foregroundStyle(KColor.textPrimary).lineLimit(1)
                Text(verbatim: expense.shares.count == 1
                     ? loc("\(detail.name(expense.paidBy)) paid · split 1 way")
                     : loc("\(detail.name(expense.paidBy)) paid · split \(expense.shares.count) ways"))
                    .font(.kCallout).foregroundStyle(KColor.textSecondary).lineLimit(1)
                if !expense.note.isEmpty { Text(expense.note).font(.kCaption).foregroundStyle(KColor.textSecondary).lineLimit(1) }
            }
            Spacer(minLength: KSpacing.s)
            if let path = expense.receiptPath { ReceiptThumbnail(path: path, size: 36) }
            VStack(alignment: .trailing, spacing: 2) {
                Text(expense.total.formatted).font(.kAmount(.headline)).foregroundStyle(KColor.textPrimary)
                Text(expense.date.kDayMonth()).font(.kCaption).foregroundStyle(KColor.textSecondary)
                if let mine = myPart { Text(verbatim: mine.text).font(.kCaption.weight(.semibold)).foregroundStyle(mine.color) }
            }
        }
        .padding(.vertical, KSpacing.s)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Balances & settle up

struct BalancesSection: View {
    let model: GroupDetailViewModel
    let detail: GroupDetail

    var body: some View {
        VStack(alignment: .leading, spacing: KSpacing.l) {
            settleUp
            pending
            balances
            history
        }
    }

    // Suggested transfers with a plain-language explanation of each.
    @ViewBuilder private var settleUp: some View {
        VStack(alignment: .leading, spacing: KSpacing.s) {
            Text("Settle up").font(.kHeadline).foregroundStyle(KColor.textPrimary)
            if detail.suggestions.isEmpty {
                KCard { EmptyStateView(symbol: "checkmark.circle", title: "All settled", message: "Nobody owes anything right now.") }
            } else {
                Text("The fewest payments that clear everything:").font(.kCallout).foregroundStyle(KColor.textSecondary)
                ForEach(detail.suggestions) { transfer in
                    SuggestionCard(model: model, detail: detail, transfer: transfer)
                }
            }
        }
    }

    @ViewBuilder private var pending: some View {
        let list = detail.settlements.filter { $0.status == .pending }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: KSpacing.s) {
                Text("Waiting for confirmation").font(.kHeadline).foregroundStyle(KColor.textPrimary)
                ForEach(list) { settlement in
                    KCard {
                        VStack(alignment: .leading, spacing: KSpacing.m) {
                            Text("\(detail.name(settlement.from)) paid \(detail.name(settlement.to)) \(settlement.amount.formatted)")
                                .font(.kBody).foregroundStyle(KColor.textPrimary)
                            if !settlement.note.isEmpty { Text(settlement.note).font(.kCaption).foregroundStyle(KColor.textSecondary) }
                            HStack(spacing: KSpacing.m) {
                                if canConfirm(settlement) {
                                    Button("Confirm") { Task { await model.resolve(settlement.id, confirm: true) } }.buttonStyle(.kPrimary)
                                    Button("Reject") { Task { await model.resolve(settlement.id, confirm: false) } }.buttonStyle(.kDestructive)
                                } else if settlement.from == detail.myMemberID {
                                    Text("Waiting for \(detail.name(settlement.to))…").font(.kCaption).foregroundStyle(KColor.textSecondary)
                                    Spacer()
                                    Button("Cancel") { Task { await model.resolve(settlement.id, confirm: false) } }.buttonStyle(.kSecondary)
                                }
                            }
                            .disabled(model.isWorking)
                        }
                    }
                }
            }
        }
    }

    private func canConfirm(_ s: GroupSettlement) -> Bool {
        s.to == detail.myMemberID || (detail.member(s.to)?.userID == nil && detail.myRole.canManage)
    }

    private var balances: some View {
        VStack(alignment: .leading, spacing: KSpacing.s) {
            Text("Everyone's balance").font(.kHeadline).foregroundStyle(KColor.textPrimary)
            KCard(padding: KSpacing.m) {
                VStack(spacing: 0) {
                    let members = detail.members.filter { !$0.isRemoved || (detail.balances[$0.id]?.net ?? 0) != 0 }
                    ForEach(Array(members.enumerated()), id: \.element.id) { index, member in
                        let b = detail.balances[member.id]
                        HStack(spacing: KSpacing.m) {
                            Avatar(name: member.displayName, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(member.displayName + (member.id == detail.myMemberID ? " (you)" : "")).font(.kHeadline).foregroundStyle(KColor.textPrimary)
                                Text("Paid \(Money(minorUnits: b?.paid ?? 0).formatted) · share \(Money(minorUnits: b?.owed ?? 0).formatted)")
                                    .font(.kCaption).foregroundStyle(KColor.textSecondary)
                            }
                            Spacer()
                            BalanceChip(net: b?.net ?? 0)
                        }
                        .padding(.vertical, KSpacing.s)
                        .accessibilityElement(children: .combine)
                        if index < members.count - 1 { Divider().overlay(KColor.separator) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var history: some View {
        let done = detail.settlements.filter { $0.status != .pending }
        if !done.isEmpty {
            VStack(alignment: .leading, spacing: KSpacing.s) {
                Text("Settlement history").font(.kHeadline).foregroundStyle(KColor.textPrimary)
                KCard {
                    VStack(alignment: .leading, spacing: KSpacing.m) {
                        ForEach(done) { s in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(detail.name(s.from)) → \(detail.name(s.to))").font(.kCallout).foregroundStyle(KColor.textPrimary)
                                    Text(verbatim: "\(s.status.title) · \((s.resolvedAt ?? s.createdAt).kFormatted(date: .abbreviated, time: .shortened))")
                                        .font(.kCaption).foregroundStyle(KColor.textSecondary)
                                }
                                Spacer()
                                Text(s.amount.formatted).font(.kAmount(.callout))
                                    .foregroundStyle(s.status == .confirmed ? KColor.textPrimary : KColor.textSecondary)
                                    .strikethrough(s.status != .confirmed)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        Text("Payments between friends are recorded by people and confirmed by the receiver. Kërko doesn't move or verify this money.")
                            .font(.kCaption).foregroundStyle(KColor.textSecondary)
                    }
                }
            }
        }
    }
}

struct SuggestionCard: View {
    let model: GroupDetailViewModel
    let detail: GroupDetail
    let transfer: SuggestedTransfer

    private var explanation: String {
        let b = detail.balances[transfer.from]
        let name = detail.name(transfer.from)
        let paid = Money(minorUnits: b?.paid ?? 0).formatted
        let owed = Money(minorUnits: b?.owed ?? 0).formatted
        let back = Money(minorUnits: b?.sent ?? 0).formatted
        let left = Money(minorUnits: max(0, -(b?.net ?? 0))).formatted
        return (b?.sent ?? 0) > 0
            ? loc("\(name) paid \(paid) towards expenses, their share is \(owed) and they have paid back \(back), so they still owe \(left) overall.")
            : loc("\(name) paid \(paid) towards expenses, their share is \(owed), so they still owe \(left) overall.")
    }

    var body: some View {
        KCard {
            VStack(alignment: .leading, spacing: KSpacing.m) {
                HStack {
                    Text("\(detail.name(transfer.from)) pays \(detail.name(transfer.to))").font(.kHeadline).foregroundStyle(KColor.textPrimary)
                    Spacer()
                    Text(Money(minorUnits: transfer.amount).formatted).font(.kAmount(.headline)).foregroundStyle(KColor.textPrimary)
                }
                Text(explanation).font(.kCaption).foregroundStyle(KColor.textSecondary)
                if let action {
                    Button(action.title) {
                        Task { await model.record(from: transfer.from, to: transfer.to, amount: Money(minorUnits: transfer.amount)) }
                    }
                    .buttonStyle(.kSecondary)
                    .disabled(model.isWorking || detail.group.isArchived)
                    Text(action.footnote).font(.kCaption).foregroundStyle(KColor.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var action: (title: String, footnote: String)? {
        let me = detail.myMemberID
        if transfer.from == me { return (loc("I paid \(detail.name(transfer.to))"), loc("Marks it as paid; \(detail.name(transfer.to)) confirms it.")) }
        if transfer.to == me { return (loc("I received it"), loc("Confirms the money reached you.")) }
        if detail.myRole.canManage && (detail.member(transfer.from)?.userID == nil || detail.member(transfer.to)?.userID == nil) {
            return (loc("Record this payment"), loc("You're recording it on their behalf."))
        }
        return nil
    }
}

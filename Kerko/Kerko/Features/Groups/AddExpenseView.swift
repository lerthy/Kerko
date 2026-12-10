import SwiftUI

@Observable
final class AddExpenseViewModel {
    var amountText = ""
    var title = ""
    var note = ""
    var receipt: Data?
    var category: ExpenseCategory = .general
    var paidBy: UUID
    var method: SplitMethod = .equal
    var date = Date()
    var included: Set<UUID>
    var valueTexts: [UUID: String] = [:]

    let members: [GroupMember]

    init(members: [GroupMember], me: UUID, editing expense: GroupExpense? = nil) {
        self.members = members
        self.paidBy = me
        self.included = Set(members.map(\.id))
        if let expense {
            amountText = expense.total.plainString
            title = expense.title
            note = expense.note
            category = expense.category
            paidBy = expense.paidBy
            date = expense.date
            included = Set(expense.shares.keys)
            if expense.splitMethod == .equal {
                method = .equal
            } else {
                // Percentages aren't stored, so editing shows the exact amounts each person owes.
                method = .amounts
                valueTexts = expense.shares.mapValues { Money(minorUnits: $0).plainString }
            }
        }
    }

    var total: Money? { Money.parse(amountText) }

    /// Values typed per person: cents for `.amounts`, basis points (hundredths of a percent) for `.percentages`.
    var values: [UUID: Int] {
        valueTexts.compactMapValues { Money.parse($0)?.minorUnits }
    }

    /// Live preview computed with the same calculator the server uses. The server recomputes and is authoritative;
    /// for equal splits it may hand the odd cent to a different person, so the preview is labelled as approximate.
    var preview: Result<[UUID: Int], SplitError>? {
        guard let total, total.minorUnits > 0 else { return nil }
        return Result {
            switch method {
            case .equal: try SplitCalculator.equal(total: total, participants: Array(included))
            case .amounts: try SplitCalculator.amounts(total: total, amounts: values.filter { included.contains($0.key) })
            case .percentages: try SplitCalculator.percentages(total: total, basisPoints: values.filter { included.contains($0.key) })
            }
        }.mapError { $0 as! SplitError }
    }

    var validationMessage: String? {
        if case .failure(let error)? = preview { return error.localizedDescription }
        return nil
    }

    var canSave: Bool {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty, case .success? = preview else { return false }
        return true
    }

    /// Cents or percent still unassigned, for the helper text under the person fields.
    var remainingText: String? {
        guard let total, method != .equal else { return nil }
        let entered = values.filter { included.contains($0.key) }.values.reduce(0, +)
        switch method {
        case .amounts:
            let rest = total.minorUnits - entered
            return rest == 0 ? loc("Fully assigned")
                : rest > 0 ? loc("\(Money(minorUnits: rest).formatted) left to assign")
                : loc("\(Money(minorUnits: -rest).formatted) too much")
        case .percentages:
            let rest = 10_000 - entered
            let left = String(format: "%.2f", Double(abs(rest)) / 100)
            return rest == 0 ? loc("100% assigned")
                : rest > 0 ? loc("\(left)% left")
                : loc("\(left)% too much")
        case .equal: return nil
        }
    }

    func draft() -> ExpenseDraft? {
        guard let total, canSave else { return nil }
        var draft = ExpenseDraft(title: title, note: note, category: category, total: total, paidBy: paidBy, method: method, date: date)
        draft.receipt = receipt
        switch method {
        case .equal: draft.participants = Array(included)
        case .amounts, .percentages: draft.values = values.filter { included.contains($0.key) }
        }
        return draft
    }

    /// Splits evenly among the chosen people (convenience when switching to amounts/percent).
    func prefillEvenly() {
        guard let total, !included.isEmpty else { return }
        switch method {
        case .amounts:
            if let shares = try? SplitCalculator.equal(total: total, participants: Array(included)) {
                valueTexts = shares.mapValues { Money(minorUnits: $0).plainString }
            }
        case .percentages:
            let even = SplitCalculatorHelper.evenBasisPoints(Array(included))
            valueTexts = even.mapValues { Money(minorUnits: $0).plainString }
        case .equal: break
        }
    }
}

private enum SplitCalculatorHelper {
    /// 100.00% divided among people in whole basis points, remainder to the first ones (stable order).
    static func evenBasisPoints(_ ids: [UUID]) -> [UUID: Int] {
        let ordered = ids.sorted { $0.uuidString < $1.uuidString }
        guard !ordered.isEmpty else { return [:] }
        let base = 10_000 / ordered.count
        let extra = 10_000 % ordered.count
        return Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($1, base + ($0 < extra ? 1 : 0)) })
    }
}

struct AddExpenseView: View {
    let detail: GroupDetail
    var editing: GroupExpense?
    let onSave: (ExpenseDraft) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var model: AddExpenseViewModel
    @State private var isSaving = false
    @FocusState private var amountFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 48

    init(detail: GroupDetail, editing: GroupExpense? = nil, onSave: @escaping (ExpenseDraft) async -> Bool) {
        self.detail = detail
        self.editing = editing
        self.onSave = onSave
        _model = State(initialValue: AddExpenseViewModel(members: detail.activeMembers, me: detail.myMemberID, editing: editing))
    }

    var body: some View {
        NavigationStack {
            KScreen {
                ScrollView {
                    VStack(alignment: .leading, spacing: KSpacing.xl) {
                        amount
                        KField(title: "What was it for?") { TextField("Dinner, fuel, tickets…", text: $model.title) }
                        categoryPicker
                        paidByPicker
                        splitSection
                        breakdown
                        KField(title: "Note (optional)") { TextField("Anything worth remembering", text: $model.note) }
                        ReceiptPicker(jpeg: $model.receipt, existingPath: editing?.receiptPath)
                        Button(editing == nil ? "Add expense" : "Save changes") { Task { await save() } }
                            .buttonStyle(.kPrimary(loading: isSaving))
                            .disabled(!model.canSave || isSaving)
                    }
                    .padding(.horizontal, KSpacing.screenMargin)
                    .padding(.bottom, KSpacing.xl)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(editing == nil ? "New expense" : "Edit expense")
            .kInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { amountFocused = editing == nil }
        }
    }

    private var amount: some View {
        VStack(spacing: KSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: KSpacing.xs) {
                Text("€").font(.kAmount(.title)).foregroundStyle(.white.opacity(0.7))
                TextField("", text: $model.amountText, prompt: Text("0,00").foregroundStyle(.white.opacity(0.3)))
                    .font(.system(size: amountSize, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white).tint(KBrand.mint)
                    .textFieldStyle(.plain).kDecimalKeyboard().multilineTextAlignment(.center).fixedSize()
                    .focused($amountFocused).accessibilityLabel("Total amount in euros")
            }
            if let total = model.total, total.minorUnits > GroupLimits.maxExpense.minorUnits {
                Text("Maximum is \(GroupLimits.maxExpense.formatted).").font(.kCaption).foregroundStyle(Color(red: 1, green: 0.62, blue: 0.64))
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, KSpacing.xl)
        .kNavyCard()
        .kAppear(0)
    }

    private var categoryPicker: some View {
        VStack(alignment: .leading, spacing: KSpacing.s) {
            Text("Category").font(.kCaption).foregroundStyle(KColor.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: KSpacing.s) {
                    ForEach(ExpenseCategory.allCases) { category in
                        Button { model.category = category } label: {
                            Label(category.title, systemImage: category.symbol)
                                .font(.kCallout.weight(.medium))
                                .padding(.horizontal, KSpacing.m).frame(minHeight: 40)
                                .foregroundStyle(model.category == category ? KColor.textOnAccent : KColor.textPrimary)
                                .background(model.category == category ? KColor.accent : KColor.surface, in: Capsule())
                                .overlay(Capsule().stroke(KColor.separator, lineWidth: model.category == category ? 0 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(model.category == category ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var paidByPicker: some View {
        KField(title: "Who paid?") {
            Picker("Who paid?", selection: $model.paidBy) {
                ForEach(model.members) { Text(verbatim: label(for: $0)).tag($0.id) }
            }
            .labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var splitSection: some View {
        VStack(alignment: .leading, spacing: KSpacing.m) {
            Text("Split").font(.kCaption).foregroundStyle(KColor.textSecondary)
            Picker("Split method", selection: $model.method) { ForEach(SplitMethod.allCases, id: \.self) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented).labelsHidden()
                .onChange(of: model.method) { _, _ in model.prefillEvenly() }

            KCard(padding: KSpacing.m) {
                VStack(spacing: 0) {
                    ForEach(Array(model.members.enumerated()), id: \.element.id) { index, member in
                        let isIn = model.included.contains(member.id)
                        HStack(spacing: KSpacing.m) {
                            Button {
                                if isIn { model.included.remove(member.id) } else { model.included.insert(member.id) }
                                model.prefillEvenly()
                            } label: {
                                HStack(spacing: KSpacing.m) {
                                    Image(systemName: isIn ? "checkmark.circle.fill" : "circle").foregroundStyle(isIn ? KColor.accent : KColor.textSecondary)
                                    Text(verbatim: label(for: member)).font(.kBody).foregroundStyle(KColor.textPrimary)
                                    Spacer()
                                }
                                .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: isIn ? loc("\(member.displayName), included") : loc("\(member.displayName), excluded")))

                            if isIn && model.method != .equal {
                                HStack(spacing: 2) {
                                    TextField("0", text: Binding(get: { model.valueTexts[member.id] ?? "" }, set: { model.valueTexts[member.id] = $0 }))
                                        .textFieldStyle(.plain).kDecimalKeyboard().multilineTextAlignment(.trailing).frame(width: 80)
                                    Text(model.method == .amounts ? "€" : "%").foregroundStyle(KColor.textSecondary)
                                }
                                .padding(.horizontal, KSpacing.s).frame(minHeight: 36)
                                .background(KColor.surfaceRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                        if index < model.members.count - 1 { Divider().overlay(KColor.separator) }
                    }
                }
            }
            if let remaining = model.remainingText {
                Text(remaining).font(.kCaption).foregroundStyle(model.validationMessage == nil ? KColor.success : KColor.warning)
            }
        }
    }

    /// "Clear breakdown before confirming."
    @ViewBuilder private var breakdown: some View {
        if let preview = model.preview {
            VStack(alignment: .leading, spacing: KSpacing.s) {
                Text("Breakdown").font(.kCaption).foregroundStyle(KColor.textSecondary)
                switch preview {
                case .success(let shares):
                    KCard {
                        VStack(spacing: KSpacing.m) {
                            ForEach(model.members.filter { shares[$0.id] != nil }) { member in
                                DetailRow(verbatim: member.displayName, value: (model.method == .equal ? "≈ " : "") + Money(minorUnits: shares[member.id] ?? 0).formatted)
                            }
                            Divider().overlay(KColor.separator)
                            DetailRow(verbatim: loc("\(model.members.first { $0.id == model.paidBy }?.displayName ?? loc("Someone")) paid"), value: model.total?.formatted ?? "")
                        }
                    }
                    if model.method == .equal, let total = model.total, total.minorUnits % max(1, shares.count) != 0 {
                        Text("Extra cents are shared out automatically so the total always adds up exactly.").font(.kCaption).foregroundStyle(KColor.textSecondary)
                    }
                case .failure:
                    if let message = model.validationMessage { ErrorBanner(message: message) }
                }
            }
        }
    }

    private func label(for member: GroupMember) -> String {
        member.id == detail.myMemberID ? loc("\(member.displayName) (you)") : member.displayName
    }

    private func save() async {
        guard let draft = model.draft() else { return }
        isSaving = true
        defer { isSaving = false }
        if await onSave(draft) { dismiss() }
    }
}

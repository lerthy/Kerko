import SwiftUI

@Observable
final class CreateRequestViewModel {
    var amountText = ""
    var recipientName: String
    var description = ""
    var expiryDays = RequestLimits.defaultExpiryDays
    private(set) var isSaving = false
    private(set) var errorMessage: String?
    private(set) var created: PaymentRequest?
    private(set) var createdBatch: [PaymentRequest] = []
    /// Optional photo (JPEG) to attach to a single request.
    var receipt: Data?
    private(set) var receiptFailed = false

    // Asking several people at once (one link per person)
    var multiple = false
    var payersText = ""
    var batchMode: BatchMode = .sameEach

    enum BatchMode: String, CaseIterable, Identifiable {
        case sameEach, splitTotal
        var id: String { rawValue }
        var title: LocalizedStringKey { self == .sameEach ? "Same amount each" : "Split the total equally" }
    }

    init(defaultRecipient: String) { recipientName = defaultRecipient }

    var amount: Money? { Money.parse(amountText) }

    /// Names typed for a request to several people, split on commas or new lines.
    var payerNames: [String] {
        payersText.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var hasDuplicatePayerNames: Bool {
        let keys = payerNames.map { $0.searchKey }
        return Set(keys).count != keys.count
    }

    /// What each person will be asked for. For "split the total", leftover cents are shared out so the total is exact.
    var batchShares: [BatchShare]? {
        guard multiple, let amount, amount.minorUnits > 0, !payerNames.isEmpty else { return nil }
        switch batchMode {
        case .sameEach:
            return payerNames.map { BatchShare(label: $0, amount: amount) }
        case .splitTotal:
            // Whole cents only: everyone gets the same base amount and the first few people the extra cents,
            // so the shares always add up to the total exactly and never change between renders.
            let n = payerNames.count
            let base = amount.minorUnits / n, extra = amount.minorUnits % n
            return payerNames.enumerated().map { BatchShare(label: $1, amount: Money(minorUnits: base + ($0 < extra ? 1 : 0))) }
        }
    }

    var batchHint: String? {
        guard multiple else { return nil }
        if payerNames.count < 2 { return loc("Add at least two names, separated by commas.") }
        if payerNames.count > BatchLimits.maxPeople { return loc("You can ask up to \(BatchLimits.maxPeople) people at once.") }
        if hasDuplicatePayerNames { return loc("Each person needs a different name.") }
        if let shares = batchShares, let smallest = shares.map(\.amount).min(), smallest < RequestLimits.minimumAmount {
            return loc("Each person must be asked for at least \(RequestLimits.minimumAmount.formatted).")
        }
        return nil
    }

    /// Inline validation message, shown only after the user has typed something.
    var amountHint: String? {
        guard !amountText.isEmpty else { return nil }
        guard let amount else { return loc("Enter an amount like 25 or 25,50.") }
        if amount < RequestLimits.minimumAmount { return loc("Minimum is \(RequestLimits.minimumAmount.formatted).") }
        if amount > RequestLimits.maximumAmount { return loc("Maximum in this demo is \(RequestLimits.maximumAmount.formatted).") }
        return nil
    }

    var canSubmit: Bool {
        guard let amount else { return false }
        let base = amountHint == nil && amount >= RequestLimits.minimumAmount && !recipientName.trimmingCharacters(in: .whitespaces).isEmpty
        return multiple ? base && batchHint == nil && batchShares != nil : base
    }

    func submit(repository: any PaymentRequestRepository, store: RequestsStore, receipts: (any ReceiptService)? = nil) async {
        guard let amount, canSubmit, !isSaving else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            if multiple, let shares = batchShares {
                let requests = try await repository.createBatch(recipientName: recipientName, description: description, expiresInDays: expiryDays, shares: shares)
                requests.forEach(store.upsert)
                createdBatch = requests
                Haptics.success()
                return
            }
            var request = try await repository.create(recipientName: recipientName, amount: amount, description: description, expiresInDays: expiryDays)
            if let receipt, let receipts {
                // The request exists either way; a failed upload is reported on the share screen instead of losing it.
                do { try await receipts.attachRequestReceipt(requestID: request.id, jpeg: receipt)
                    if let fresh = try? await repository.request(id: request.id) { request = fresh }
                } catch { receiptFailed = true }
            }
            store.upsert(request)
            created = request
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}

/// Sheet content: create form, then the share screen for the new request.
struct CreateRequestFlow: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionStore.self) private var session
    @Environment(RequestsStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var model: CreateRequestViewModel?

    var body: some View {
        NavigationStack {
            if let model {
                Group {
                    if !model.createdBatch.isEmpty {
                        BatchShareView(requests: model.createdBatch, isJustCreated: true)
                    } else if let created = model.created {
                        ShareRequestView(request: created, isJustCreated: true, notice: model.receiptFailed ? loc("Request created, but the photo could not be attached.") : nil)
                    } else {
                        CreateRequestForm(model: model)
                    }
                }
                .kAnimation(.easeInOut, value: model.created?.id ?? model.createdBatch.first?.id)
            }
        }
        .task {
            if model == nil { model = CreateRequestViewModel(defaultRecipient: session.user?.displayName ?? "") }
        }
    }
}

struct CreateRequestForm: View {
    @Bindable var model: CreateRequestViewModel
    @Environment(AppEnvironment.self) private var environment
    @Environment(RequestsStore.self) private var store
    @Environment(AppRouter.self) private var router
    @FocusState private var amountFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 56

    var body: some View {
        KScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: KSpacing.xl) {
                    VStack(spacing: KSpacing.s) {
                        Text(model.multiple ? (model.batchMode == .sameEach ? "Amount per person" : "Total amount") : "Amount")
                            .font(.kCaption).foregroundStyle(.white.opacity(0.7))
                        HStack(alignment: .firstTextBaseline, spacing: KSpacing.xs) {
                            Text("€").font(.kAmount(.title)).foregroundStyle(.white.opacity(0.7))
                            TextField("", text: $model.amountText, prompt: Text("0,00").foregroundStyle(.white.opacity(0.3)))
                                .font(.system(size: amountSize, weight: .bold, design: .rounded).monospacedDigit())
                                .textFieldStyle(.plain).foregroundStyle(.white).tint(KBrand.mint)
                                .kDecimalKeyboard()
                                .multilineTextAlignment(.center)
                                .fixedSize()
                                .focused($amountFocused)
                                .accessibilityLabel("Amount in euros")
                        }
                        if let hint = model.amountHint {
                            Text(hint).font(.kCaption).foregroundStyle(Color(red: 1, green: 0.62, blue: 0.64))
                        } else {
                            Text("EUR · up to \(RequestLimits.maximumAmount.formatted)").font(.kCaption).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, KSpacing.xl)
                    .background(
                        ZStack(alignment: .topTrailing) {
                            LinearGradient(colors: [KBrand.navyLift, KBrand.navy], startPoint: .topLeading, endPoint: .bottomTrailing)
                            Circle().fill(KBrand.mint.opacity(0.2)).frame(width: 200).blur(radius: 55).offset(x: 60, y: -50)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    )
                    .kAppear(0)

                    KField(title: "What is it for?", footer: "\(model.description.count)/\(RequestLimits.maximumDescriptionLength)") {
                        TextField("Dinner, rent, tickets…", text: $model.description)
                            .onChange(of: model.description) { _, new in
                                if new.count > RequestLimits.maximumDescriptionLength {
                                    model.description = String(new.prefix(RequestLimits.maximumDescriptionLength))
                                }
                            }
                    }

                    KField(title: "Name the payer will see", footer: "This is who the payer believes they are paying. Use your real name or business name.") {
                        TextField("Your name", text: $model.recipientName)
                    }

                    VStack(alignment: .leading, spacing: KSpacing.m) {
                        Toggle("Ask several people at once", isOn: $model.multiple)
                            .font(.kBody).tint(KColor.accent)
                        if model.multiple {
                            Picker("How much", selection: $model.batchMode) {
                                ForEach(CreateRequestViewModel.BatchMode.allCases) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented).labelsHidden()
                            KField(title: "Who? (names separated by commas)", footer: "Each person gets their own link, so you can see who has paid.") {
                                TextField("Dren, Elira, Besa", text: $model.payersText)
                            }
                            if let hint = model.batchHint, !model.payersText.isEmpty {
                                Text(hint).font(.kCaption).foregroundStyle(KColor.danger)
                            } else if let shares = model.batchShares, model.batchHint == nil {
                                KCard {
                                    VStack(spacing: KSpacing.s) {
                                        ForEach(Array(shares.enumerated()), id: \.offset) { _, share in
                                            DetailRow(verbatim: share.label, value: share.amount.formatted)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    KField(title: "Expires") {
                        Picker("Expires", selection: $model.expiryDays) {
                            ForEach(RequestLimits.allowedExpiryDays, id: \.self) { days in
                                (days == 1 ? Text("In 1 day") : Text("In \(days) days")).tag(days)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !model.multiple { ReceiptPicker(jpeg: $model.receipt) }

                    if let message = model.errorMessage { ErrorBanner(message: message) }

                    Button("Create link") {
                        Task { await model.submit(repository: environment.requests, store: store, receipts: environment.receipts) }
                    }
                    .buttonStyle(.kPrimary(loading: model.isSaving))
                    .disabled(!model.canSubmit || model.isSaving)
                }
                .padding(.horizontal, KSpacing.screenMargin)
                .padding(.bottom, KSpacing.xl)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("New request")
        .kInlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { router.showingCreate = false }
            }
        }
        .onAppear { amountFocused = true }
    }
}

import SwiftUI

@Observable
final class RequestDetailViewModel {
    private(set) var request: PaymentRequest?
    private(set) var events: [PaymentEvent] = []
    private(set) var errorMessage: String?
    private(set) var isCancelling = false

    private let id: UUID
    private let repository: any PaymentRequestRepository

    init(id: UUID, repository: any PaymentRequestRepository) {
        self.id = id
        self.repository = repository
    }

    func load() async {
        do {
            async let r = repository.request(id: id)
            async let e = repository.events(requestID: id)
            (request, events) = try await (r, e)
            errorMessage = nil
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-reads status every 2 seconds while the screen is visible until the request reaches a final state.
    /// (Supabase Realtime would replace polling later; the server remains the only source of status.)
    func poll() async {
        await load()
        while !Task.isCancelled {
            if let status = request?.effectiveStatus(), status.isTerminal { break }
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { break }
            await load()
        }
    }

    func recordRefund(store: RequestsStore) async {
        do {
            try await repository.recordRefund(id: id)
            await load()
            await store.refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cancel(store: RequestsStore) async {
        isCancelling = true
        defer { isCancelling = false }
        do {
            try await repository.cancel(id: id)
            await load()
            await store.refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct RequestDetailView: View {
    let requestID: UUID
    @Environment(AppEnvironment.self) private var environment
    @Environment(RequestsStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var model: RequestDetailViewModel?
    @State private var confirmCancel = false
    @State private var confirmRefund = false

    var body: some View {
        KScreen {
            if let model, let request = model.request {
                content(model: model, request: request)
            } else if let message = model?.errorMessage {
                EmptyStateView(symbol: "exclamationmark.triangle", title: "Couldn't load request", verbatimMessage: message)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Request")
        .kInlineNavigationTitle()
        .task(id: requestID) {
            let m = RequestDetailViewModel(id: requestID, repository: environment.requests)
            model = m
            await m.poll()
            await store.refresh()
        }
    }

    private func content(model: RequestDetailViewModel, request: PaymentRequest) -> some View {
        let status = request.effectiveStatus()
        return ScrollView {
            VStack(spacing: KSpacing.xl) {
                VStack(spacing: KSpacing.s) {
                    Text(request.amount.formatted).font(.kAmount(.largeTitle)).foregroundStyle(KColor.textPrimary)
                        .contentTransition(.numericText())
                    StatusBadge(status: status)
                        .kAnimation(.easeInOut, value: status)
                    if !request.description.isEmpty {
                        Text(request.description).font(.kBody).foregroundStyle(KColor.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, KSpacing.l)

                if let path = request.receiptPath {
                    HStack(spacing: KSpacing.m) {
                        ReceiptThumbnail(path: path, size: 56)
                        Text("Photo you attached. The payer can open it from the link.").font(.kCallout).foregroundStyle(KColor.textSecondary)
                    }
                }

                if status == .succeeded {
                    Label(request.paidAt.map { loc("Payment confirmed by the provider · \($0.kFormatted(date: .abbreviated, time: .shortened))") }
                          ?? loc("Payment confirmed by the provider"),
                          systemImage: "checkmark.seal.fill")
                        .font(.kCallout).foregroundStyle(KColor.success)
                        .padding(KSpacing.m).frame(maxWidth: .infinity)
                        .background(KColor.successSoft, in: RoundedRectangle(cornerRadius: KRadius.control, style: .continuous))
                }

                KCard {
                    VStack(spacing: KSpacing.m) {
                        DetailRow(label: "Reference", value: request.reference)
                        if let label = request.payerLabel { DetailRow(label: "Requested from", value: label) }
                        DetailRow(label: "Shown to payer as", value: request.recipientName)
                        DetailRow(label: "Created", value: request.createdAt.kFormatted(date: .abbreviated, time: .shortened))
                        DetailRow(label: "Expires", value: request.expiresAt.kFormatted(date: .abbreviated, time: .shortened))
                    }
                }

                if status.acceptsPaymentAttempt {
                    VStack(spacing: KSpacing.m) {
                        NavigationLink {
                            ShareRequestView(request: request)
                        } label: {
                            Label("Share link", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.kPrimary)

                        Button {
                            router.checkout = .init(token: request.publicToken)
                        } label: {
                            Label("Open as payer (demo)", systemImage: "person.2")
                        }
                        .buttonStyle(.kSecondary)

                        // A gentle nudge the requester sends themselves; Kërko never messages the payer on its own.
                        ShareLink(item: environment.links.link(forToken: request.publicToken),
                                  subject: Text("Payment reminder"),
                                  message: Text(reminderText(for: request))) {
                            Label("Send a reminder", systemImage: "bell")
                        }
                        .buttonStyle(.kSecondary)
                    }
                }

                if let batch = request.batchID {
                    NavigationLink {
                        BatchDetailView(batchID: batch)
                    } label: {
                        Label("See everyone in this group request", systemImage: "person.3")
                    }
                    .buttonStyle(.kSecondary)
                }

                if status == .succeeded {
                    Button { confirmRefund = true } label: { Label("Record a refund", systemImage: "arrow.uturn.backward") }
                        .buttonStyle(.kSecondary)
                        .confirmationDialog("Did you return this money?", isPresented: $confirmRefund, titleVisibility: .visible) {
                            Button("Record refund") { Task { await model.recordRefund(store: store) } }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Only record a refund if you already sent the money back yourself, outside Kërko. This updates the record; it does not send money or check with a bank.")
                        }
                }

                timeline(model.events)

                if let message = model.errorMessage { ErrorBanner(message: message) }

                if request.status.canTransition(to: .cancelled) && status != .expired {
                    Button(role: .destructive) { confirmCancel = true } label: {
                        Text("Cancel request")
                    }
                    .buttonStyle(.kDestructive)
                    .disabled(model.isCancelling)
                    .confirmationDialog("Cancel this request?", isPresented: $confirmCancel, titleVisibility: .visible) {
                        Button("Cancel request", role: .destructive) { Task { await model.cancel(store: store) } }
                        Button("Keep it", role: .cancel) {}
                    } message: {
                        Text("The link will stop working. A payment already in progress at a bank can't be cancelled.")
                    }
                }
            }
            .padding(.horizontal, KSpacing.screenMargin)
            .padding(.bottom, KSpacing.xl)
            .kAnimation(.easeInOut, value: status)
        }
    }

    private func reminderText(for request: PaymentRequest) -> String {
        let greeting = request.payerLabel.map { loc("Hi \($0), a friendly reminder.") + " " } ?? loc("A friendly reminder.") + " "
        let what = request.description.isEmpty
            ? loc("\(request.amount.formatted) to \(request.recipientName) is still open on Kërko:")
            : loc("\(request.amount.formatted) to \(request.recipientName) for \(request.description) is still open on Kërko:")
        return greeting + what
    }

    private func timeline(_ events: [PaymentEvent]) -> some View {
        VStack(alignment: .leading, spacing: KSpacing.s) {
            Text("Activity").font(.kHeadline).foregroundStyle(KColor.textPrimary)
            KCard {
                VStack(alignment: .leading, spacing: KSpacing.l) {
                    ForEach(events.filter { $0.type != .checkoutViewed }) { event in
                        HStack(alignment: .top, spacing: KSpacing.m) {
                            Circle().fill(color(for: event)).frame(width: 8, height: 8).padding(.top, 6)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: event.localizedText).font(.kCallout).foregroundStyle(KColor.textPrimary)
                                Text(verbatim: "\(event.sourceTitle) · \(event.createdAt.kFormatted(date: .omitted, time: .standard))")
                                    .font(.kCaption).foregroundStyle(KColor.textSecondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func color(for event: PaymentEvent) -> Color {
        switch event.type {
        case .providerEventRejected: KColor.danger
        case .statusChanged: event.toStatus?.tint ?? KColor.accent
        default: KColor.separator
        }
    }
}

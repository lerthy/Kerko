import SwiftUI

/// Public payer checkout: summary → bank selection → (mock) bank authorization → verified result.
/// Presented full-screen from a deep link or the "Pay a link" entry. Requires no account.
struct CheckoutFlowView: View {
    let token: String
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppRouter.self) private var router
    @State private var model: CheckoutViewModel?
    @State private var showingReport = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingBlock = false

    var body: some View {
        NavigationStack {
            KScreen {
                if let model {
                    stepView(model)
                        .kTransition(.opacity.combined(with: .move(edge: .trailing)), reduceMotion: reduceMotion)
                        .kAnimation(.easeInOut(duration: 0.25), value: model.step)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Payment")
            .kInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { router.checkout = nil }
                }
                if model?.step == .summary {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button { showingReport = true } label: { Label("Report this request", systemImage: "flag") }
                            Button(role: .destructive) { showingBlock = true } label: { Label("Block this requester", systemImage: "hand.raised") }
                        } label: { Label("More", systemImage: "ellipsis.circle") }
                    }
                }
            }
            .confirmationDialog("Why are you reporting this?", isPresented: $showingReport, titleVisibility: .visible) {
                ForEach(ReportReason.allCases) { reason in
                    Button(reason.title) { Task { await model?.report(reason) } }
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Block this requester?", isPresented: $showingBlock, titleVisibility: .visible) {
                Button("Block", role: .destructive) { model?.blockRequester() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You won't be able to pay requests from them on this device. You can unblock them in Profile.")
            }
            .alert(model?.notice ?? "", isPresented: Binding(get: { model?.notice != nil }, set: { if !$0 { model?.notice = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
        .task {
            let m = CheckoutViewModel(token: token, repository: environment.checkout, safety: environment.safety)
            model = m
            await m.load()
        }
    }

    @ViewBuilder private func stepView(_ model: CheckoutViewModel) -> some View {
        switch model.step {
        case .loading:
            ProgressView("Loading request…")
        case .loadFailed(let message):
            VStack(spacing: KSpacing.l) {
                EmptyStateView(symbol: "wifi.exclamationmark", title: "Couldn't load", verbatimMessage: message)
                Button("Try again") { Task { await model.load() } }.buttonStyle(.kSecondary).padding(.horizontal, KSpacing.screenMargin)
            }
        case .unavailable(let message):
            CheckoutUnavailableView(message: message) { router.checkout = nil }
        case .summary:
            if let checkout = model.checkout { CheckoutSummaryView(checkout: checkout) { model.continueToBanks() } }
        case .banks:
            BankSelectionView(model: model)
        case .authorizing:
            if let bank = model.selectedBank, let checkout = model.checkout {
                MockBankAuthorizationView(bank: bank, checkout: checkout, model: model)
            }
        case .verifying:
            VerifyingView(model: model)
        case .succeeded:
            if let checkout = model.checkout { PaymentSuccessView(checkout: checkout, bank: model.selectedBank) { router.checkout = nil } }
        case .failed:
            PaymentFailureView(checkout: model.checkout, retry: { model.retryAfterFailure() }, close: { router.checkout = nil })
        }
    }
}

// MARK: - Summary

struct CheckoutSummaryView: View {
    let checkout: PublicCheckout
    let onContinue: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: KSpacing.xl) {
                VStack(spacing: KSpacing.s) {
                    Text("\(checkout.recipientName) is requesting").font(.kCallout).foregroundStyle(KColor.textSecondary)
                    Text(checkout.amount.formatted).font(.kAmount(.largeTitle)).foregroundStyle(KColor.textPrimary)
                    if !checkout.description.isEmpty {
                        Text(checkout.description).font(.kBody).foregroundStyle(KColor.textPrimary).multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, KSpacing.xl)

                KCard {
                    VStack(spacing: KSpacing.m) {
                        DetailRow(label: "Paying", value: checkout.recipientName)
                        DetailRow(label: "Reference", value: checkout.reference)
                        DetailRow(label: "Valid until", value: checkout.expiresAt.kFormatted(date: .abbreviated, time: .shortened))
                    }
                }

                SimulationBanner(text: "SIMULATION — this demo never contacts a real bank and no money moves.")

                Text("You'll approve the payment in your own bank. Kërko never asks for your bank password, PIN or codes. Only pay people you know.")
                    .font(.kCaption).foregroundStyle(KColor.textSecondary)

                Button("Choose your bank", action: onContinue).buttonStyle(.kPrimary)
            }
            .padding(.horizontal, KSpacing.screenMargin)
            .padding(.bottom, KSpacing.xl)
        }
    }
}

// MARK: - Bank selection

struct BankSelectionView: View {
    @Bindable var model: CheckoutViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KSpacing.l) {
                Text("Choose your bank").font(.kLargeTitle).foregroundStyle(KColor.textPrimary)
                Text("These are simulated banks for the demo. Coverage of real banks depends on a licensed provider and is not yet available.")
                    .font(.kCallout).foregroundStyle(KColor.textSecondary)

                if let message = model.errorMessage { ErrorBanner(message: message) }

                KCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(model.banks.enumerated()), id: \.element.id) { index, bank in
                            Button { Task { await model.select(bank: bank) } } label: {
                                HStack(spacing: KSpacing.m) {
                                    Image(systemName: "building.columns").frame(width: 36, height: 36)
                                        .background(KColor.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .foregroundStyle(KColor.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(bank.name).font(.kHeadline).foregroundStyle(KColor.textPrimary)
                                        if bank.isSimulation { Text("Simulation").font(.kCaption).foregroundStyle(KColor.warning) }
                                    }
                                    Spacer()
                                    if model.isWorking && model.selectedBank == bank { ProgressView() } else {
                                        Image(systemName: "chevron.right").foregroundStyle(KColor.textSecondary)
                                    }
                                }
                                .padding(KSpacing.l)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(model.isWorking)
                            .accessibilityLabel("\(bank.name), simulation")
                            if index < model.banks.count - 1 { Divider().overlay(KColor.separator) }
                        }
                    }
                }
            }
            .padding(.horizontal, KSpacing.screenMargin)
            .padding(.bottom, KSpacing.xl)
        }
    }
}

// MARK: - Mock bank

/// A clearly labelled fake bank screen. It has **no** credential fields: approving or declining only tells the
/// mock provider what the payer chose, and the provider then notifies the backend with a signed message.
struct MockBankAuthorizationView: View {
    let bank: Bank
    let checkout: PublicCheckout
    @Bindable var model: CheckoutViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: KSpacing.xl) {
                SimulationBanner(text: "SIMULATED BANK — no real bank, no real money. Don't enter real credentials anywhere.")

                VStack(spacing: KSpacing.s) {
                    Image(systemName: "building.columns.fill").font(.system(size: 30)).foregroundStyle(KColor.accent)
                        .accessibilityHidden(true)
                    Text(bank.name).font(.kTitle).foregroundStyle(KColor.textPrimary)
                    Text("Payment authorization").font(.kCallout).foregroundStyle(KColor.textSecondary)
                }
                .padding(.top, KSpacing.l)

                KCard {
                    VStack(spacing: KSpacing.m) {
                        DetailRow(label: "Pay to", value: checkout.recipientName)
                        DetailRow(label: "Amount", value: checkout.amount.formatted)
                        DetailRow(label: "Reference", value: checkout.reference)
                    }
                }

                Text("In a real payment you would approve with your bank's own app or login. This demo only asks which result to simulate.")
                    .font(.kCaption).foregroundStyle(KColor.textSecondary)

                if let message = model.errorMessage { ErrorBanner(message: message) }

                VStack(spacing: KSpacing.m) {
                    Button("Approve payment (simulated)") { Task { await model.submitMockDecision(.approve) } }
                        .buttonStyle(.kPrimary(loading: model.isWorking))
                    Button("Decline (simulated)") { Task { await model.submitMockDecision(.decline) } }
                        .buttonStyle(.kDestructive)
                    Button("Choose a different bank") { model.cancelAuthorization() }
                        .font(.kCallout.weight(.semibold))
                }
                .disabled(model.isWorking)
            }
            .padding(.horizontal, KSpacing.screenMargin)
            .padding(.bottom, KSpacing.xl)
        }
    }
}

// MARK: - Results

struct VerifyingView: View {
    @Bindable var model: CheckoutViewModel

    var body: some View {
        VStack(spacing: KSpacing.l) {
            if model.stillConfirming {
                EmptyStateView(symbol: "clock", title: "Still confirming",
                               message: "The bank hasn't given a final answer yet. Your request will update automatically once it's confirmed. You can safely check again.")
                Button("Check again") { Task { await model.confirmWithServer() } }
                    .buttonStyle(.kSecondary).padding(.horizontal, KSpacing.screenMargin)
            } else {
                ProgressView().controlSize(.large)
                Text("Confirming with the payment provider…").font(.kBody).foregroundStyle(KColor.textSecondary)
            }
        }
    }
}

struct PaymentSuccessView: View {
    let checkout: PublicCheckout
    let bank: Bank?
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrated = false

    var body: some View {
        VStack(spacing: KSpacing.xl) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72)).foregroundStyle(KColor.success)
                .symbolEffect(.bounce, value: celebrated)       // iOS 17+; skipped when Reduce Motion is on
                .onAppear { if !reduceMotion { celebrated = true } }
                .accessibilityHidden(true)
            VStack(spacing: KSpacing.s) {
                Text("Payment confirmed").font(.kLargeTitle).foregroundStyle(KColor.textPrimary)
                Text(checkout.reference).font(.system(.footnote, design: .monospaced)).foregroundStyle(KColor.textSecondary)
            }
            KCard {
                VStack(spacing: KSpacing.m) {
                    DetailRow(label: "Amount", value: checkout.amount.formatted)
                    DetailRow(label: "To", value: checkout.recipientName)
                    if let bank { DetailRow(label: "Bank", value: bank.name) }
                    DetailRow(label: "Status", value: loc("Confirmed by provider"))
                }
            }
            SimulationBanner(text: "SIMULATION — this was a demonstration. No real transfer took place.")
            Spacer()
            Button("Done", action: done).buttonStyle(.kPrimary)
        }
        .padding(KSpacing.screenMargin)
        .accessibilityElement(children: .contain)
    }
}

struct PaymentFailureView: View {
    let checkout: PublicCheckout?
    let retry: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: KSpacing.xl) {
            Spacer()
            Image(systemName: "xmark.circle.fill").font(.system(size: 72)).foregroundStyle(KColor.danger)
                .accessibilityHidden(true)
            VStack(spacing: KSpacing.s) {
                Text("Payment not completed").font(.kLargeTitle).foregroundStyle(KColor.textPrimary).multilineTextAlignment(.center)
                Text("The bank declined or the payment couldn't be completed. You were not charged. You can try again with another bank.")
                    .font(.kBody).foregroundStyle(KColor.textSecondary).multilineTextAlignment(.center)
            }
            SimulationBanner(text: "SIMULATION — no real payment was attempted.")
            Spacer()
            VStack(spacing: KSpacing.m) {
                Button("Try again", action: retry).buttonStyle(.kPrimary)
                Button("Close", action: close).buttonStyle(.kSecondary)
            }
        }
        .padding(KSpacing.screenMargin)
    }
}

struct CheckoutUnavailableView: View {
    let message: String
    let close: () -> Void

    var body: some View {
        VStack(spacing: KSpacing.xl) {
            Spacer()
            EmptyStateView(symbol: "link.badge.plus", title: "Can't pay this request", verbatimMessage: message)
            Spacer()
            Button("Close", action: close).buttonStyle(.kSecondary)
        }
        .padding(KSpacing.screenMargin)
    }
}

// MARK: - Entering a link by hand

struct PayLinkEntryView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppRouter.self) private var router
    @Environment(SessionStore.self) private var session
    @State private var text = ""
    @State private var error: String?
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            KScreen {
                VStack(alignment: .leading, spacing: KSpacing.l) {
                    Text("Paste the payment link you received.").font(.kBody).foregroundStyle(KColor.textSecondary)
                    KField(title: "Payment link") {
                        TextField("https://…/r/…", text: $text)
                            .kNoAutocapitalization()
                            .submitLabel(.go)
                            .onSubmit(open)
                    }
                    if let error { ErrorBanner(message: error) }
                    HStack(spacing: KSpacing.m) {
                        #if os(iOS)
                        Button { scanning = true } label: { Label("Scan", systemImage: "qrcode.viewfinder") }.buttonStyle(.kSecondary)
                        #endif
                        Button("Paste") { text = Pasteboard.string() ?? text }.buttonStyle(.kSecondary)
                        Button("Continue", action: open).buttonStyle(.kPrimary).disabled(text.isEmpty)
                    }
                    Spacer()
                }
                .padding(KSpacing.screenMargin)
            }
            .navigationTitle("Pay a link")
            .kInlineNavigationTitle()
            #if os(iOS)
            .fullScreenCover(isPresented: $scanning) {
                QRScanSheet { code in
                    scanning = false
                    text = code
                    open()   // validates the QR contents before anything happens
                }
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { router.showingPayLinkEntry = false } }
            }
        }
    }

    private func open() {
        if case .invite(let invite)? = environment.links.target(from: text), SecureToken.isWellFormed(invite), session.user != nil {
            router.showingPayLinkEntry = false
            router.joinToken = invite
            return
        }
        guard let token = environment.links.token(from: text) else {
            error = loc("That QR code or link isn't a Kërko payment request.")
            return
        }
        router.showingPayLinkEntry = false
        // Present after the sheet has dismissed.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            router.checkout = .init(token: token)
        }
    }
}

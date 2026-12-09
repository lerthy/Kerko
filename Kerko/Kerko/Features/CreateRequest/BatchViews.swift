import SwiftUI

/// Shown after asking several people at once: one link, QR and share button per person.
struct BatchShareView: View {
    let requests: [PaymentRequest]
    var isJustCreated = false

    @Environment(AppEnvironment.self) private var environment
    @Environment(AppRouter.self) private var router

    private var total: Money { Money(minorUnits: requests.reduce(0) { $0 + $1.amount.minorUnits }) }

    var body: some View {
        KScreen {
            ScrollView {
                VStack(spacing: KSpacing.xl) {
                    VStack(spacing: KSpacing.s) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 40)).foregroundStyle(KColor.success).accessibilityHidden(true)
                        Text("\(requests.count) requests created").font(.kTitle).foregroundStyle(KColor.textPrimary)
                        Text("Total \(total.formatted)").font(.kCallout).foregroundStyle(KColor.textSecondary)
                    }
                    .padding(.top, KSpacing.l)

                    Text("Send each person their own link. You can see who has paid on the request's page.")
                        .font(.kCallout).foregroundStyle(KColor.textSecondary)

                    KCard(padding: KSpacing.m) {
                        VStack(spacing: 0) {
                            ForEach(Array(requests.enumerated()), id: \.element.id) { index, request in
                                BatchPersonRow(request: request)
                                if index < requests.count - 1 { Divider().overlay(KColor.separator) }
                            }
                        }
                    }
                }
                .padding(.horizontal, KSpacing.screenMargin)
                .padding(.bottom, KSpacing.xl)
            }
        }
        .navigationTitle("Share")
        .kInlineNavigationTitle()
        .toolbar {
            if isJustCreated {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { router.showingCreate = false } }
            }
        }
    }
}

private struct BatchPersonRow: View {
    let request: PaymentRequest
    @Environment(AppEnvironment.self) private var environment

    private var url: URL { environment.links.link(forToken: request.publicToken) }

    var body: some View {
        HStack(spacing: KSpacing.m) {
            Avatar(name: request.payerLabel ?? "?", size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: request.payerLabel ?? "").font(.kHeadline).foregroundStyle(KColor.textPrimary).lineLimit(1)
                Text(request.amount.formatted).font(.kCallout).foregroundStyle(KColor.textSecondary)
            }
            Spacer()
            ShareLink(item: url, subject: Text("Payment request"),
                      message: Text(request.description.isEmpty
                                    ? "Please pay \(request.amount.formatted) to \(request.recipientName) via Kërko:"
                                    : "Please pay \(request.amount.formatted) to \(request.recipientName) for \(request.description) via Kërko:")) {
                Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text(verbatim: loc("Share link") + " · " + (request.payerLabel ?? "")))
            NavigationLink { ShareRequestView(request: request) } label: {
                Image(systemName: "qrcode").frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text(verbatim: loc("Show QR code") + " · " + (request.payerLabel ?? "")))
        }
        .padding(.vertical, KSpacing.xs)
    }
}

/// Everyone asked in one go, with who has paid and how much has come in.
struct BatchDetailView: View {
    let batchID: UUID
    @Environment(RequestsStore.self) private var store

    private var requests: [PaymentRequest] {
        store.items.filter { $0.batchID == batchID }.sorted { ($0.payerLabel ?? "") < ($1.payerLabel ?? "") }
    }

    var body: some View {
        let list = requests
        let paid = list.filter { $0.status == .succeeded || $0.status == .refunded }
        let collected = Money(minorUnits: list.filter { $0.status == .succeeded }.reduce(0) { $0 + $1.amount.minorUnits })
        let asked = Money(minorUnits: list.reduce(0) { $0 + $1.amount.minorUnits })
        KScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: KSpacing.l) {
                    KCard {
                        VStack(alignment: .leading, spacing: KSpacing.s) {
                            Text("\(paid.count) of \(list.count) paid").font(.kTitle).foregroundStyle(KColor.textPrimary)
                            Text("\(collected.formatted) of \(asked.formatted) collected").font(.kCallout).foregroundStyle(KColor.textSecondary)
                            ProgressView(value: Double(collected.minorUnits), total: Double(max(1, asked.minorUnits)))
                                .tint(KColor.success)
                                .accessibilityHidden(true)
                        }
                    }
                    KCard(padding: KSpacing.m) {
                        VStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { index, request in
                                NavigationLink(value: request.id) {
                                    HStack(spacing: KSpacing.m) {
                                        Avatar(name: request.payerLabel ?? "?", size: 40)
                                        Text(verbatim: request.payerLabel ?? "").font(.kHeadline).foregroundStyle(KColor.textPrimary)
                                        Spacer()
                                        Text(request.amount.formatted).font(.kAmount(.callout)).foregroundStyle(KColor.textPrimary)
                                        StatusBadge(status: request.effectiveStatus())
                                    }
                                    .padding(.vertical, KSpacing.xs)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if index < list.count - 1 { Divider().overlay(KColor.separator) }
                            }
                        }
                    }
                }
                .padding(KSpacing.screenMargin)
            }
        }
        .navigationTitle("Group request")
        .kInlineNavigationTitle()
    }
}

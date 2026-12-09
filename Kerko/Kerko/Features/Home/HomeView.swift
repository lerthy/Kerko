import SwiftUI

struct HomeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(RequestsStore.self) private var requests
    @Environment(GroupsStore.self) private var groups
    @Environment(AppRouter.self) private var router

    var body: some View {
        NavigationStack {
            KScreen {
                ScrollView {
                    VStack(alignment: .leading, spacing: KSpacing.xl) {
                        header
                        newRequestCard
                        summary
                        sharedExpenses
                        recentSection
                    }
                    .padding(.horizontal, KSpacing.screenMargin)
                    .padding(.vertical, KSpacing.l)
                }
                .refreshable { await requests.refresh() }
            }
            .navigationTitle("Kërko")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { router.showingPayLinkEntry = true } label: {
                        Label("Pay a link", systemImage: "link.badge.plus")
                    }
                }
            }
            .navigationDestination(for: UUID.self) { RequestDetailView(requestID: $0) }
            .task { await requests.refresh(); await groups.refresh() }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: KSpacing.xs) {
                Text("Hello, \(firstName)").font(.kLargeTitle).foregroundStyle(KColor.textPrimary)
                Text("Who owes you money today?").font(.kBody).foregroundStyle(KColor.textSecondary)
            }
            Spacer()
            Avatar(name: session.user?.displayName ?? "", size: 44)
        }
    }

    private var firstName: String {
        session.user?.displayName.split(separator: " ").first.map(String.init) ?? loc("there")
    }

    /// The single primary action of the app.
    private var newRequestCard: some View {
        Button { router.showingCreate = true } label: {
            HStack(spacing: KSpacing.m) {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.18), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("New payment request").font(.kHeadline)
                    Text("Create a link and share it in seconds").font(.kCallout).opacity(0.85)
                }
                Spacer()
                Image(systemName: "arrow.right").font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(KColor.textOnAccent)
            .padding(KSpacing.l)
            .frame(maxWidth: .infinity)
            .background(KColor.accent, in: RoundedRectangle(cornerRadius: KRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the form to create a payment request")
    }

    private var summary: some View {
        HStack(spacing: KSpacing.m) {
            stat(title: "Outstanding", symbol: "clock", value: requests.outstandingTotal.formatted, caption: "\(requests.outstanding.count) open")
            stat(title: "Paid today", symbol: "checkmark.circle", value: requests.paidToday().formatted, caption: "Verified")
        }
    }

    private func stat(title: LocalizedStringKey, symbol: String, value: String, caption: LocalizedStringKey) -> some View {
        KCard {
            VStack(alignment: .leading, spacing: KSpacing.xs) {
                Label(title, systemImage: symbol)
                    .font(.kCaption).foregroundStyle(KColor.textSecondary)
                Text(value).font(.kAmount(.title2)).foregroundStyle(KColor.textPrimary).minimumScaleFactor(0.7).lineLimit(1)
                Text(caption).font(.kCaption).foregroundStyle(KColor.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Who owes me / what I owe across groups, with a way in.
    private var sharedExpenses: some View {
        Button { router.selectedTab = .groups } label: {
            KCard {
                VStack(alignment: .leading, spacing: KSpacing.m) {
                    HStack {
                        Label("Shared expenses", systemImage: "person.3").font(.kHeadline).foregroundStyle(KColor.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(KColor.textSecondary)
                    }
                    if groups.summaries.filter({ !$0.group.isArchived }).isEmpty {
                        Text("Split a trip, dinner or flat with friends.").font(.kCallout).foregroundStyle(KColor.textSecondary)
                    } else {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("You're owed").font(.kCaption).foregroundStyle(KColor.textSecondary)
                                Text(groups.owedToMe.formatted).font(.kAmount(.title3)).foregroundStyle(groups.owedToMe.minorUnits > 0 ? KColor.success : KColor.textPrimary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("You owe").font(.kCaption).foregroundStyle(KColor.textSecondary)
                                Text(groups.iOwe.formatted).font(.kAmount(.title3)).foregroundStyle(groups.iOwe.minorUnits > 0 ? KColor.danger : KColor.textPrimary)
                            }
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens your groups")
    }

    @ViewBuilder private var recentSection: some View {
        VStack(alignment: .leading, spacing: KSpacing.s) {
            Text("Recent").font(.kHeadline).foregroundStyle(KColor.textPrimary)
            if let message = requests.errorMessage, requests.items.isEmpty {
                ErrorBanner(message: message)
            } else if !requests.hasLoaded {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, KSpacing.xl)
            } else if requests.items.isEmpty {
                KCard {
                    EmptyStateView(symbol: "tray", title: "No requests yet",
                                   message: "Your first request takes about ten seconds.")
                }
            } else {
                KCard(padding: KSpacing.m) {
                    VStack(spacing: 0) {
                        ForEach(Array(requests.recent.enumerated()), id: \.element.id) { index, request in
                            NavigationLink(value: request.id) { RequestRow(request: request) }
                                .buttonStyle(.plain)
                            if index < requests.recent.count - 1 { Divider().overlay(KColor.separator) }
                        }
                    }
                }
            }
        }
    }
}

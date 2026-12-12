import SwiftUI

struct HomeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(RequestsStore.self) private var requests
    @Environment(GroupsStore.self) private var groups
    @Environment(AppRouter.self) private var router

    var body: some View {
        NavigationStack {
            KScreen {
                KHeroStrip()
                // The navy header stays put; only the list below it scrolls.
                VStack(alignment: .leading, spacing: 0) {
                    hero.kAppear(0)
                    ScrollView {
                        VStack(alignment: .leading, spacing: KSpacing.xl) {
                            paidToday.kAppear(1)
                            sharedExpenses.kAppear(2)
                            recentSection.kAppear(3)
                        }
                        .padding(.horizontal, KSpacing.screenMargin)
                        .padding(.vertical, KSpacing.xl)
                    }
                    .refreshable { await requests.refresh() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { RequestDetailView(requestID: $0) }
            .task { await requests.refresh(); await groups.refresh() }
        }
    }

    private var firstName: String {
        session.user?.displayName.split(separator: " ").first.map(String.init) ?? loc("there")
    }

    private let navy = Color(red: 0x0B / 255, green: 0x22 / 255, blue: 0x33 / 255)
    private let navyLift = Color(red: 0x14 / 255, green: 0x3E / 255, blue: 0x58 / 255)
    private let mint = Color(red: 0x5C / 255, green: 0xD6 / 255, blue: 0xB8 / 255)

    /// Dark brand header: greeting, what is outstanding right now, and the two things you do most.
    private var hero: some View {
        VStack(alignment: .leading, spacing: KSpacing.l) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hello, \(firstName)").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Text("Who owes you money today?").font(.kCallout).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Text(verbatim: initials).font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(navy)
                    .frame(width: 44, height: 44).background(mint, in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Label("Outstanding", systemImage: "clock").font(.kCaption).foregroundStyle(.white.opacity(0.7))
                Text(requests.outstandingTotal.formatted).font(.kAmount(.largeTitle)).foregroundStyle(.white).minimumScaleFactor(0.6).lineLimit(1)
                    .contentTransition(.numericText()).animation(.snappy, value: requests.outstandingTotal.minorUnits)
                Text("\(requests.outstanding.count) open").font(.kCaption).foregroundStyle(mint)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: KSpacing.m) {
                Button { router.showingCreate = true } label: {
                    Label("New request", systemImage: "plus").font(.system(.headline, design: .rounded, weight: .semibold))
                        .foregroundStyle(navy).frame(maxWidth: .infinity, minHeight: 52).background(.white, in: Capsule())
                }
                .accessibilityHint("Opens the form to create a payment request")
                Button { router.showingPayLinkEntry = true } label: {
                    Label("Pay a link", systemImage: "link").font(.system(.headline, design: .rounded, weight: .semibold))
                        .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 52).background(.white.opacity(0.14), in: Capsule())
                }
            }
        }
        .padding(.horizontal, KSpacing.screenMargin)
        .padding(.top, KSpacing.m).padding(.bottom, KSpacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [navyLift, navy], startPoint: .top, endPoint: .bottom)
            }
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32, style: .continuous))
            .ignoresSafeArea(edges: .top)
        )
    }

    private var initials: String {
        let parts = (session.user?.displayName ?? "").split(separator: " ").prefix(2)
        return parts.compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    private var paidToday: some View {
        KCard {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Paid today", systemImage: "checkmark.circle").font(.kCaption).foregroundStyle(KColor.textSecondary)
                    Text(requests.paidToday().formatted).font(.kAmount(.title)).foregroundStyle(KColor.success).minimumScaleFactor(0.7).lineLimit(1)
                }
                Spacer()
                Text("Verified").font(.kCaption.weight(.semibold)).foregroundStyle(KColor.success)
                    .padding(.horizontal, 10).padding(.vertical, 4).background(KColor.successSoft, in: Capsule())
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

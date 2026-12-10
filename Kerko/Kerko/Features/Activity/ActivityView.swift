import SwiftUI

/// One feed for everything that happened: payment requests and group activity, with search and filters.
struct ActivityView: View {
    @Environment(RequestsStore.self) private var requests
    @Environment(GroupsStore.self) private var groups
    @Environment(AppRouter.self) private var router
    @State private var kind: Kind = .all
    @State private var status: StatusFilter = .any
    @State private var range: Range = .anyTime
    @State private var search = ""

    enum Kind: String, CaseIterable, Identifiable {
        case all, requests, groups
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .all: "All"
            case .requests: "Requests"
            case .groups: "Groups"
            }
        }
    }

    enum StatusFilter: String, CaseIterable, Identifiable {
        case any, open, paid, closed
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .any: "Any status"
            case .open: "Open"
            case .paid: "Paid"
            case .closed: "Closed"
            }
        }
        func includes(_ s: PaymentStatus) -> Bool {
            switch self {
            case .any: true
            case .open: [.created, .awaitingPayer, .pending].contains(s)
            case .paid: s == .succeeded || s == .refunded
            case .closed: [.failed, .cancelled, .expired].contains(s)
            }
        }
    }

    enum Range: String, CaseIterable, Identifiable {
        case anyTime, week, month
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .anyTime: "Any time"
            case .week: "Last 7 days"
            case .month: "Last 30 days"
            }
        }
        var cutoff: Date? {
            switch self {
            case .anyTime: nil
            case .week: Calendar.current.date(byAdding: .day, value: -7, to: .now)
            case .month: Calendar.current.date(byAdding: .day, value: -30, to: .now)
            }
        }
    }

    private enum Entry: Identifiable {
        case request(PaymentRequest)
        case group(GroupActivityItem)
        var id: String {
            switch self {
            case .request(let r): "r-\(r.id)"
            case .group(let g): "g-\(g.id)"
            }
        }
        var date: Date {
            switch self {
            case .request(let r): r.createdAt
            case .group(let g): g.event.createdAt
            }
        }
    }

    private var entries: [Entry] {
        var list: [Entry] = []
        if kind != .groups {
            list += requests.items
                .filter { status.includes($0.effectiveStatus()) }
                .filter { search.isEmpty || [$0.description, $0.reference, $0.recipientName].contains { $0.matchesSearch(search) } }
                .map(Entry.request)
        }
        if kind != .requests && status == .any {
            list += groups.activity
                .filter { search.isEmpty || $0.event.localizedText.matchesSearch(search) || $0.groupName.matchesSearch(search) }
                .map(Entry.group)
        }
        if let cutoff = range.cutoff { list = list.filter { $0.date >= cutoff } }
        return list.sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            KScreen {
                KHeroStrip()
                VStack(spacing: 0) {
                    KHero {
                        VStack(alignment: .leading, spacing: KSpacing.l) {
                            Text("Activity").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(.white)
                            HStack(spacing: KSpacing.s) {
                                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.7))
                                TextField("", text: $search, prompt: Text("Search requests and groups").foregroundStyle(.white.opacity(0.5)))
                                    .foregroundStyle(.white).tint(KBrand.mint).submitLabel(.search)
                            }
                            .padding(.horizontal, KSpacing.l).frame(minHeight: 48)
                            .background(.white.opacity(0.14), in: Capsule())
                        }
                    }
                    VStack(spacing: KSpacing.s) {
                        Picker("Show", selection: $kind) { ForEach(Kind.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                        HStack {
                            Menu {
                                Picker("Status", selection: $status) { ForEach(StatusFilter.allCases) { Text($0.title).tag($0) } }
                            } label: { filterLabel(status.title, active: status != .any) }
                            Menu {
                                Picker("Date", selection: $range) { ForEach(Range.allCases) { Text($0.title).tag($0) } }
                            } label: { filterLabel(range.title, active: range != .anyTime) }
                            Spacer()
                        }
                    }
                    .padding(.horizontal, KSpacing.screenMargin).padding(.vertical, KSpacing.m)

                    if !requests.hasLoaded && !groups.hasLoaded {
                        Spacer(); ProgressView(); Spacer()
                    } else if entries.isEmpty {
                        Spacer()
                        EmptyStateView(symbol: "clock.arrow.circlepath",
                                       title: search.isEmpty && status == .any && range == .anyTime ? "Nothing yet" : "Nothing matches",
                                       message: search.isEmpty && status == .any && range == .anyTime
                                       ? "Payment requests and group activity will show up here."
                                       : "Try a different search or clear the filters.")
                        Spacer()
                    } else {
                        List(entries) { entry in
                            row(entry).listRowBackground(KColor.surface)
                        }
                        .scrollContentBackground(.hidden)
                        .refreshable { await requests.refresh(); await groups.refresh() }
                    }
                }
            }
            .kHeroBar()
            .navigationDestination(for: UUID.self) { RequestDetailView(requestID: $0) }
            .task { await requests.refresh(); await groups.refresh() }
        }
    }

    private func filterLabel(_ text: LocalizedStringKey, active: Bool) -> some View {
        Label(text, systemImage: "chevron.down")
            .labelStyle(.titleAndIcon)
            .font(.kCaption)
            .padding(.horizontal, KSpacing.m).frame(minHeight: 32)
            .foregroundStyle(active ? KColor.textOnAccent : KColor.textPrimary)
            .background(active ? KColor.accent : KColor.surface, in: Capsule())
            .overlay(Capsule().stroke(KColor.separator, lineWidth: active ? 0 : 1))
            .frame(minHeight: 44)          // 44 pt minimum touch target (Apple HIG / WCAG 2.5.5)
            .contentShape(Rectangle())
    }

    @ViewBuilder private func row(_ entry: Entry) -> some View {
        switch entry {
        case .request(let request):
            NavigationLink(value: request.id) { RequestRow(request: request) }
        case .group(let item):
            Button {
                router.selectedTab = .groups
                router.openGroupID = item.event.groupID
            } label: {
                HStack(spacing: KSpacing.m) {
                    Image(systemName: icon(item.event.type)).foregroundStyle(KColor.accent)
                        .frame(width: 40, height: 40).background(KColor.accentSoft, in: Circle()).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.event.localizedText).font(.kHeadline).foregroundStyle(KColor.textPrimary).lineLimit(2)
                        Text(verbatim: "\(item.groupName) · \(item.event.createdAt.kRelative())")
                            .font(.kCallout).foregroundStyle(KColor.textSecondary).lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.vertical, KSpacing.s)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }

    private func icon(_ type: GroupEventType) -> String {
        switch type {
        case .expenseAdded, .expenseDeleted, .expenseEdited: "receipt"
        case .settlementRecorded, .settlementConfirmed, .settlementRejected, .settlementCancelled: "arrow.left.arrow.right"
        case .memberJoined, .memberAdded, .memberRemoved, .memberLeft: "person.badge.plus"
        case .groupCreated, .groupArchived: "person.3"
        }
    }
}

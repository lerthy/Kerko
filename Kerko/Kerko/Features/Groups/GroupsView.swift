import SwiftUI

struct GroupsView: View {
    @Environment(GroupsStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var path: [UUID] = []
    @State private var showingCreate = false

    var body: some View {
        NavigationStack(path: $path) {
            KScreen {
                KHeroStrip()
                // The navy header stays put; only the list below it scrolls.
                VStack(alignment: .leading, spacing: 0) {
                hero.kAppear(0)
                ScrollView {
                    VStack(alignment: .leading, spacing: KSpacing.xl) {
                        VStack(alignment: .leading, spacing: KSpacing.xl) {
                            if store.isUnavailable {
                                KCard {
                                    EmptyStateView(symbol: "person.3", title: "Groups aren't available right now",
                                                   message: "Payment requests and links still work. Try again later.")
                                }
                            } else if let message = store.errorMessage, store.summaries.isEmpty {
                                ErrorBanner(message: message)
                            } else if !store.hasLoaded {
                                ProgressView().frame(maxWidth: .infinity).padding(.top, KSpacing.xxl)
                            } else if store.summaries.isEmpty {
                                empty
                            } else {
                                list.kAppear(1)
                            }
                        }
                        .padding(.horizontal, KSpacing.screenMargin)
                        .padding(.vertical, KSpacing.xl)
                    }
                }
                .refreshable { await store.refresh() }
                }
            }
            .kHeroBar()
            .navigationDestination(for: UUID.self) { GroupDetailView(groupID: $0) }
            .sheet(isPresented: $showingCreate) {
                CreateGroupView { group in
                    showingCreate = false
                    Task { await store.refresh(); path.append(group.id) }
                }
            }
            .task {
                await store.refresh()
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-KERKO_OPEN_FIRST_GROUP"), let id = store.summaries.first?.group.id { path = [id] }
                #endif
            }
            .onChange(of: router.openGroupID) { _, id in
                guard let id else { return }
                router.openGroupID = nil
                path = [id]
            }
        }
    }

    private var empty: some View {
        KCard {
            VStack(spacing: KSpacing.l) {
                EmptyStateView(symbol: "person.3", title: "Split costs with friends",
                               message: "Trips, dinners, flatmates. Add what everyone paid and Kërko works out who owes whom.")
                Button("Create a group") { showingCreate = true }.buttonStyle(.kPrimary)
                Button("Join with a link") { router.joinToken = "" }.buttonStyle(.kSecondary)
            }
        }
    }

    private var hero: some View {
        KHero {
            VStack(alignment: .leading, spacing: KSpacing.l) {
                HStack {
                    Text("Groups").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Spacer()
                    if !store.isUnavailable {
                        Button { router.joinToken = "" } label: { Image(systemName: "link.badge.plus") }
                            .buttonStyle(KHeroIconButtonStyle()).accessibilityLabel("Join with a link")
                        Button { showingCreate = true } label: { Image(systemName: "plus") }
                            .buttonStyle(KHeroIconButtonStyle()).accessibilityLabel("New group")
                    }
                }
                if store.hasLoaded, !store.isUnavailable, !store.summaries.isEmpty {
                    HStack(alignment: .top) {
                        heroTotal("You're owed", store.owedToMe, KBrand.mint)
                        Spacer()
                        heroTotal("You owe", store.iOwe, Color(red: 1, green: 0.62, blue: 0.64))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                } else {
                    Text("Split trips, dinners and flats with friends.").font(.kCallout).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }

    private func heroTotal(_ title: LocalizedStringKey, _ amount: Money, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.kCaption).foregroundStyle(.white.opacity(0.7))
            Text(amount.formatted).font(.kAmount(.title)).foregroundStyle(amount.minorUnits > 0 ? tint : .white)
                .minimumScaleFactor(0.7).lineLimit(1)
                .contentTransition(.numericText()).animation(.snappy, value: amount.minorUnits)
        }
        .accessibilityElement(children: .combine)
    }

    private var list: some View {
        KCard(padding: KSpacing.m) {
            VStack(spacing: 0) {
                ForEach(Array(store.summaries.enumerated()), id: \.element.id) { index, summary in
                    NavigationLink(value: summary.group.id) { GroupRow(summary: summary) }.buttonStyle(.plain)
                    if index < store.summaries.count - 1 { Divider().overlay(KColor.separator) }
                }
            }
        }
    }
}

struct GroupRow: View {
    let summary: GroupSummary

    private var subtitle: String {
        let people = summary.activeMemberCount == 1
            ? loc("1 person · \(summary.totalSpent.formatted) spent")
            : loc("\(summary.activeMemberCount) people · \(summary.totalSpent.formatted) spent")
        return summary.group.isArchived ? people + " · " + loc("Archived") : people
    }

    var body: some View {
        HStack(spacing: KSpacing.m) {
            Avatar(name: summary.group.name, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.group.name).font(.kHeadline).foregroundStyle(KColor.textPrimary).lineLimit(1)
                Text(verbatim: subtitle)
                    .font(.kCallout).foregroundStyle(KColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: KSpacing.s)
            if !summary.group.isArchived { BalanceChip(net: summary.myNet, compact: true) }
        }
        .padding(.vertical, KSpacing.s)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct CreateGroupView: View {
    let onCreated: (ExpenseGroup) -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var guestText = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            KScreen {
                ScrollView {
                    VStack(alignment: .leading, spacing: KSpacing.l) {
                        KField(title: "Group name") {
                            TextField("Weekend in Prizren", text: $name)
                        }
                        KField(title: "Add people now (optional)", footer: "Separate names with commas. You can also invite friends with a link afterwards — people without Kërko can be added by name. Everyone in a group can see each other's balances.") {
                            TextField("Dren, Elira", text: $guestText)
                        }
                        if let errorMessage { ErrorBanner(message: errorMessage) }
                        Button("Create group") { Task { await create() } }
                            .buttonStyle(.kPrimary(loading: isSaving))
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                    }
                    .padding(KSpacing.screenMargin)
                }
            }
            .navigationTitle("New group")
            .kInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func create() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let group = try await environment.groups.createGroup(name: name)
            for guest in guestText.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) where !guest.isEmpty {
                try await environment.groups.addGuest(groupID: group.id, name: guest)
            }
            Haptics.success()
            onCreated(group)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}

struct JoinGroupView: View {
    var initialToken: String
    @Environment(AppEnvironment.self) private var environment
    @Environment(GroupsStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var text = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            KScreen {
                VStack(alignment: .leading, spacing: KSpacing.l) {
                    Text("Paste the invite link a friend sent you.").font(.kBody).foregroundStyle(KColor.textSecondary)
                    Label("Members can see each other's balances.", systemImage: "eye").font(.kCaption).foregroundStyle(KColor.textSecondary)
                    KField(title: "Invite link") {
                        TextField("https://…/g/…", text: $text).textFieldStyle(.plain).kNoAutocapitalization().onSubmit { Task { await join() } }
                    }
                    if let errorMessage { ErrorBanner(message: errorMessage) }
                    HStack(spacing: KSpacing.m) {
                        Button("Paste") { text = Pasteboard.string() ?? text }.buttonStyle(.kSecondary)
                        Button("Join group") { Task { await join() } }
                            .buttonStyle(.kPrimary(loading: isWorking))
                            .disabled(text.isEmpty || isWorking)
                    }
                    Spacer()
                }
                .padding(KSpacing.screenMargin)
            }
            .navigationTitle("Join a group")
            .kInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { router.joinToken = nil } } }
            .onAppear { if !initialToken.isEmpty { text = initialToken } }
        }
        .presentationDetents([.medium])
    }

    private func join() async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let token: String
        if SecureToken.isWellFormed(trimmed) {
            token = trimmed                       // a bare invite code
        } else if case .invite(let found)? = environment.links.target(from: trimmed) {
            token = found
        } else {
            errorMessage = loc("That doesn't look like a Kërko group invite.")
            return
        }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let group = try await environment.groups.join(inviteToken: token)
            Haptics.success()
            await store.refresh()
            router.joinToken = nil
            router.selectedTab = .groups
            router.openGroupID = group.id
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}

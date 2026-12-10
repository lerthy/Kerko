import SwiftUI

struct ProfileView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionStore.self) private var session
    @Environment(RequestsStore.self) private var store
    @Environment(GroupsStore.self) private var groups
    @Environment(LanguageStore.self) private var language
    @State private var name = ""
    @State private var message: String?
    @State private var isSaving = false
    @State private var isSeeding = false
    @State private var showingDelete = false

    var body: some View {
        @Bindable var language = language
        NavigationStack {
            ZStack {
            KHeroStrip()
            VStack(spacing: 0) {
            KHero {
                HStack(spacing: KSpacing.l) {
                    Text(verbatim: initials).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(KBrand.navy)
                        .frame(width: 68, height: 68).background(KBrand.mint, in: Circle()).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: session.user?.displayName ?? "").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(.white).lineLimit(1)
                        Text(verbatim: session.user?.email ?? "").font(.kCallout).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                    Spacer()
                }
            }
            Form {
                Section("Language") {
                    Picker("Language", selection: $language.choice) {
                        ForEach(LanguageChoice.allCases) { LanguageChoiceLabel(choice: $0).tag($0) }
                    }
                }

                Section("Account") {
                    TextField("Name", text: $name)
                    LabeledContent("Email", value: session.user?.email ?? "")
                    Button("Save name") { Task { await saveName() } }
                        .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty || name == session.user?.displayName)
                    if let message { Text(verbatim: message).font(.kCaption).foregroundStyle(KColor.textSecondary) }
                }

                if environment.mode == .local {
                    Section {
                        Button { Task { await seed() } } label: {
                            if isSeeding { ProgressView() } else { Text("Add sample requests") }
                        }
                        .disabled(isSeeding)
                        Button { Task { await seedGroup() } } label: { Text("Add sample group") }
                            .disabled(isSeeding)
                    } header: {
                        Text("Demo tools")
                    } footer: {
                        Text("Creates a few synthetic requests, including paid and failed ones, using the same simulated flow.")
                    }
                }

                Section("Safety and privacy") {
                    NavigationLink {
                        BlockedRequestersView()
                    } label: {
                        LabeledContent("Blocked requesters", value: "\(environment.safety.blocked.count)")
                    }
                    NavigationLink("Privacy & data") { PrivacyView() }
                }

                Section("About") {
                    Text("Kërko is a demo. No real bank is contacted, no money moves, and bank passwords, PINs or codes are never requested or stored.")
                        .font(.kCallout).foregroundStyle(KColor.textSecondary)
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                }

                Section {
                    Button("Sign out", role: .destructive) { Task { await session.signOut() } }
                    Button("Delete account", role: .destructive) { showingDelete = true }
                }
            }
            .scrollContentBackground(.hidden)
            }
            }
            .kHeroBar()
            .background(KColor.background)
            .onAppear { name = session.user?.displayName ?? "" }
            .sheet(isPresented: $showingDelete) { DeleteAccountView() }
        }
    }

    private var initials: String {
        (session.user?.displayName ?? "").split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    private func saveName() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await session.updateDisplayName(name)
            message = loc("Saved.")
        } catch {
            message = error.localizedDescription
        }
    }

    private func seedGroup() async {
        guard let backend = environment.localBackend else { return }
        isSeeding = true
        defer { isSeeding = false }
        await SampleData.seedGroup(backend: backend)
        await groups.refresh()
    }

    private func seed() async {
        guard let backend = environment.localBackend else { return }
        isSeeding = true
        defer { isSeeding = false }
        await SampleData.seed(backend: backend, requester: session.user?.displayName ?? "Kërko demo")
        await store.refresh()
    }
}

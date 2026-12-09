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

                Section {
                    LabeledContent("Backend", value: environment.mode.title)
                    LabeledContent("Payments", value: loc("Simulated"))
                } header: {
                    Text("Environment")
                } footer: {
                    if environment.mode == .local {
                        Text("Running on a local demo backend. Add Supabase credentials to use the cloud backend (see README).")
                    } else {
                        Text("Connected to Supabase. Payment provider is the mock provider.")
                    }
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
            .navigationTitle("Profile")
            .onAppear { name = session.user?.displayName ?? "" }
            .sheet(isPresented: $showingDelete) { DeleteAccountView() }
        }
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

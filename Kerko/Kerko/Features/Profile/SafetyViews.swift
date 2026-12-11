import SwiftUI

struct BlockedRequestersView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let list = environment.safety.blocked
        List {
            if list.isEmpty {
                Text("You haven't blocked anyone.").font(.kCallout).foregroundStyle(KColor.textSecondary)
            }
            ForEach(list) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.name).font(.kHeadline)
                        Text(verbatim: item.date.kFormatted(date: .abbreviated)).font(.kCaption).foregroundStyle(KColor.textSecondary)
                    }
                    Spacer()
                    Button("Unblock") { environment.safety.unblock(ref: item.ref) }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .navigationTitle("Blocked requesters")
        .kInlineNavigationTitle()
    }
}

struct DeleteAccountView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            KScreen {
                ScrollView {
                    VStack(alignment: .leading, spacing: KSpacing.l) {
                        Label("This can't be undone.", systemImage: "exclamationmark.triangle.fill")
                            .font(.kHeadline).foregroundStyle(KColor.danger)
                        Text("Your profile is deleted and your name is removed from your groups. Open requests are cancelled. Payment records that other people may need stay, without a link to a profile. You can't delete your account while a payment is in progress or while you owe or are owed money in a group.")
                            .font(.kBody).foregroundStyle(KColor.textSecondary)
                        KField(title: "Confirm with your password") {
                            SecureField("Password", text: $password)
                        }
                        if let errorMessage { ErrorBanner(message: errorMessage) }
                        Button("Delete my account") { Task { await delete() } }
                            .buttonStyle(KButtonStyle(kind: .destructive, isLoading: isWorking))
                            .disabled(password.isEmpty || isWorking)
                    }
                    .padding(KSpacing.screenMargin)
                }
            }
            .navigationTitle("Delete account")
            .kInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func delete() async {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            try await session.deleteAccount(password: password)
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}

/// Plain-language privacy summary. A DRAFT: it must be reviewed by counsel before any real launch.
struct PrivacyView: View {
    private struct Block: Identifiable {
        let id = UUID()
        let title: LocalizedStringKey
        let text: LocalizedStringKey
    }

    private let blocks: [Block] = [
        Block(title: "What we collect", text: "Your name, email and a protected form of your password. The payment requests, groups, expenses and payments you create, and a history of what happened to them."),
        Block(title: "What we never collect", text: "Bank passwords, PINs, one-time codes, card numbers, your contacts, your location, or details such as gender, age or address."),
        Block(title: "Photos", text: "A photo is stored only if you attach one to a request or an expense. It sits in private storage and only the people who need it can open it: the payer of that request, or the members of that group. Avoid photos that show card numbers."),
        Block(title: "Who can see what", text: "A person paying a request sees the name you chose, the amount, the description and the reference. Members of a group see each other's names and balances. People added by name are just a name; they have no account."),
        Block(title: "Where it is stored", text: "On servers hosted by Supabase (a database and private file storage). Rules limit access so you only reach your own data and the groups you belong to. Only the banks are simulated; Kërko holds no money."),
        Block(title: "Your choices", text: "You can change your name, choose your language, block requesters, and delete your account. Payment records that other people may need stay, without a link to a profile."),
        Block(title: "Draft notice", text: "This is a draft summary for a demonstration app. It is not legal advice and has not been reviewed by a lawyer or data-protection officer."),
    ]

    var body: some View {
        KScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: KSpacing.l) {
                    ForEach(blocks) { block in
                        VStack(alignment: .leading, spacing: KSpacing.xs) {
                            Text(block.title).font(.kHeadline).foregroundStyle(KColor.textPrimary)
                            Text(block.text).font(.kBody).foregroundStyle(KColor.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(KSpacing.screenMargin)
            }
        }
        .navigationTitle("Privacy & data")
        .kInlineNavigationTitle()
    }
}

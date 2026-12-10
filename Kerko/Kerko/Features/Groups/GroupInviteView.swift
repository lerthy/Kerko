import SwiftUI

/// Invite people with a link or QR. Anyone with the link can join while the group is active.
struct GroupInviteView: View {
    let group: ExpenseGroup
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var qr: CGImage?
    @State private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var url: URL { environment.links.inviteLink(forToken: group.inviteToken) }

    var body: some View {
        NavigationStack {
            KScreen {
                ScrollView {
                    VStack(spacing: KSpacing.xl) {
                        VStack(spacing: KSpacing.s) {
                            Text("Invite to \(group.name)").font(.kTitle).foregroundStyle(KColor.textPrimary).multilineTextAlignment(.center)
                            Text("Anyone with this link can join the group.").font(.kCallout).foregroundStyle(KColor.textSecondary)
                            Label("Members can see each other's balances.", systemImage: "eye").font(.kCaption).foregroundStyle(KColor.textSecondary)
                        }
                        KCard {
                            VStack(spacing: KSpacing.l) {
                                if let qr {
                                    Image(cgImage: qr, label: "QR code for the group invite")
                                        .interpolation(.none).resizable().scaledToFit().frame(width: 200, height: 200)
                                        .padding(KSpacing.m).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .accessibilityLabel("QR code. Scan to join the group.")
                                }
                                Text(url.absoluteString).font(.system(.footnote, design: .monospaced))
                                    .foregroundStyle(KColor.textSecondary).multilineTextAlignment(.center).textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        VStack(spacing: KSpacing.m) {
                            ShareLink(item: url, subject: Text("Join \(group.name) on Kërko"),
                                      message: Text("Join \"\(group.name)\" on Kërko to split expenses:")) {
                                Label("Share invite", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.kPrimary)
                            Button {
                                Pasteboard.copy(url.absoluteString)
                                kWithAnimation(reduceMotion: reduceMotion) { copied = true }
                                Haptics.tap()
                                Task { try? await Task.sleep(for: .seconds(2)); kWithAnimation(reduceMotion: reduceMotion) { copied = false } }
                            } label: { Label(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "doc.on.doc") }
                            .buttonStyle(.kSecondary)
                        }
                        if environment.configuration.publicBaseURL == AppConfiguration.placeholderPublicBaseURL {
                            Label("This link uses a placeholder domain. In this build friends join by pasting it into Groups → Join with a link.", systemImage: "info.circle")
                                .font(.kCaption).foregroundStyle(KColor.textSecondary)
                        }
                    }
                    .padding(KSpacing.screenMargin)
                }
            }
            .navigationTitle("Invite")
            .kInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { qr = QRCodeGenerator.cgImage(for: url.absoluteString) }
        }
    }
}

struct MembersView: View {
    let model: GroupDetailViewModel
    let detail: GroupDetail
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var removing: GroupMember?
    @State private var linking: GroupMember?
    @Environment(AppEnvironment.self) private var environment

    private var canManage: Bool { detail.myRole.canManage && !detail.group.isArchived }

    var body: some View {
        NavigationStack {
            KScreen {
                ScrollView {
                    VStack(alignment: .leading, spacing: KSpacing.l) {
                        if let message = model.errorMessage { ErrorBanner(message: message) }
                        KCard(padding: KSpacing.m) {
                            VStack(spacing: 0) {
                                let members = detail.activeMembers
                                ForEach(Array(members.enumerated()), id: \.element.id) { index, member in
                                    HStack(spacing: KSpacing.m) {
                                        Avatar(name: member.displayName, size: 40)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(verbatim: member.id == detail.myMemberID ? loc("\(member.displayName) (you)") : member.displayName).font(.kHeadline).foregroundStyle(KColor.textPrimary)
                                            Text(subtitle(member)).font(.kCaption).foregroundStyle(KColor.textSecondary)
                                        }
                                        Spacer()
                                        if (member.userID == nil && environment.memberLinks != nil) || (member.role != .owner && (canManage || member.id == detail.myMemberID) && !detail.group.isArchived) {
                                            Menu {
                                                if member.userID == nil, environment.memberLinks != nil {
                                                    Button { linking = member } label: { Label(loc("Share their link or QR"), systemImage: "qrcode") }
                                                }
                                                if detail.myRole == .owner && member.id != detail.myMemberID && !detail.group.isArchived {
                                                    Button(member.role == .admin ? loc("Make member") : loc("Make admin")) { Task { await model.setAdmin(member, member.role != .admin) } }
                                                }
                                                if member.role != .owner && (canManage || member.id == detail.myMemberID) && !detail.group.isArchived {
                                                    Button(member.id == detail.myMemberID ? loc("Leave group") : loc("Remove"), role: .destructive) { removing = member }
                                                }
                                            } label: { Image(systemName: "ellipsis.circle").frame(width: 44, height: 44) }
                                            .accessibilityLabel("Actions for \(member.displayName)")
                                        }
                                    }
                                    .padding(.vertical, KSpacing.xs)
                                    if index < members.count - 1 { Divider().overlay(KColor.separator) }
                                }
                            }
                        }
                        if canManage {
                            KField(title: "Add someone by name", footer: "For friends without Kërko. You record their payments for them.") {
                                HStack {
                                    TextField("Name", text: $newName).submitLabel(.done).onSubmit { Task { await add() } }
                                    Button("Add") { Task { await add() } }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || model.isWorking)
                                }
                            }
                        }
                    }
                    .padding(KSpacing.screenMargin)
                }
            }
            .navigationTitle("Members")
            .kInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { model.clearError(); dismiss() } } }
            .sheet(item: $linking) { m in MemberLinkView(group: detail.group, member: m) }
            .confirmationDialog("Remove \(removing?.displayName ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button(removing?.id == detail.myMemberID ? loc("Leave group") : loc("Remove"), role: .destructive) {
                    if let removing { Task { await model.remove(removing) } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Their past expenses stay in the group. Balances must be settled first.") }
        }
    }

    private func subtitle(_ m: GroupMember) -> String {
        switch (m.role, m.userID == nil) {
        case (.owner, _): loc("Owner")
        case (.admin, _): loc("Admin")
        case (_, true): loc("Added by name")
        default: loc("Member")
        }
    }

    private func add() async {
        let name = newName
        if await model.addGuest(name) { newName = "" }
    }
}

/// A personal page for someone added by name: they scan the QR or open the link and see their own balance. No app needed.
struct MemberLinkView: View {
    let group: ExpenseGroup
    let member: GroupMember
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var url: URL?
    @State private var qr: CGImage?
    @State private var failed = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            KScreen {
                ScrollView {
                    VStack(spacing: KSpacing.xl) {
                        VStack(spacing: KSpacing.s) {
                            Text("Link for \(member.displayName)").font(.kTitle).foregroundStyle(KColor.textPrimary).multilineTextAlignment(.center)
                            Text("They scan it or open it to see what they owe in \(group.name). No app or account needed.")
                                .font(.kCallout).foregroundStyle(KColor.textSecondary).multilineTextAlignment(.center)
                            Label("It shows only their own balance. Anyone with the link can see it.", systemImage: "eye").font(.kCaption).foregroundStyle(KColor.textSecondary)
                        }
                        if let url {
                            KCard {
                                VStack(spacing: KSpacing.l) {
                                    if let qr {
                                        Image(cgImage: qr, label: "QR code for \(member.displayName)")
                                            .interpolation(.none).resizable().scaledToFit().frame(width: 200, height: 200)
                                            .padding(KSpacing.m).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    Text(url.absoluteString).font(.system(.footnote, design: .monospaced))
                                        .foregroundStyle(KColor.textSecondary).multilineTextAlignment(.center).textSelection(.enabled)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            VStack(spacing: KSpacing.m) {
                                ShareLink(item: url, subject: Text("Your balance in \(group.name)"),
                                          message: Text("Your balance in \"\(group.name)\" on Kërko:")) {
                                    Label("Share link", systemImage: "square.and.arrow.up")
                                }
                                .buttonStyle(.kPrimary)
                                Button {
                                    Pasteboard.copy(url.absoluteString)
                                    copied = true
                                    Haptics.tap()
                                    Task { try? await Task.sleep(for: .seconds(2)); copied = false }
                                } label: { Label(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "doc.on.doc") }
                                .buttonStyle(.kSecondary)
                            }
                        } else if failed {
                            ErrorBanner(message: loc("Couldn't create the link. Check your connection and try again."))
                            Button("Try again") { Task { await load() } }.buttonStyle(.kSecondary)
                        } else {
                            ProgressView().controlSize(.large).padding(.top, KSpacing.xl)
                        }
                    }
                    .padding(KSpacing.screenMargin)
                }
            }
            .navigationTitle(member.displayName)
            .kInlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        failed = false
        do {
            guard let service = environment.memberLinks else { throw KerkoError.groupsUnavailable }
            let token = try await service.viewToken(groupID: group.id, memberID: member.id)
            let link = environment.links.memberLink(forToken: token)
            url = link
            qr = QRCodeGenerator.cgImage(for: link.absoluteString)
        } catch { failed = true }
    }
}

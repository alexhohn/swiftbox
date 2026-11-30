import HomeboxKit
import SwiftUI
import UIKit

/// Settings › Collection: who shares it, and the invitations they use to join.
struct CollectionMembersView: View {
    @Environment(SessionModel.self) private var session
    @State private var members: [GroupMember] = []
    @State private var invitations: [GroupInvitation] = []
    @State private var isLoading = true
    @State private var uses = 1
    @State private var tokenInput = ""
    @State private var copiedToken: String?
    @State private var pendingRemoval: GroupMember?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            membersSection
            invitationsSection
            if !session.isDemo { joinSection }
        }
        .navigationTitle("Collection")
        .task { await load() }
        .refreshable { await load() }
        .alert(
            "Copied", isPresented: Binding(get: { copiedToken != nil }, set: { if !$0 { copiedToken = nil } }),
            presenting: copiedToken
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { _ in
            Text("The token is on the clipboard. Share it only with people you trust.")
        }
        .confirmationDialog(
            "Remove this member?",
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            titleVisibility: .visible,
            presenting: pendingRemoval
        ) { member in
            Button("Remove \(member.name)", role: .destructive) {
                Task { await remove(member) }
            }
        } message: { _ in
            Text("Their items stay in the collection.")
        }
        .alert(
            "Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private var membersSection: some View {
        Section("Members") {
            if isLoading {
                ProgressView()
            } else if members.isEmpty {
                Text("No Members").foregroundStyle(.secondary)
            } else {
                ForEach(members) { member in
                    MemberRow(member: member) { pendingRemoval = member }
                }
            }
        }
    }

    private var invitationsSection: some View {
        Section {
            if invitations.isEmpty && !isLoading {
                Text("No Invitations").foregroundStyle(.secondary)
            }
            ForEach(invitations) { invitation in
                InvitationRow(invitation: invitation, onCopy: copy) { Task { await revoke(invitation) } }
            }
            usesPicker
            Button("Create Invitation", systemImage: "plus") {
                Task { await createInvitation() }
            }
            .disabledWhenOffline()
        } header: {
            Text("Invitations")
        } footer: {
            Text("Anyone with the token can join the collection until it expires or runs out of uses.")
        }
    }

    private var usesPicker: some View {
        Picker("Uses", selection: $uses) {
            ForEach([1, 5, 10, 25], id: \.self) { count in
                Text(String(count)).tag(count)
            }
        }
    }

    private var joinSection: some View {
        Section {
            TextField("Invitation Token", text: $tokenInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Join Collection", systemImage: "arrow.right.to.line") {
                Task { await join() }
            }
            .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .disabledWhenOffline()
        } header: {
            Text("Join Another Collection")
        } footer: {
            Text("Paste a token from another Homebox collection, then switch to it in Settings.")
        }
    }

    private func copy(_ token: String) {
        UIPasteboard.general.string = token
        copiedToken = token
    }

    private func load() async {
        var people: [GroupMember] = []
        var invites: [GroupInvitation] = []
        let message = await session.run { api in
            people = try await api.groupMembers()
            invites = try await api.groupInvitations()
        }
        isLoading = false
        if let message {
            errorMessage = message
        } else {
            members = people
            invitations = invites
        }
    }

    private func createInvitation() async {
        var invitation: GroupInvitation?
        let message = await session.run { invitation = try await $0.createGroupInvitation(GroupInvitationCreation(uses: uses)) }
        if let message {
            errorMessage = message
        } else if let invitation {
            invitations.append(invitation)
        }
    }

    private func revoke(_ invitation: GroupInvitation) async {
        let message = await session.run { try await $0.deleteGroupInvitation(id: invitation.id) }
        if let message {
            errorMessage = message
        } else {
            invitations.removeAll { $0.id == invitation.id }
        }
    }

    private func remove(_ member: GroupMember) async {
        let message = await session.run { try await $0.removeGroupMember(id: member.id) }
        if let message {
            errorMessage = message
        } else {
            members.removeAll { $0.id == member.id }
        }
    }

    private func join() async {
        let token = tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        var joined: GroupInvitationAcceptance?
        let message = await session.run { joined = try await $0.acceptGroupInvitation(token: token) }
        guard let message else {
            tokenInput = ""
            await session.loadCollections()
            if let joined, let group = session.collections.first(where: { $0.id == joined.id }) {
                try? await session.switchCollection(to: group)
            }
            return
        }
        errorMessage = message
    }
}

private struct MemberRow: View {
    let member: GroupMember
    var remove: () -> Void

    var body: some View {
        LabeledContent {
            Button("Remove", role: .destructive, action: remove)
                .disabledWhenOffline()
        } label: {
            VStack(alignment: .leading) {
                Text(member.name)
                Text(member.email).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct InvitationRow: View {
    let invitation: GroupInvitation
    var onCopy: (String) -> Void
    var revoke: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let token = invitation.token {
                LabeledContent("Token", value: token).textSelection(.enabled)
                Button("Copy Token", systemImage: "doc.on.doc") { onCopy(token) }
            }
            LabeledContent("Expires", value: expiry)
            LabeledContent("Uses", value: String(invitation.uses))
        }
        .swipeActions {
            Button("Revoke", systemImage: "trash", role: .destructive, action: revoke)
                .disabledWhenOffline()
        }
    }

    private var expiry: String {
        guard let date = invitation.expiresAt else { return "—" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

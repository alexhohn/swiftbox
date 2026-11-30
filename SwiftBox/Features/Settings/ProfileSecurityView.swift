import HomeboxKit
import SwiftUI
import UIKit

/// Settings › Account: profile, password, other sessions and API keys.
struct ProfileSecurityView: View {
    @Environment(SessionModel.self) private var session
    @State private var name = ""
    @State private var email = ""
    @State private var keys: [APIKey] = []
    @State private var isLoading = true
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var newKeyName = ""
    @State private var createdKey: CreatedAPIKey?
    @State private var keyToDelete: APIKey?
    @State private var confirmLogoutAll = false
    @State private var errorMessage: String?
    @State private var notice: String?

    var body: some View {
        Form {
            profileSection
            passwordSection
            apiKeysSection
            sessionsSection
        }
        .navigationTitle("Profile & Security")
        .task { await load() }
        .refreshable { await load() }
        .alert(
            "New API Key", isPresented: Binding(get: { createdKey != nil }, set: { if !$0 { createdKey = nil } }),
            presenting: createdKey
        ) { key in
            Button("Copy", action: { copy(key.token) })
            Button("Done", role: .cancel) { createdKey = nil }
        } message: { key in
            VStack {
                Text("Save this token now. Homebox will not show it again.")
                Text(key.token).font(.footnote.monospaced()).textSelection(.enabled)
            }
        }
        .alert(
            "Copied", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }),
            presenting: notice
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
        .alert(
            "Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
        .confirmationDialog(
            "Revoke this API key?",
            isPresented: Binding(get: { keyToDelete != nil }, set: { if !$0 { keyToDelete = nil } }),
            titleVisibility: .visible,
            presenting: keyToDelete
        ) { key in
            Button("Revoke", role: .destructive) { Task { await delete(key) } }
        } message: { key in
            Text(key.name)
        }
        .confirmationDialog(
            "Sign out everywhere else?",
            isPresented: $confirmLogoutAll,
            titleVisibility: .visible
        ) {
            Button("Sign Out Everywhere Else", role: .destructive) { Task { await logoutAll() } }
        } message: {
            Text("This iPhone stays signed in. Other sessions and API keys are not affected.")
        }
    }

    private var profileSection: some View {
        Section("Profile") {
            TextField("Name", text: $name).textInputAutocapitalization(.words)
            TextField("Email", text: $email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save Profile") { Task { await saveProfile() } }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                          || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .disabledWhenOffline()
        }
    }

    private var passwordSection: some View {
        Section {
            SecureField("Current Password", text: $currentPassword)
            SecureField("New Password", text: $newPassword)
            SecureField("Confirm New Password", text: $confirmPassword)
            Button("Change Password") { Task { await changePassword() } }
                .disabled(!passwordsMatch)
                .disabledWhenOffline()
        } header: {
            Text("Change Password")
        } footer: {
            Text("Changing the password signs out your other sessions, but keeps this one.")
        }
    }

    private var apiKeysSection: some View {
        Section {
            if isLoading {
                ProgressView()
            } else if keys.isEmpty {
                Text("No API Keys").foregroundStyle(.secondary)
            } else {
                ForEach(keys) { key in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(key.name)
                        if let used = key.lastUsedAt {
                            HStack(spacing: 4) {
                                Text("Last used")
                                Text(used, format: .dateTime.year().month().day())
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Never used").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button("Revoke", systemImage: "trash", role: .destructive) { keyToDelete = key }
                            .disabledWhenOffline()
                    }
                }
            }
            HStack {
                TextField("New Key Name", text: $newKeyName)
                Button("Create", systemImage: "plus") { Task { await createKey() } }
                    .buttonStyle(.borderless)
                    .disabled(newKeyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .disabledWhenOffline()
            }
        } header: {
            Text("API Keys")
        } footer: {
            Text("API keys let scripts use Homebox without this account's password. The token is shown only once.")
        }
    }

    private var sessionsSection: some View {
        Section {
            Button("Sign Out Everywhere Else", systemImage: "rectangle.portrait.and.arrow.right") {
                confirmLogoutAll = true
            }
            .disabledWhenOffline()
        } footer: {
            Text("Use this if you lost a device that was signed in to your Homebox account.")
        }
    }

    private var passwordsMatch: Bool {
        !currentPassword.isEmpty && newPassword.count >= 8 && newPassword == confirmPassword
    }

    private func load() async {
        name = session.user?.name ?? ""
        email = session.user?.email ?? ""
        var rows: [APIKey] = []
        let message = await session.run { rows = try await $0.apiKeys() }
        isLoading = false
        if let message { errorMessage = message } else { keys = rows }
    }

    private func saveProfile() async {
        let update = UserProfileUpdate(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        var user: User?
        let message = await session.run { user = try await $0.updateProfile(update) }
        if let message {
            errorMessage = message
        } else if let user {
            session.applyProfile(user)
            notice = String(localized: "Profile saved.")
        }
    }

    private func changePassword() async {
        guard passwordsMatch else { return }
        let change = PasswordChange(current: currentPassword, new: newPassword)
        let message = await session.run { try await $0.changePassword(change) }
        currentPassword = ""
        newPassword = ""
        confirmPassword = ""
        if let message { errorMessage = message } else { notice = String(localized: "Password changed.") }
    }

    private func createKey() async {
        let creation = APIKeyCreation(name: newKeyName.trimmingCharacters(in: .whitespacesAndNewlines))
        var key: CreatedAPIKey?
        let message = await session.run { key = try await $0.createAPIKey(creation) }
        if let message {
            errorMessage = message
        } else if let key {
            keys.append(key.metadata)
            newKeyName = ""
            createdKey = key
        }
    }

    private func delete(_ key: APIKey) async {
        let message = await session.run { try await $0.deleteAPIKey(id: key.id) }
        if let message { errorMessage = message } else { keys.removeAll { $0.id == key.id } }
    }

    private func logoutAll() async {
        let message = await session.run { try await $0.logoutAllSessions() }
        if let message { errorMessage = message } else { notice = String(localized: "Other sessions were signed out.") }
    }

    private func copy(_ token: String) {
        UIPasteboard.general.string = token
        notice = String(localized: "The API key token is on the clipboard.")
    }
}

#if DEBUG
#Preview {
    NavigationStack { ProfileSecurityView() }.previewEnvironment()
}
#endif

import HomeboxKit
import SwiftUI

struct SettingsView: View {
    @Environment(SessionModel.self) private var session
    @State private var serverVersion: String?
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    if let url = session.serverURL {
                        LabeledContent("Address") {
                            Text(url.absoluteString).textSelection(.enabled)
                        }
                    }
                    if let serverVersion {
                        LabeledContent("Homebox Version", value: serverVersion)
                    }
                }
                Section("Account") {
                    if let user = session.user {
                        LabeledContent("Name", value: user.name)
                        LabeledContent("Email", value: user.email)
                    } else {
                        Text("Account details unavailable offline.").foregroundStyle(.secondary)
                    }
                }
                Section("Inventory") {
                    NavigationLink {
                        TagManagerView()
                    } label: {
                        Label("Tags", systemImage: "tag")
                    }
                }
                Section {
                    Button("Log Out", role: .destructive) { confirmLogout = true }
                } footer: {
                    Text("Logging out deletes the session token stored in the Keychain.")
                }
                Section {
                    LabeledContent("SwiftBox", value: Self.appVersion)
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Log out of this server?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Log Out", role: .destructive) { Task { await session.logout() } }
            }
            .task {
                guard serverVersion == nil, let api = session.api else { return }
                if let status = try? await api.status() {
                    serverVersion = status.build.version
                }
            }
        }
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

#if DEBUG
#Preview {
    SettingsView().previewEnvironment()
}
#endif

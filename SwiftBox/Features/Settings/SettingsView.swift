import SwiftUI

struct SettingsView: View {
    @Environment(SessionModel.self) private var session

    var body: some View {
        NavigationStack {
            Form {
                if let url = session.serverURL {
                    LabeledContent("Server", value: url.absoluteString)
                }
                if let user = session.user {
                    LabeledContent("Account", value: user.email)
                }
                Section {
                    Button("Log Out", role: .destructive) {
                        Task { await session.logout() }
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

import HomeboxKit
import SwiftUI

struct SettingsView: View {
    @Environment(SessionModel.self) private var session
    @State private var serverVersion: String?
    @State private var confirmLogout = false
    @State private var testOutcome: ConnectionTest.Outcome?
    @State private var isTesting = false

    var body: some View {
        NavigationStack {
            Form {
                if session.isDemo {
                    Section {
                        Label("Demo mode: sample data, stored only in memory. Log out to connect to your server.", systemImage: "theatermasks")
                    }
                }
                if !session.isDemo {
                    Section("Server") {
                        if let url = session.serverURL {
                            LabeledContent("Address") {
                                Text(url.absoluteString).textSelection(.enabled)
                            }
                        }
                        if let serverVersion {
                            LabeledContent("Homebox Version", value: serverVersion)
                        }
                        Button {
                            guard let url = session.serverURL else { return }
                            isTesting = true
                            testOutcome = nil
                            Task {
                                testOutcome = await ConnectionTest.run(server: url.absoluteString)
                                if case .success = testOutcome { session.connectivity.requestSucceeded() }
                                isTesting = false
                            }
                        } label: {
                            HStack {
                                Label("Test Connection", systemImage: "antenna.radiowaves.left.and.right")
                                Spacer()
                                if isTesting { ProgressView() }
                            }
                        }
                        .disabled(isTesting || session.serverURL == nil)
                        if let testOutcome {
                            TestOutcomeLabel(outcome: testOutcome)
                        }
                        if session.connectivity.pendingChanges > 0 {
                            LabeledContent("Waiting to Be Sent", value: "\(session.connectivity.pendingChanges)")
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
                }
                Section("Inventory") {
                    NavigationLink {
                        TagManagerView()
                    } label: {
                        Label("Tags", systemImage: "tag")
                    }
                    NavigationLink {
                        UpcomingMaintenanceView()
                    } label: {
                        Label("Upcoming Maintenance", systemImage: "wrench.and.screwdriver")
                    }
                    NavigationLink {
                        StatisticsView()
                    } label: {
                        Label("Statistics", systemImage: "chart.bar.xaxis")
                    }
                    NavigationLink {
                        CSVTransferView()
                    } label: {
                        Label("Import & Export", systemImage: "arrow.up.arrow.down.square")
                    }
                }
                Section {
                    if session.isDemo {
                        Button("Leave Demo Mode", role: .destructive) { Task { await session.logout() } }
                    } else {
                        Button("Log Out", role: .destructive) { confirmLogout = true }
                    }
                } footer: {
                    if !session.isDemo {
                        Text("Logging out deletes the session token stored in the Keychain.")
                    }
                }
                Section {
                    LabeledContent("SwiftBox", value: Self.appVersion)
                }
            }
            .statusBanners()
            .navigationTitle("Settings")
            .inventoryDestinations()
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

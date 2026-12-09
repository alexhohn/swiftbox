import HomeboxKit
import SwiftUI

struct SettingsView: View {
    @Environment(SessionModel.self) private var session
    @State private var serverVersion: String?
    @State private var confirmLogout = false
    @State private var testOutcome: ConnectionTest.Outcome?
    @State private var isTesting = false
    @State private var showAddAccount = false
    @State private var accountToRemove: SavedAccount?
    @State private var isSwitching = false
    @State private var switchError: String?
    @State private var language = AppLanguageStore().selection
    @AppStorage(PhotoIntake.enabledKey) private var photoIntakeEnabled = false

    var body: some View {
        NavigationStack {
            Form {
                if session.isDemo {
                    Section {
                        Label("Demo mode: sample data, stored only in memory. Log out to connect to your server.", systemImage: "theatermasks")
                    }
                }
                if !session.isDemo {
                    accountsSection
                    if session.collections.count > 1 {
                        collectionSection
                    }
                    Section("Collection") {
                        NavigationLink {
                            CollectionSettingsView()
                        } label: {
                            Label("Details & Currency", systemImage: "gearshape.2")
                        }
                        NavigationLink {
                            CollectionMembersView()
                        } label: {
                            Label("Members & Invitations", systemImage: "person.2")
                        }
                        NavigationLink {
                            CollectionExportsView()
                        } label: {
                            Label("Collection Backup", systemImage: "externaldrive")
                        }
                        NavigationLink {
                            NotifiersView()
                        } label: {
                            Label("Notifiers", systemImage: "bell")
                        }
                    }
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
                        NavigationLink {
                            ProfileSecurityView()
                        } label: {
                            Label("Profile & Security", systemImage: "person.badge.key")
                        }
                    }
                }
                Section("Inventory") {
                    NavigationLink {
                        EntityTypesView()
                    } label: {
                        Label("Item Types", systemImage: "shippingbox")
                    }
                    NavigationLink {
                        TemplatesView()
                    } label: {
                        Label("Item Templates", systemImage: "doc.text")
                    }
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
                    Toggle(isOn: $photoIntakeEnabled) {
                        Label("Add from Photos", systemImage: "sparkles")
                    }
                    .accessibilityIdentifier("settings.photoIntake")
                } header: {
                    Text("Experimental")
                } footer: {
                    Text("Adds a button to the Items tab: take photos and Apple Intelligence lists the objects it sees, on this iPhone. \(Text(PhotoIntake.availability.explanation))")
                }
                Section {
                    Picker("Language", selection: $language) {
                        ForEach(AppLanguage.allCases) { option in
                            if let name = option.nativeName {
                                Text(verbatim: name).tag(option)
                            } else {
                                Text("Same as iPhone").tag(option)
                            }
                        }
                    }
                    .accessibilityIdentifier("settings.language")
                    .onChange(of: language) { _, newValue in
                        AppLanguageStore().selection = newValue
                    }
                } footer: {
                    if language != AppLanguageStore.atLaunch {
                        Text("Close and reopen SwiftBox to apply the new language.")
                            .accessibilityIdentifier("settings.language.restart")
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
            .confirmationDialog(
                "Log out of this account?",
                isPresented: Binding(get: { accountToRemove != nil }, set: { if !$0 { accountToRemove = nil } }),
                titleVisibility: .visible,
                presenting: accountToRemove
            ) { account in
                Button("Log Out", role: .destructive) { Task { await session.removeAccount(id: account.id) } }
            } message: { account in
                Text("The token and the offline copy for \(account.serverLabel) are deleted from this iPhone.")
            }
            .sheet(isPresented: $showAddAccount) {
                LoginView(isAddingAccount: true)
            }
            .task {
                guard serverVersion == nil, let api = session.api else { return }
                if let status = try? await api.status() {
                    serverVersion = status.build.version
                }
            }
        }
    }

    // MARK: Accounts and collections

    private var accountsSection: some View {
        Section {
            ForEach(session.accounts) { account in
                let isActive = account.id == session.activeAccountID
                Button {
                    guard !isActive else { return }
                    isSwitching = true
                    Task {
                        await session.switchAccount(to: account.id)
                        isSwitching = false
                    }
                } label: {
                    AccountLabel(account: account, isActive: isActive)
                }
                .foregroundStyle(.primary)
                .disabled(isSwitching)
                .accessibilityIdentifier("settings.account.\(account.id)")
                .swipeActions {
                    if !isActive {
                        Button("Log Out", role: .destructive) { accountToRemove = account }
                    }
                }
            }
            Button {
                showAddAccount = true
            } label: {
                Label("Add Account…", systemImage: "plus.circle")
            }
            .accessibilityIdentifier("settings.addAccount")
        } header: {
            Text("Accounts")
        } footer: {
            if session.accounts.count > 1 {
                Text("Each account keeps its own sign-in and offline copy. Swipe to log out of one.")
            }
        }
    }

    private var collectionSection: some View {
        Section {
            Picker("Collection", selection: Binding(
                get: { session.currentCollection?.id },
                set: { id in
                    guard let group = session.collections.first(where: { $0.id == id }) else { return }
                    switchError = nil
                    Task {
                        do { try await session.switchCollection(to: group) } catch {
                            switchError = await session.message(for: error)
                        }
                    }
                }
            )) {
                ForEach(session.collections) { group in
                    Text(group.name).tag(Optional(group.id))
                }
            }
            .disabledWhenOffline()
            .accessibilityIdentifier("settings.collection")
            if let switchError {
                Label(switchError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        } header: {
            Text("Collection")
        } footer: {
            Text("Your Homebox account belongs to several collections. Items, locations and tags shown in the app are those of the chosen one.")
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

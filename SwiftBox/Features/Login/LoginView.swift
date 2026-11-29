import HomeboxKit
import SwiftUI

struct LoginView: View {
    @Environment(SessionModel.self) private var session

    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var testOutcome: ConnectionTest.Outcome?
    @State private var isTesting = false

    private var canSubmit: Bool {
        !server.isEmpty && !username.isEmpty && !password.isEmpty && !isLoading
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(systemName: "house.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                        .padding(20)
                        .glassBackground(in: .circle)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }

                Section {
                    TextField("homebox.example.com", text: $server)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        testConnection()
                    } label: {
                        HStack {
                            Label("Test Connection", systemImage: "antenna.radiowaves.left.and.right")
                            Spacer()
                            if isTesting { ProgressView() }
                        }
                    }
                    .disabled(server.isEmpty || isTesting)
                    if let testOutcome {
                        TestOutcomeLabel(outcome: testOutcome)
                    }
                } header: {
                    Text("Server")
                } footer: {
                    Text("The address you use to open Homebox in a browser. Over Tailscale: http://machine.tailnet.ts.net:7745 or a 100.x address.")
                }

                Section("Account") {
                    TextField("Email", text: $username)
                        .keyboardType(.emailAddress)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .onSubmit(submit)
                }

                if let message = session.loginMessage, errorMessage == nil {
                    Section {
                        Label(message, systemImage: "clock.badge.exclamationmark")
                            .foregroundStyle(.orange)
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button(action: submit) {
                        HStack {
                            Spacer()
                            if isLoading { ProgressView() } else { Text("Log In").bold() }
                            Spacer()
                        }
                    }
                    .disabled(!canSubmit)
                }

                Section {
                    Button {
                        session.startDemo()
                    } label: {
                        Label("Try with Demo Data", systemImage: "theatermasks")
                            .frame(maxWidth: .infinity)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("No server needed: sample items, stored only in memory.")
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
            .navigationTitle("SwiftBox")
            .onAppear { if server.isEmpty { server = session.lastServerURL } }
        }
    }

    private func testConnection() {
        isTesting = true
        testOutcome = nil
        Task {
            testOutcome = await ConnectionTest.run(server: server)
            isTesting = false
        }
    }

    private func submit() {
        guard canSubmit else { return }
        isLoading = true
        errorMessage = nil
        Task {
            defer { isLoading = false }
            do {
                try await session.login(server: server, username: username, password: password)
                password = ""
            } catch HomeboxError.unauthorized {
                errorMessage = String(localized: "Incorrect email or password.")
            } catch {
                errorMessage = ErrorMessages.message(for: error)
            }
        }
    }
}

/// Green or red result of a connection test.
struct TestOutcomeLabel: View {
    let outcome: ConnectionTest.Outcome

    var body: some View {
        switch outcome {
        case .success(let message):
            Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failure(let message):
            Label(message, systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }
}

#Preview {
    LoginView().environment(SessionModel(auth: AuthService(store: InMemoryTokenStore())))
}

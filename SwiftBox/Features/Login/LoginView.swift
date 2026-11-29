import HomeboxKit
import SwiftUI

struct LoginView: View {
    @Environment(SessionModel.self) private var session

    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    private var canSubmit: Bool {
        !server.isEmpty && !username.isEmpty && !password.isEmpty && !isLoading
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(systemName: "shippingbox.fill")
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
                } header: {
                    Text("Server")
                } footer: {
                    Text("The address you use to open Homebox in a browser.")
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
            }
            .navigationTitle("SwiftBox")
            .onAppear { if server.isEmpty { server = session.lastServerURL } }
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
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    LoginView().environment(SessionModel(auth: AuthService(store: InMemoryTokenStore())))
}

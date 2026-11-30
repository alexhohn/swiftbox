import HomeboxKit
import SwiftUI

/// Settings › Notifiers: webhooks the server calls when inventory changes.
struct NotifiersView: View {
    @Environment(SessionModel.self) private var session
    @State private var notifiers: [Notifier] = []
    @State private var isLoading = true
    @State private var editing: NotifierEditorTarget?
    @State private var pendingDeletion: Notifier?
    @State private var errorMessage: String?
    @State private var testMessage: String?

    var body: some View {
        List {
            ForEach(notifiers) { notifier in
                HStack(spacing: 10) {
                    Button { editing = .edit(notifier) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(notifier.name).foregroundStyle(.primary)
                                if !notifier.isActive {
                                    Text("Inactive").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Text(notifier.url).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button { Task { await test(notifier) } } label: {
                        Image(systemName: "bell")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Test")
                    .disabledWhenOffline()
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = notifier }
                        .disabledWhenOffline()
                }
                .contextMenu {
                    Button("Test", systemImage: "bell") { Task { await test(notifier) } }
                        .disabledWhenOffline()
                    Button("Edit", systemImage: "pencil") { editing = .edit(notifier) }
                }
            }
        }
        .overlay {
            if isLoading {
                ProgressView()
            } else if notifiers.isEmpty {
                ContentUnavailableView("No Notifiers", systemImage: "bell.slash",
                                       description: Text("Tap + to add a webhook."))
            }
        }
        .navigationTitle("Notifiers")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Notifier", systemImage: "plus") { editing = .create }
                    .disabledWhenOffline()
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $editing) { target in
            NotifierEditorView(target: target) { Task { await load() } }
        }
        .confirmationDialog(
            "Delete this notifier?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { notifier in
            Button("Delete “\(notifier.name)”", role: .destructive) {
                Task { await remove(notifier) }
            }
        }
        .alert(
            "Test Sent", isPresented: Binding(get: { testMessage != nil }, set: { if !$0 { testMessage = nil } }),
            presenting: testMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
        .alert(
            "Could Not Save",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private func load() async {
        var list: [Notifier] = []
        let message = await session.run { list = try await $0.notifiers() }
        isLoading = false
        if let message {
            errorMessage = message
        } else {
            notifiers = list
        }
    }

    private func remove(_ notifier: Notifier) async {
        let message = await session.run { try await $0.deleteNotifier(id: notifier.id) }
        if let message {
            errorMessage = message
        } else {
            notifiers.removeAll { $0.id == notifier.id }
        }
    }

    private func test(_ notifier: Notifier) async {
        let message = await session.run { try await $0.testNotifier(url: notifier.url) }
        if let message {
            errorMessage = message
        } else {
            testMessage = String(localized: "A test notification was sent to \(notifier.name).")
        }
    }
}

enum NotifierEditorTarget: Identifiable {
    case create
    case edit(Notifier)

    var id: String {
        switch self {
        case .create: "new"
        case .edit(let notifier): notifier.id.uuidString
        }
    }
}

/// Sheet to create or edit a webhook.
struct NotifierEditorView: View {
    let target: NotifierEditorTarget
    var onSaved: () -> Void
    @Environment(SessionModel.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var url: String
    @State private var isActive: Bool
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(target: NotifierEditorTarget, onSaved: @escaping () -> Void = {}) {
        self.target = target
        self.onSaved = onSaved
        switch target {
        case .create:
            _name = State(initialValue: "")
            _url = State(initialValue: "")
            _isActive = State(initialValue: true)
        case .edit(let notifier):
            _name = State(initialValue: notifier.name)
            _url = State(initialValue: notifier.url)
            _isActive = State(initialValue: notifier.isActive)
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).font(.headline)
                    TextField("URL", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Toggle("Active", isOn: $isActive)
                } header: {
                    Text("Webhook")
                } footer: {
                    Text("Plain https links are converted to generic+https for Homebox. The server sends a POST request to this URL when inventory changes.")
                }
                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            .navigationTitle(isNew ? "New Notifier" : "Edit Notifier")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save", systemImage: "checkmark", action: save)
                            .disabled(!canSave).disabledWhenOffline()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var isNew: Bool {
        if case .create = target { return true }
        return false
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { isSaving = false }
            let message = await session.run { api in
                switch target {
                case .create:
                    _ = try await api.createNotifier(
                        NotifierCreate(name: trimmedName, url: trimmedURL, isActive: isActive)
                    )
                case .edit(let notifier):
                    _ = try await api.updateNotifier(
                        id: notifier.id,
                        NotifierUpdate(name: trimmedName, url: trimmedURL, isActive: isActive)
                    )
                }
            }
            if let message {
                errorMessage = message
            } else {
                onSaved()
                dismiss()
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack { NotifiersView() }.previewEnvironment()
}
#endif

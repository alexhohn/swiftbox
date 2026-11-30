import HomeboxKit
import SwiftUI

/// Settings › Collection details: rename, currency, create and delete.
struct CollectionSettingsView: View {
    @Environment(SessionModel.self) private var session
    @State private var name = ""
    @State private var currency = ""
    @State private var currencies: [Currency] = []
    @State private var showCreate = false
    @State private var newCollectionName = ""
    @State private var confirmDelete = false
    @State private var errorMessage: String?
    @State private var notice: String?

    var body: some View {
        Form {
            detailsSection
            createSection
            deleteSection
        }
        .navigationTitle("Collection Details")
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showCreate) {
            NavigationStack {
                Form {
                    Section("New Collection") {
                        TextField("Name", text: $newCollectionName)
                    }
                    Section {
                        Button("Create Collection", systemImage: "plus") { Task { await create() } }
                            .disabled(newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .navigationTitle("New Collection")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showCreate = false }
                    }
                }
            }
        }
        .confirmationDialog(
            "Delete this collection?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Collection", role: .destructive) { Task { await delete() } }
        } message: {
            Text("Its items, locations and tags are removed. This cannot be undone.")
        }
        .alert(
            "Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
        .alert(
            "Done", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }),
            presenting: notice
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private var detailsSection: some View {
        Section {
            TextField("Name", text: $name).textInputAutocapitalization(.words)
            Picker("Currency", selection: $currency) {
                ForEach(currencies) { option in
                    Text("\(option.code) — \(option.name)").tag(option.code)
                }
            }
            Button("Save Changes") { Task { await save() } }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || currency.isEmpty)
                .disabledWhenOffline()
        } header: {
            Text("This Collection")
        } footer: {
            Text("Purchase prices are shown in this currency. Only the collection's owner can change it.")
        }
    }

    private var createSection: some View {
        Section {
            Button("Create Collection…", systemImage: "plus") { showCreate = true }
                .disabledWhenOffline()
        } footer: {
            Text("A new collection starts empty. You become its owner and the app switches to it.")
        }
    }

    private var deleteSection: some View {
        Section {
            Button("Delete This Collection", systemImage: "trash", role: .destructive) { confirmDelete = true }
                .disabled(session.collections.count <= 1)
                .disabledWhenOffline()
        } footer: {
            Text("Homebox does not allow deleting your only collection.")
        }
    }

    private func load() async {
        var options: [Currency] = []
        let message = await session.run { options = try await $0.currencies() }
        if let message {
            errorMessage = message
        } else {
            currencies = options.sorted { $0.code.localizedStandardCompare($1.code) == .orderedAscending }
        }
        name = session.currentCollection?.name ?? ""
        if currency.isEmpty { currency = session.currentCollection?.currency ?? "" }
    }

    private func save() async {
        let update = GroupUpdate(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            currency: currency
        )
        let message = await session.run {
            _ = try await $0.updateGroup(update)
            try await session.reloadAfterCollectionChange()
        }
        if let message { errorMessage = message } else { notice = String(localized: "Collection saved.") }
    }

    private func create() async {
        let creation = GroupCreation(name: newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines))
        var group: HomeboxGroup?
        let message = await session.run { group = try await $0.createGroup(creation) }
        guard let message else {
            showCreate = false
            newCollectionName = ""
            await session.loadCollections()
            if let group, let created = session.collections.first(where: { $0.id == group.id }) {
                do { try await session.switchCollection(to: created) } catch { errorMessage = await session.message(for: error) }
            }
            return
        }
        errorMessage = message
    }

    private func delete() async {
        let message = await session.run {
            try await $0.deleteGroup()
            try await session.reloadAfterCollectionChange(deletedCurrent: true)
        }
        if let message {
            errorMessage = message
        } else {
            name = session.currentCollection?.name ?? ""
            currency = session.currentCollection?.currency ?? ""
            notice = String(localized: "Collection deleted.")
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack { CollectionSettingsView() }.previewEnvironment()
}
#endif

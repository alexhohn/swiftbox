import HomeboxKit
import SwiftUI

/// Settings › Item Types: the categories an item can have (and locations).
struct EntityTypesView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var editing: EntityTypeEditorTarget?
    @State private var pendingDeletion: EntityType?
    @State private var errorMessage: String?

    var body: some View {
        List {
            ForEach(store.entityTypes) { type in
                Button { editing = .edit(type) } label: {
                    HStack {
                        Image(systemName: type.displayIcon)
                            .foregroundStyle(.tint)
                            .frame(width: 24)
                        VStack(alignment: .leading) {
                            Text(type.name).foregroundStyle(.primary)
                            if !type.icon.isEmpty {
                                Text(type.icon).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = type }
                        .disabledWhenOffline()
                }
            }
        }
        .overlay {
            if store.entityTypes.isEmpty && !store.isLoading {
                ContentUnavailableView("No Item Types", systemImage: "shippingbox",
                                       description: Text("Tap + to create a type."))
            }
        }
        .navigationTitle("Item Types")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Type", systemImage: "plus") { editing = .create }
                    .disabledWhenOffline()
            }
        }
        .refreshable {
            if let message = await session.run({ try await store.load(api: $0) }) { errorMessage = message }
        }
        .sheet(item: $editing) { target in
            EntityTypeEditorView(target: target) { Task { await reload() } }
        }
        .confirmationDialog(
            "Delete this type?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { type in
            Button("Delete “\(type.name)”", role: .destructive) {
                Task { await delete(type) }
            }
        } message: { _ in
            Text("Items keep their type name; only the category is removed.")
        }
        .alert(
            "Could Not Save",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private func reload() async {
        let message = await session.run { try await store.load(api: $0) }
        if let message { errorMessage = message }
    }

    private func delete(_ type: EntityType) async {
        let message = await session.run { api in
            try await api.deleteEntityType(id: type.id)
            try await store.load(api: api)
        }
        if let message { errorMessage = message }
    }
}

enum EntityTypeEditorTarget: Identifiable {
    case create
    case edit(EntityType)

    var id: String {
        switch self {
        case .create: "new"
        case .edit(let type): type.id.uuidString
        }
    }
}

/// Sheet to create or rename an entity type.
struct EntityTypeEditorView: View {
    let target: EntityTypeEditorTarget
    var onSaved: () -> Void
    @Environment(SessionModel.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var isLocation = false
    @State private var icon: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(target: EntityTypeEditorTarget, onSaved: @escaping () -> Void = {}) {
        self.target = target
        self.onSaved = onSaved
        switch target {
        case .create:
            _name = State(initialValue: "")
            _icon = State(initialValue: "")
        case .edit(let type):
            _name = State(initialValue: type.name)
            _isLocation = State(initialValue: type.isLocation)
            _icon = State(initialValue: type.icon)
        }
    }

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).font(.headline)
                    Toggle("Is Location", isOn: $isLocation)
                    NavigationLink {
                        IconPickerView(selection: $icon)
                    } label: {
                        LabeledContent("Icon") {
                            HStack(spacing: 6) {
                                Image(systemName: icon.isEmpty ? "shippingbox" : icon)
                                Text(icon.isEmpty ? "Default" : icon).foregroundStyle(.secondary)
                            }
                        }
                    }
                    TextField("SF Symbol Name", text: $icon)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Item Type")
                } footer: {
                    Text("A location can contain other items; a regular type cannot.")
                }
                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            .navigationTitle(isNew ? "New Type" : "Edit Type")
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
        Task {
            defer { isSaving = false }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let message = await session.run { api in
                switch target {
                case .create:
                    _ = try await api.createEntityType(
                        EntityTypeCreate(name: trimmed, isLocation: isLocation, icon: icon)
                    )
                case .edit(let type):
                    _ = try await api.updateEntityType(
                        EntityTypeUpdate(id: type.id, name: trimmed, isLocation: isLocation, icon: icon)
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

/// A curated set of SF Symbols for item types. Any other symbol name can still
/// be typed in the editor.
private struct IconPickerView: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss

    private static let symbols = [
        "shippingbox", "archivebox", "cube", "cube.transparent", "folder", "paperclip",
        "wrench", "hammer", "wrench.and.screwdriver", "gearshape", "bolt", "scissors",
        "paintbrush", "lightbulb", "battery.100", "plug", "key", "bell",
        "house", "bed.double", "chair", "sofa", "car", "bicycle", "airplane",
        "laptopcomputer", "desktopcomputer", "phone", "tv", "camera", "headphones",
        "book", "doc", "photo", "music.note", "gamecontroller", "tshirt", "bag",
        "tag", "qrcode", "barcode", "calendar", "star", "heart", "flag",
    ]
    private let columns = [GridItem(.adaptive(minimum: 64), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(Self.symbols, id: \.self) { symbol in
                    Button {
                        selection = symbol
                        dismiss()
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: symbol).font(.title2)
                            Text(symbol).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(selection == symbol ? Color.accentColor.opacity(0.15) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(symbol)
                }
            }
            .padding()
        }
        .navigationTitle("Choose Icon")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Default") { selection = "" }
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack { EntityTypesView() }.previewEnvironment()
}
#endif

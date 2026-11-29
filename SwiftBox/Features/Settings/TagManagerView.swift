import HomeboxKit
import SwiftUI

/// Settings › Tags: rename, recolor, create and delete tags.
struct TagManagerView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var editing: TagEditorTarget?
    @State private var pendingDeletion: Tag?
    @State private var errorMessage: String?

    var body: some View {
        List {
            ForEach(store.sortedTags) { tag in
                Button {
                    editing = .edit(tag)
                } label: {
                    HStack {
                        Circle()
                            .fill(Color(hex: tag.color) ?? .accentColor)
                            .frame(width: 12, height: 12)
                        Text(tag.name).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = tag }
                        .disabledWhenOffline()
                }
                .contextMenu {
                    Button("Rename", systemImage: "pencil") { editing = .edit(tag) }
                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = tag }
                }
            }
        }
        .overlay {
            if store.tags.isEmpty {
                ContentUnavailableView("No Tags", systemImage: "tag", description: Text("Tap + to create a tag."))
            }
        }
        .navigationTitle("Tags")
        .toolbar {
            ToolbarItem(id: "tags.add", placement: .primaryAction) {
                Button("New Tag", systemImage: "plus") { editing = .create }
                    .disabledWhenOffline()
            }
        }
        .refreshable {
            if let message = await session.run({ try await store.load(api: $0) }) { errorMessage = message }
        }
        .sheet(item: $editing) { target in
            TagEditorView(target: target)
        }
        .confirmationDialog(
            "Delete this tag?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { tag in
            Button("Delete “\(tag.name)”", role: .destructive) { delete(tag) }
        } message: { _ in
            Text("Items keep existing; they just lose this tag.")
        }
        .alert(
            "Could Not Save",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private func delete(_ tag: Tag) {
        Task {
            if let message = await session.run({ try await store.deleteTag(tag, api: $0) }) {
                errorMessage = message
            }
        }
    }
}

enum TagEditorTarget: Identifiable {
    case create
    case edit(Tag)

    var id: String {
        switch self {
        case .create: "new"
        case .edit(let tag): tag.id.uuidString
        }
    }
}

/// Sheet to create or rename a tag and pick its color.
struct TagEditorView: View {
    let target: TagEditorTarget
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var color: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(target: TagEditorTarget) {
        self.target = target
        switch target {
        case .create:
            _name = State(initialValue: "")
            _color = State(initialValue: TagPalette.colors[0])
        case .edit(let tag):
            _name = State(initialValue: tag.name)
            _color = State(initialValue: tag.color)
        }
    }

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .font(.headline)
                }
                Section("Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        swatch(nil)
                        ForEach(TagPalette.colors, id: \.self) { swatch($0) }
                    }
                    .padding(.vertical, 6)
                }
                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            .navigationTitle(isNew ? "New Tag" : "Edit Tag")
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
                        Button("Save", systemImage: "checkmark", action: save).disabled(!canSave).disabledWhenOffline()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var isNew: Bool {
        if case .create = target { return true }
        return false
    }

    /// `nil` is "no color".
    private func swatch(_ hex: String?) -> some View {
        let selected = (hex ?? "").caseInsensitiveCompare(color) == .orderedSame
        return Button {
            color = hex ?? ""
        } label: {
            ZStack {
                Circle()
                    .fill(hex.flatMap(Color.init(hex:)) ?? Color.secondary.opacity(0.2))
                    .frame(width: 36, height: 36)
                if hex == nil {
                    Image(systemName: "nosign").foregroundStyle(.secondary)
                }
                if selected {
                    Circle().strokeBorder(.primary, lineWidth: 3).frame(width: 44, height: 44)
                }
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hex == nil ? Text("No Color") : Text(hex!))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func save() {
        guard let api = session.api else { return }
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                switch target {
                case .create: _ = try await store.createTag(name: name, color: color, api: api)
                case .edit(let tag): _ = try await store.updateTag(tag, name: name, color: color, api: api)
                }
                dismiss()
            } catch {
                errorMessage = await session.message(for: error)
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack { TagManagerView() }.previewEnvironment()
}
#endif

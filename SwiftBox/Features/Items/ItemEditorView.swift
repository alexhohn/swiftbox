import HomeboxKit
import PhotosUI
import SwiftUI

/// Sheet to create or edit an item.
struct ItemEditorView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var model: ItemEditorModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    var onSave: (Entity) -> Void

    init(mode: ItemEditorModel.Mode, onSave: @escaping (Entity) -> Void = { _ in }) {
        _model = State(initialValue: ItemEditorModel(mode: mode))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                photosSection

                Section {
                    TextField("Name", text: $model.name)
                        .font(.headline)
                        .submitLabel(.done)
                    Stepper(value: $model.quantity, in: 1...1_000_000) {
                        LabeledContent("Quantity") {
                            Text(model.quantity, format: .number).monospacedDigit()
                        }
                    }
                }

                Section {
                    NavigationLink {
                        LocationPickerView(selection: $model.locationID)
                    } label: {
                        LabeledContent("Location") {
                            Text(locationName)
                                .foregroundStyle(model.locationID == nil ? .secondary : .primary)
                        }
                    }
                    NavigationLink {
                        TagPickerView(selection: $model.tagIDs)
                    } label: {
                        LabeledContent("Tags") {
                            Text(tagSummary)
                                .foregroundStyle(model.tagIDs.isEmpty ? .secondary : .primary)
                                .lineLimit(1)
                        }
                    }
                }

                Section("Description") {
                    TextField("Description", text: $model.description, axis: .vertical)
                        .lineLimit(3...8)
                }

                if let message = model.errorMessage {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(model.isNew ? "New Item" : "Edit Item")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(model.isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .disabled(model.isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.isSaving {
                        ProgressView()
                    } else {
                        Button("Save", systemImage: "checkmark", action: save)
                            .disabled(!model.canSave)
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    if let data = ImageProcessing.jpegData(from: image) { model.addPhoto(jpegData: data) }
                }
                .ignoresSafeArea()
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                pickerItems = []
                Task { await importPhotos(items) }
            }
        }
    }

    private var locationName: String {
        guard let id = model.locationID else { return String(localized: "None") }
        let path = store.locations.path(to: id)
        return path.isEmpty ? String(localized: "Unknown") : path.joined(separator: " › ")
    }

    private var tagSummary: String {
        let names = store.sortedTags.filter { model.tagIDs.contains($0.id) }.map(\.name)
        return names.isEmpty ? String(localized: "None") : names.formatted(.list(type: .and))
    }

    @ViewBuilder private var photosSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Menu {
                        Button("Take Photo", systemImage: "camera") { showCamera = true }
                            .disabled(!CameraPicker.isAvailable)
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 10, matching: .images) {
                            Label("Choose from Library", systemImage: "photo.on.rectangle")
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "camera.fill").font(.title2)
                            Text("Add Photo").font(.caption)
                        }
                        .frame(width: 88, height: 88)
                        .background(.tint.opacity(0.12), in: .rect(cornerRadius: 12))
                    }

                    ForEach(model.newPhotos) { photo in
                        if let image = UIImage(data: photo.jpegData) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 88, height: 88)
                                .clipShape(.rect(cornerRadius: 12))
                                .overlay(alignment: .topTrailing) {
                                    Button("Remove Photo", systemImage: "xmark.circle.fill") {
                                        model.removePhoto(photo)
                                    }
                                    .labelStyle(.iconOnly)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.6))
                                    .padding(4)
                                }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        } footer: {
            if case .edit(let entity) = model.mode, !entity.attachments.isEmpty {
                Text("New photos are added to the existing ones.")
            }
        }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let jpeg = ImageProcessing.jpegData(from: data)
            else { continue }
            model.addPhoto(jpegData: jpeg)
        }
    }

    private func save() {
        guard let api = session.api else { return }
        model.errorMessage = nil
        Task {
            do {
                let saved = try await model.save(api: api)
                await store.didChange(api: api)
                onSave(saved)
                dismiss()
            } catch let error as PartialSaveError {
                await store.didChange(api: api)
                onSave(error.entity)
                session.toast = error.localizedDescription
                dismiss()
            } catch {
                model.errorMessage = await session.message(for: error)
            }
        }
    }
}

/// Picks one location among all of them, indented by depth.
struct LocationPickerView: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: UUID?
    @State private var search = ""
    @State private var showNewLocation = false

    private var rows: [LocationIndex.Row] {
        let rows = store.locations.locationRows
        guard !search.isEmpty else { return rows }
        return rows.filter { $0.path.joined(separator: " ").localizedStandardContains(search) }
    }

    var body: some View {
        List {
            if search.isEmpty {
                row(title: Text("None"), depth: 0, isSelected: selection == nil) { selection = nil }
            }
            ForEach(rows) { location in
                row(
                    title: Text(search.isEmpty ? location.name : location.path.joined(separator: " › ")),
                    depth: search.isEmpty ? location.depth : 0,
                    isSelected: selection == location.id
                ) { selection = location.id }
            }
        }
        .overlay {
            if store.locations.locationRows.isEmpty {
                ContentUnavailableView("No Locations", systemImage: "mappin.slash", description: Text("Create a location first."))
            } else if rows.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .searchable(text: $search, prompt: "Search locations")
        .navigationTitle("Location")
        .toolbar {
            Button("New Location", systemImage: "plus") { showNewLocation = true }
        }
        .sheet(isPresented: $showNewLocation) {
            LocationEditorView(parentID: selection) { created in
                selection = created.id
                dismiss()
            }
        }
    }

    private func row(title: Text, depth: Int, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            dismiss()
        } label: {
            HStack {
                title
                    .foregroundStyle(.primary)
                    .padding(.leading, CGFloat(depth) * 18)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                }
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Multi-selection of tags, with search and creation on the fly.
struct TagPickerView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @Binding var selection: Set<UUID>
    @State private var search = ""
    @State private var isCreating = false
    @State private var errorMessage: String?

    private var trimmed: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var visibleTags: [Tag] {
        trimmed.isEmpty ? store.sortedTags : store.sortedTags.filter { $0.name.localizedStandardContains(trimmed) }
    }

    /// Offer "Create" unless a tag already has exactly this name.
    private var canCreate: Bool {
        !trimmed.isEmpty && !store.tags.contains {
            $0.name.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }

    var body: some View {
        List {
            if canCreate {
                Section {
                    Button(action: create) {
                        HStack {
                            Label("Create “\(trimmed)”", systemImage: "plus.circle.fill")
                            if isCreating { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isCreating)
                }
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            Section {
                ForEach(visibleTags) { tag in
                    Button {
                        if selection.contains(tag.id) { selection.remove(tag.id) } else { selection.insert(tag.id) }
                    } label: {
                        HStack {
                            Circle()
                                .fill(Color(hex: tag.color) ?? .accentColor)
                                .frame(width: 10, height: 10)
                            Text(tag.name).foregroundStyle(.primary)
                            Spacer()
                            if selection.contains(tag.id) {
                                Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                            }
                        }
                    }
                    .accessibilityAddTraits(selection.contains(tag.id) ? .isSelected : [])
                }
            }
        }
        .overlay {
            if store.tags.isEmpty && trimmed.isEmpty {
                ContentUnavailableView("No Tags", systemImage: "tag", description: Text("Type a name above to create a tag."))
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or create a tag")
        .onSubmit(of: .search) { if canCreate { create() } }
        .navigationTitle("Tags")
    }

    private func create() {
        guard let api = session.api, !isCreating else { return }
        let name = trimmed
        isCreating = true
        errorMessage = nil
        Task {
            defer { isCreating = false }
            do {
                let tag = try await store.createTag(name: name, api: api)
                selection.insert(tag.id)
                search = ""
            } catch {
                errorMessage = await session.message(for: error)
            }
        }
    }
}

#if DEBUG
#Preview("New item") {
    ItemEditorView(mode: .create(locationID: nil)).previewEnvironment()
}
#endif

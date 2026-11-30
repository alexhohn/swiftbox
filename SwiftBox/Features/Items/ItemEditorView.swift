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
    @State private var showLibraryPicker = false
    @State private var showCamera = false
    @State private var fieldEditMode: EditMode = .inactive
    @State private var showFileImporter = false
    @State private var showDocumentCamera = false
    @State private var showDocumentScanner = false
    @State private var pendingDeletion: Attachment?
    @State private var knownFieldNames: [String] = []
    @State private var knownFieldValues: [String: [String]] = [:]
    @State private var showProductSearch = false
    @State private var lookupBarcode = ""
    var onSave: (Entity) -> Void

    init(mode: ItemEditorModel.Mode, onSave: @escaping (Entity) -> Void = { _ in }) {
        _model = State(initialValue: ItemEditorModel(mode: mode))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                OfflineEditingNotice()

                photosSection

                if model.isNew {
                    Section {
                        Button("Look Up Product", systemImage: "barcode.viewfinder") {
                            showProductSearch = true
                        }
                        if let barcode = model.barcode {
                            LabeledContent("Barcode", value: barcode)
                        } else {
                            TextField("Barcode", text: $lookupBarcode)
                                .keyboardType(.numberPad)
                        }
                    } footer: {
                        Text("Enter or scan a barcode to fill this item from a product database.")
                    }
                }

                Section {
                    TextField("Name", text: $model.name)
                        .font(.headline)
                        .submitLabel(.done)
                    LabeledContent("Quantity") {
                        HStack(spacing: 8) {
                            TextField("Quantity", value: $model.quantity, format: .number.grouping(.never))
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 88)
                                .monospacedDigit()
                            Stepper("Quantity", value: $model.quantity, in: 1...1_000_000)
                                .labelsHidden()
                        }
                    }
                } footer: {
                    if !model.quantityIsValid {
                        Text("Quantity must be between 1 and 1,000,000.")
                    }
                }

                Section {
                    Picker("Item Type", selection: $model.typeID) {
                        Text("None").tag(nil as UUID?)
                        ForEach(typeOptions) { type in
                            Label(type.name, systemImage: type.displayIcon).tag(type.id as UUID?)
                        }
                    }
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

                purchaseSection

                customFieldsSection

                documentsSection

                if let message = model.errorMessage {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .environment(\.editMode, $fieldEditMode)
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
                            .disabledWhenOffline()
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    if let data = ImageProcessing.jpegData(from: image) { model.addPhoto(jpegData: data) }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showDocumentCamera) {
                CameraPicker { image in
                    if let data = ImageProcessing.jpegData(from: image) {
                        model.addDocument(data: data, filename: "Photo \(Date.now.formatted(.iso8601.year().month().day())).jpg", mimeType: "image/jpeg")
                    }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showDocumentScanner) {
                DocumentScanner { pages in
                    guard !pages.isEmpty else { return }
                    model.addDocument(data: AttachmentFiles.pdf(from: pages), filename: AttachmentFiles.scanFileName(), mimeType: "application/pdf")
                }
                .ignoresSafeArea()
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: true) { result in
                importFiles(result)
            }
            .sheet(isPresented: $showProductSearch) {
                ProductSearchView(barcode: model.barcode ?? lookupBarcode) { product in
                    model.apply(product)
                }
            }
            .photosPicker(isPresented: $showLibraryPicker, selection: $pickerItems, maxSelectionCount: 10, matching: .images)
            .confirmationDialog(
                "Delete this attachment?",
                isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
                titleVisibility: .visible,
                presenting: pendingDeletion
            ) { attachment in
                Button("Delete “\(attachment.title)”", role: .destructive) { model.deleteExisting(attachment.id) }
            } message: { _ in
                Text("It is deleted from the server when you save.")
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                pickerItems = []
                Task { await importPhotos(items) }
            }
            .task { await loadFieldSuggestions() }
        }
    }

    private func loadFieldSuggestions() async {
        var names: [String] = []
        if await session.run({ api in names = try await api.customFieldNames() }) != nil { return }
        knownFieldNames = names
        for name in names {
            var values: [String] = []
            if await session.run({ api in values = try await api.customFieldValues(field: name) }) == nil {
                knownFieldValues[name] = values
            }
        }
    }

    @ViewBuilder private var purchaseSection: some View {
        Section("Purchase and Warranty") {
            LabeledContent("Purchase Price") {
                HStack(spacing: 6) {
                    TextField("0.00", value: $model.purchasePrice, format: .number.precision(.fractionLength(0...2)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                    Text(store.currencyCode).foregroundStyle(.secondary)
                }
            }
            TextField("Purchased From", text: $model.purchaseFrom)
            OptionalDatePicker(title: "Purchase Date", day: $model.purchaseDate)
            Toggle("Lifetime Warranty", isOn: $model.lifetimeWarranty.animation())
            if !model.lifetimeWarranty {
                OptionalDatePicker(title: "Warranty Expires", day: $model.warrantyExpires)
            }
            TextField("Warranty Details", text: $model.warrantyDetails, axis: .vertical)
                .lineLimit(1...4)
        }
    }

    @ViewBuilder private var customFieldsSection: some View {
        Section {
            ForEach($model.fields) { $field in
                CustomFieldEditor(
                    field: $field,
                    suggestedValues: knownFieldValues[field.name] ?? []
                ) { kind in model.changeKind(of: field.id, to: kind) }
            }
            .onMove(perform: model.moveFields)
            .onDelete(perform: model.deleteFields)

            Menu {
                if !knownFieldNames.isEmpty {
                    Section("Existing Fields") {
                        ForEach(knownFieldNames, id: \.self) { name in
                            Button(name, systemImage: "arrow.down.right") { model.addField(name: name) }
                        }
                    }
                }
                Section("New Field") {
                    ForEach(CustomFieldValue.Kind.allCases, id: \.self) { kind in
                        Button(kind.title, systemImage: kind.systemImage) { model.addField(kind: kind) }
                    }
                }
            } label: {
                Label("Add Field", systemImage: "plus.circle.fill")
            }
        } header: {
            HStack {
                Text("Custom Fields")
                Spacer()
                if model.fields.count > 1 {
                    Button(fieldEditMode.isEditing ? "Done" : "Reorder") {
                        withAnimation { fieldEditMode = fieldEditMode.isEditing ? .inactive : .active }
                    }
                    .font(.footnote.weight(.semibold))
                    .textCase(nil)
                }
            }
        } footer: {
            if model.fields.contains(where: { !$0.isValid }) {
                Text("Each field needs a name (values up to 500 characters).")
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

    /// The type already on an edited item, even if the server no longer lists it.
    private var currentType: EntityType? {
        if case .edit(let entity) = model.mode { return entity.entityType }
        return store.entityTypes.first { $0.id == model.typeID }
    }

    /// Item types only: locations are picked in the Location row instead.
    /// A type deleted on the server stays selectable while editing so saving
    /// does not silently erase it.
    private var typeOptions: [EntityType] {
        var options = store.entityTypes.filter { !$0.isLocation }
        if let currentType, !options.contains(currentType) {
            options.append(currentType)
        }
        return options
    }

    @ViewBuilder private var photosSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Menu {
                        Button("Take Photo", systemImage: "camera") { showCamera = true }
                            .disabled(!CameraPicker.isAvailable)
                        Button("Choose from Library", systemImage: "photo.on.rectangle") {
                            showLibraryPicker = true
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "camera.fill").font(.title2)
                            Text("Add Photo").font(.caption)
                        }
                        .frame(width: 88, height: 88)
                        .background(.tint.opacity(0.12), in: .rect(cornerRadius: 12))
                    }

                    ForEach(model.remainingPhotos) { photo in
                        ExistingPhotoThumbnail(
                            entityID: model.entityID,
                            photo: photo,
                            isPrimary: photo.id == model.primaryPhotoID,
                            makePrimary: { model.makePrimary(photo.id) },
                            delete: { pendingDeletion = photo }
                        )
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
            if model.remainingPhotos.count > 1 {
                Text("The starred photo is the main one. Touch and hold a photo to change it or delete it.")
            }
        }
    }

    @ViewBuilder private var documentsSection: some View {
        Section {
            ForEach(model.remainingDocuments, id: \.kind) { group in
                ForEach(group.attachments) { attachment in
                    AttachmentRow(title: attachment.title, kind: group.kind, isPDF: attachment.isPDF, showsKind: true)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = attachment }
                        }
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = attachment }
                        }
                }
            }
            ForEach($model.newDocuments) { $document in
                NewDocumentRow(document: $document)
                .swipeActions {
                    Button("Remove", systemImage: "xmark", role: .destructive) { model.removeDocument(document) }
                }
            }
            Menu {
                Button("Choose from Files", systemImage: "folder") { showFileImporter = true }
                Button("Take Photo", systemImage: "camera") { showDocumentCamera = true }
                    .disabled(!CameraPicker.isAvailable)
                Button("Scan Document", systemImage: "doc.viewfinder") { showDocumentScanner = true }
                    .disabled(!DocumentScanner.isAvailable)
            } label: {
                Label("Add Document", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("Documents")
        } footer: {
            Text("Receipts, manuals and warranties (PDF or images). Choose the type of each new document.")
        }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else {
            if case .failure(let error) = result { model.errorMessage = error.localizedDescription }
            return
        }
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            model.addDocument(data: data, filename: url.lastPathComponent)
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

extension CustomFieldValue.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .text: "Text"
        case .number: "Number"
        case .boolean: "Yes / No"
        case .date: "Date"
        }
    }

    var systemImage: String {
        switch self {
        case .text: "textformat"
        case .number: "number"
        case .boolean: "switch.2"
        case .date: "calendar"
        }
    }
}

/// Name, type and a value control matching the type.
struct CustomFieldEditor: View {
    @Binding var field: ItemEditorModel.EditableField
    var suggestedValues: [String] = []
    var changeKind: (CustomFieldValue.Kind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Field Name", text: $field.name)
                    .font(.subheadline.weight(.semibold))
                Menu {
                    Picker("Type", selection: Binding(get: { field.value.kind }, set: changeKind)) {
                        ForEach(CustomFieldValue.Kind.allCases, id: \.self) { kind in
                            Label(kind.title, systemImage: kind.systemImage).tag(kind)
                        }
                    }
                } label: {
                    Image(systemName: field.value.kind.systemImage)
                        .frame(width: 30, height: 30)
                        .background(.tint.opacity(0.12), in: .circle)
                }
                .accessibilityLabel(Text("Type"))
            }
            valueControl
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var valueControl: some View {
        switch field.value {
        case .text(let text):
            TextField("Value", text: Binding(get: { text }, set: { field.value = .text($0) }), axis: .vertical)
                .lineLimit(1...4)
                .contextMenu {
                    if !suggestedValues.isEmpty {
                        Section("Existing Values") {
                            ForEach(suggestedValues, id: \.self) { value in
                                Button(value) { field.value = .text(value) }
                            }
                        }
                    }
                }
        case .number(let number):
            TextField("Value", value: Binding(get: { number }, set: { field.value = .number($0) }), format: .number)
                .keyboardType(.decimalPad)
        case .boolean(let value):
            Toggle(value ? "Yes" : "No", isOn: Binding(get: { value }, set: { field.value = .boolean($0) }))
        case .date(let day):
            DatePicker(
                "Date",
                selection: Binding(get: { day.date ?? .now }, set: { field.value = .date(CalendarDay(date: $0)) }),
                displayedComponents: .date
            )
        }
    }
}

/// A date that can be left empty: a toggle shows the date picker.
struct OptionalDatePicker: View {
    let title: LocalizedStringKey
    @Binding var day: CalendarDay?

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { day != nil },
            set: { day = $0 ? (day ?? .today()) : nil }
        ).animation())
        if let current = day {
            DatePicker(
                title,
                selection: Binding(get: { current.date ?? .now }, set: { day = CalendarDay(date: $0) }),
                displayedComponents: .date
            )
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// A document waiting to be uploaded, with its type picker.
struct NewDocumentRow: View {
    @Binding var document: ItemEditorModel.NewDocument

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: document.mimeType == "application/pdf" ? "doc.richtext" : document.kind.systemImage)
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(document.filename).lineLimit(1)
                Text(Int64(document.data.count), format: .byteCount(style: .file))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Type", selection: $document.kind) {
                ForEach(AttachmentKind.documents, id: \.self) { kind in
                    Label(kind.title, systemImage: kind.systemImage).tag(kind)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
    }
}

/// An existing photo in the editor: star for the main photo, menu to change it.
struct ExistingPhotoThumbnail: View {
    let entityID: UUID?
    let photo: Attachment
    let isPrimary: Bool
    let makePrimary: () -> Void
    let delete: () -> Void

    var body: some View {
        Group {
            if let entityID {
                ItemThumbnail(entityID: entityID, attachmentID: photo.id, cornerRadius: 12)
            } else {
                RoundedRectangle(cornerRadius: 12).fill(.tint.opacity(0.12))
            }
        }
        .frame(width: 88, height: 88)
        .overlay(alignment: .bottomLeading) {
            if isPrimary {
                Image(systemName: "star.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.yellow)
                    .padding(5)
                    .background(.black.opacity(0.55), in: .circle)
                    .padding(4)
                    .accessibilityLabel(Text("Main Photo"))
            }
        }
        .contextMenu {
            Button("Make Main Photo", systemImage: "star", action: makePrimary).disabled(isPrimary)
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
        }
        .onTapGesture(perform: makePrimary)
        .accessibilityAddTraits(isPrimary ? .isSelected : [])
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
                    .disabledWhenOffline()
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

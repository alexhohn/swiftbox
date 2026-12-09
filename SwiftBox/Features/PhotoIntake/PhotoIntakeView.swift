import HomeboxKit
import PhotosUI
import SwiftUI

/// Take or pick photos, let Apple Intelligence list the objects, review them,
/// then create the items in one go.
struct PhotoIntakeView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var model: PhotoIntakeModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false

    init(locationID: UUID?) {
        _model = State(initialValue: PhotoIntakeModel(locationID: locationID))
    }

    private var itemTypes: [EntityType] { store.entityTypes.filter { !$0.isLocation } }
    /// `nil` when neither Apple Intelligence nor demo mode can analyze.
    private var analyzer: (any PhotoIntakeAnalyzer)? { PhotoIntake.analyzer(isDemo: session.isDemo) }

    var body: some View {
        NavigationStack {
            Form {
                if analyzer == nil {
                    Section {
                        Label {
                            Text(PhotoIntake.availability.explanation)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                        }
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("photoIntake.unavailable")
                    }
                }
                if let message = model.errorMessage {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                switch model.phase {
                case .choosingPhotos, .analyzing:
                    photosSection
                    locationSection
                    analyzeSection
                case .reviewing:
                    locationSection
                    reviewSection
                    Section {
                        Toggle("Attach the photo to each item", isOn: $model.attachPhotos)
                        Button("Back to Photos", systemImage: "arrow.uturn.backward") { model.startOver() }
                    }
                }
                if let diagnostics = model.diagnostics, model.phase != .analyzing {
                    diagnosticsSection(diagnostics)
                }
            }
            .navigationTitle("Add from Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if model.phase == .reviewing {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add \(model.includedRows.count)") { save() }
                            .disabled(model.includedRows.isEmpty || model.isSaving)
                            .accessibilityIdentifier("photoIntake.add")
                    }
                }
            }
            .interactiveDismissDisabled(model.phase != .choosingPhotos || model.isSaving)
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { model.addPhoto($0) }
                    .ignoresSafeArea()
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    for item in items {
                        guard let data = try? await item.loadTransferable(type: Data.self),
                              let image = UIImage(data: data)
                        else { continue }
                        model.addPhoto(image)
                    }
                    pickerItems = []
                }
            }
        }
    }

    // MARK: Sections

    private var photosSection: some View {
        Section {
            if !model.photos.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(model.photos) { photo in
                            thumbnail(photo)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }
            if model.canAddPhotos {
                if CameraPicker.isAvailable {
                    Button("Take Photo", systemImage: "camera") { showCamera = true }
                }
                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: PhotoIntake.maxPhotos - model.photos.count,
                    matching: .images
                ) {
                    Label("Choose from Library", systemImage: "photo.on.rectangle")
                }
                .accessibilityIdentifier("photoIntake.library")
            }
        } header: {
            Text("Photos")
        } footer: {
            Text("Up to \(PhotoIntake.maxPhotos) photos of the same shelf, box or drawer. Close, well-lit photos give better results.")
        }
        .disabled(model.phase == .analyzing)
    }

    private func thumbnail(_ photo: PhotoIntakeModel.Photo) -> some View {
        ZStack(alignment: .topTrailing) {
            if let image = UIImage(data: photo.jpegData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 88, height: 88)
                    .clipShape(.rect(cornerRadius: 10))
                    .accessibilityLabel("Photo")
            }
            Button {
                model.removePhoto(photo)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.6))
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .padding(4)
            .accessibilityLabel("Remove Photo")
        }
    }

    private var locationSection: some View {
        Section {
            NavigationLink {
                LocationPickerView(selection: $model.locationID)
            } label: {
                LabeledContent("Location") {
                    Text(locationName)
                        .foregroundStyle(model.locationID == nil ? .secondary : .primary)
                }
            }
        } footer: {
            Text("All the items found are added to this location.")
        }
        .disabled(model.phase == .analyzing || model.isSaving)
    }

    private var analyzeSection: some View {
        Section {
            Button {
                analyze()
            } label: {
                HStack {
                    Label("Find Items", systemImage: "sparkles")
                    Spacer()
                    if model.phase == .analyzing { ProgressView() }
                }
            }
            .disabled(!model.canAnalyze || analyzer == nil)
            .accessibilityIdentifier("photoIntake.analyze")
        } footer: {
            Text(PhotoIntake.availability.explanation)
        }
    }

    private var reviewSection: some View {
        Section {
            ForEach(model.rows) { row in
                reviewRow(binding(for: row))
            }
        } header: {
            Text("Items Found")
        } footer: {
            Text("Check each item before adding it: Apple Intelligence can miss objects or get them wrong.")
        }
        .disabled(model.isSaving)
    }

    /// A row found by its id, not its position: a control that SwiftUI
    /// refreshes after the row left the list reads the last known value
    /// instead of an index that no longer exists.
    private func binding(for row: PhotoIntakeModel.Row) -> Binding<PhotoIntakeModel.Row> {
        let model = model
        return Binding(
            get: { model.rows.first { $0.id == row.id } ?? row },
            set: { newValue in
                guard let index = model.rows.firstIndex(where: { $0.id == row.id }) else { return }
                model.rows[index] = newValue
            }
        )
    }

    private func reviewRow(_ binding: Binding<PhotoIntakeModel.Row>) -> some View {
        let row = binding.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Keep", isOn: binding.isIncluded)
                    .labelsHidden()
                    .accessibilityLabel(Text("Keep \(row.name)"))
                TextField("Name", text: binding.name)
                    .font(.headline)
            }
            if row.isIncluded {
                TextField("Description", text: binding.description, axis: .vertical)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Stepper(value: binding.quantity, in: 1...999) {
                    Text("Quantity: \(row.quantity)")
                }
                Picker("Item Type", selection: binding.typeID) {
                    Text("Default").tag(nil as UUID?)
                    ForEach(itemTypes) { type in
                        Label(type.name, systemImage: type.displayIcon).tag(type.id as UUID?)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// The last analysis in plain text, to copy into a bug report.
    private func diagnosticsSection(_ diagnostics: PhotoIntakeDiagnostics) -> some View {
        Section {
            DisclosureGroup("Diagnostics") {
                Text(verbatim: diagnostics.report)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Button("Copy Diagnostics", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = diagnostics.report
                }
            }
            .accessibilityIdentifier("photoIntake.diagnostics")
        } footer: {
            Text("Includes the names of the objects found. Nothing is sent unless you paste it somewhere.")
        }
    }

    private var locationName: String {
        guard let id = model.locationID else { return String(localized: "None") }
        let path = store.locations.path(to: id)
        return path.isEmpty ? String(localized: "Unknown") : path.joined(separator: " › ")
    }

    // MARK: Actions

    private func analyze() {
        guard let analyzer else {
            model.errorMessage = PhotoIntakeError.unavailable.errorDescription
            return
        }
        Task { await model.analyze(with: analyzer, itemTypes: itemTypes) }
    }

    private func save() {
        guard let api = session.api else { return }
        model.errorMessage = nil
        Task {
            do {
                let result = try await model.save(api: api)
                await store.didChange(api: api)
                if result.failedPhotos > 0 {
                    session.toast = String(localized: "\(result.created) item(s) added, but \(result.failedPhotos) photo(s) could not be sent.")
                }
                dismiss()
            } catch let error as PhotoIntakeSaveError {
                await store.didChange(api: api)
                model.errorMessage = error.localizedDescription
            } catch {
                model.errorMessage = await session.message(for: error)
            }
        }
    }
}

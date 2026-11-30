import HomeboxKit
import SwiftUI

/// Settings › Item Templates. Templates live on the Homebox server; this
/// screen lists them and creates items from their defaults.
struct TemplatesView: View {
    @Environment(SessionModel.self) private var session
    @State private var templates: [EntityTemplateSummary] = []
    @State private var detail: EntityTemplate?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        List {
            if isLoading {
                ProgressView()
            } else if templates.isEmpty {
                ContentUnavailableView(
                    "No Templates", systemImage: "doc.text",
                    description: Text("Create templates on your Homebox server to use them here.")
                )
            } else {
                ForEach(templates) { template in
                    Button {
                        Task { await open(template) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(template.name).foregroundStyle(.primary)
                            if !template.description.isEmpty {
                                Text(template.description).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Item Templates")
        .task { await load() }
        .refreshable { await load() }
        .navigationDestination(item: $detail) { template in
            TemplateDetailView(template: template)
        }
        .alert(
            "Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private func load() async {
        var result: [EntityTemplateSummary] = []
        let message = await session.run { result = try await $0.itemTemplates() }
        isLoading = false
        if let message {
            errorMessage = message
        } else {
            templates = result
        }
    }

    private func open(_ summary: EntityTemplateSummary) async {
        var template: EntityTemplate?
        let message = await session.run { template = try await $0.itemTemplate(id: summary.id) }
        if let message {
            errorMessage = message
        } else if let template {
            detail = template
        }
    }
}

/// One template: its defaults, custom fields and a "Create Item" action.
struct TemplateDetailView: View {
    let template: EntityTemplate

    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var creating = false
    @State private var createdName: String?
    @State private var errorMessage: String?

    private var hasDefaultTags: Bool { !template.defaultTags.isEmpty }

    var body: some View {
        Form {
            Section("Template") {
                LabeledContent("Description", value: template.description.isEmpty ? "—" : template.description)
                if !template.notes.isEmpty {
                    LabeledContent("Notes", value: template.notes)
                }
            }
            Section("Defaults") {
                labeled("Name", template.defaultName)
                labeled("Description", template.defaultDescription)
                labeled("Manufacturer", template.defaultManufacturer)
                labeled("Model Number", template.defaultModelNumber)
                if let quantity = template.defaultQuantity {
                    LabeledContent("Quantity", value: String(quantity))
                }
                labeled("Location", template.defaultLocation?.name)
                if hasDefaultTags {
                    LabeledContent("Tags", value: template.defaultTags.map(\.name).joined(separator: ", "))
                }
                labeled("Warranty Details", template.defaultWarrantyDetails)
                if template.defaultInsured {
                    Text("Insured")
                }
                if template.defaultLifetimeWarranty {
                    Text("Lifetime Warranty")
                }
            }
            if !template.fields.isEmpty {
                Section("Custom Fields") {
                    ForEach(template.fields, id: \.name) { field in
                        LabeledContent(field.name, value: Self.value(of: field))
                    }
                }
            }
            Section("Included") {
                if template.includePurchaseFields { Text("Purchase Fields") }
                if template.includeSoldFields { Text("Sold Fields") }
                if template.includeWarrantyFields { Text("Warranty Fields") }
            }
            Section {
                Button("Create Item", systemImage: "plus") { creating = true }
                    .disabledWhenOffline()
            }
        }
        .navigationTitle(template.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $creating) {
            TemplateItemView(template: template) { createdName = $0.name }
        }
        .alert(
            "Item Created", isPresented: Binding(get: { createdName != nil }, set: { if !$0 { createdName = nil } }),
            presenting: createdName
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { name in
            Text("Created “\(name)”")
        }
        .alert(
            "Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private func labeled(_ title: String, _ value: String?) -> some View {
        LabeledContent(title, value: (value?.isEmpty == false ? value : nil) ?? "—")
    }

    private static func value(of field: TemplateField) -> String {
        if !field.textValue.isEmpty { return field.textValue }
        if let number = field.numberValue { return String(number) }
        if let boolean = field.booleanValue { return boolean ? "true" : "false" }
        return field.timeValue ?? "—"
    }
}

/// Minimal item creation form using the template's suggested values.
struct TemplateItemView: View {
    let template: EntityTemplate
    var onCreated: (Entity) -> Void

    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var description: String
    @State private var quantity: Double
    @State private var locationID: UUID?
    @State private var tagIDs: Set<UUID>
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(template: EntityTemplate, onCreated: @escaping (Entity) -> Void) {
        self.template = template
        self.onCreated = onCreated
        _name = State(initialValue: template.defaultName ?? template.name)
        _description = State(initialValue: template.defaultDescription ?? "")
        _quantity = State(initialValue: template.defaultQuantity ?? 1)
        _locationID = State(initialValue: template.defaultLocation?.id)
        _tagIDs = State(initialValue: Set(template.defaultTags.map(\.id)))
    }

    private var locationName: String? {
        guard let locationID else { return nil }
        return store.locations.locationRows.first { $0.id == locationID }?.name
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Item") {
                    TextField("Name", text: $name)
                    TextField("Description", text: $description, axis: .vertical)
                    TextField("Quantity", value: $quantity, format: .number)
                        .keyboardType(.numberPad)
                }
                Section("Placement") {
                    NavigationLink {
                        LocationPickerView(selection: $locationID)
                    } label: {
                        LabeledContent("Location", value: locationName ?? "None")
                    }
                    NavigationLink {
                        TagPickerView(selection: $tagIDs)
                    } label: {
                        LabeledContent("Tags", value: tagIDs.isEmpty ? "None" : "\(tagIDs.count)")
                    }
                }
            }
            .navigationTitle("Create Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { Task { await create() } }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || locationID == nil || isSaving)
                }
            }
            .alert(
                "Could Not Save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                presenting: errorMessage
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
        }
    }

    private func create() async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let locationID, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let creation = TemplateItemCreation(
            name: trimmed, parentId: locationID, description: description.isEmpty ? nil : description,
            quantity: quantity, tagIds: Array(tagIDs)
        )
        var created: Entity?
        let message = await session.run { api in
            created = try await api.createItem(from: template.id, creation: creation)
            await store.didChange(api: api)
        }
        if let message {
            errorMessage = message
        } else if let created {
            onCreated(created)
            dismiss()
        }
    }
}

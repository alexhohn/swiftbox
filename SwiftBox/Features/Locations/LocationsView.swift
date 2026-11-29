import HomeboxKit
import SwiftUI

/// "Locations" tab: nested locations with item counts.
struct LocationsView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var showNewLocation = false

    private var tree: [LocationNode] { LocationNode.tree(from: store.locations) }

    var body: some View {
        NavigationStack {
            List {
                OutlineGroup(tree, children: \.children) { node in
                    NavigationLink(value: Route.location(node.id)) {
                        LocationRow(name: node.name, itemCount: node.itemCount)
                    }
                }
            }
            .overlay { overlay }
            .navigationTitle("Locations")
            .inventoryDestinations()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Location", systemImage: "plus") { showNewLocation = true }
                        .disabled(!store.hasLoaded)
                }
            }
            .sheet(isPresented: $showNewLocation) {
                LocationEditorView(parentID: nil)
            }
            .refreshable { await load() }
        }
    }

    private func load() async {
        if let message = await session.run({ try await store.load(api: $0) }) {
            store.errorMessage = message
        }
    }

    @ViewBuilder private var overlay: some View {
        if tree.isEmpty {
            if let message = store.errorMessage {
                ContentUnavailableView {
                    Label("Cannot Load Locations", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else if !store.hasLoaded {
                ProgressView()
            } else {
                ContentUnavailableView(
                    "No Locations",
                    systemImage: "mappin.and.ellipse",
                    description: Text("Tap + to create a room, a shelf or a box.")
                )
            }
        }
    }
}

struct LocationRow: View {
    let name: String
    let itemCount: Int

    var body: some View {
        HStack {
            Label(name, systemImage: "mappin.and.ellipse")
            Spacer()
            Text(itemCount, format: .number)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("\(itemCount) items"))
        }
    }
}

/// Items stored in a location (and its sub-locations).
struct LocationDetailView: View {
    let id: UUID
    @Environment(InventoryStore.self) private var store
    @State private var showEditor = false
    @State private var showNewLocation = false

    private var name: String { store.locations[id]?.name ?? "" }

    var body: some View {
        ItemsList(locationScope: .subtree(id)) {
            let path = store.locations.path(to: id)
            if path.count > 1 {
                Text(path.dropLast().joined(separator: " › "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            let children = store.locations.childLocations(of: id)
            if !children.isEmpty {
                Section("Sub-locations") {
                    ForEach(children) { child in
                        NavigationLink(value: Route.location(child.id)) {
                            LocationRow(name: child.name, itemCount: store.locations.itemCount(in: child.id))
                        }
                    }
                }
            }
        }
        .navigationTitle(name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Add", systemImage: "plus") {
                    Button("Add Item Here", systemImage: "shippingbox") { showEditor = true }
                    Button("New Sub-location", systemImage: "mappin.and.ellipse") { showNewLocation = true }
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            ItemEditorView(mode: .create(locationID: id))
        }
        .sheet(isPresented: $showNewLocation) {
            LocationEditorView(parentID: id)
        }
    }
}

/// Sheet to create a location.
struct LocationEditorView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model: LocationEditorModel
    var onSave: (Entity) -> Void

    init(parentID: UUID?, onSave: @escaping (Entity) -> Void = { _ in }) {
        _model = State(initialValue: LocationEditorModel(parentID: parentID))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $model.name)
                        .font(.headline)
                    NavigationLink {
                        LocationPickerView(selection: $model.parentID)
                    } label: {
                        LabeledContent("Inside") {
                            Text(parentName)
                                .foregroundStyle(model.parentID == nil ? .secondary : .primary)
                        }
                    }
                }
                Section("Description") {
                    TextField("Description", text: $model.description, axis: .vertical)
                        .lineLimit(2...6)
                }
                if let message = model.errorMessage {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("New Location")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(model.isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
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
        }
    }

    private var parentName: String {
        guard let id = model.parentID else { return String(localized: "None (top level)") }
        return store.locations.path(to: id).joined(separator: " › ")
    }

    private func save() {
        guard let api = session.api else { return }
        model.errorMessage = nil
        Task {
            do {
                let created = try await model.save(api: api, locationTypeID: store.locationTypeID)
                await store.didChange(api: api)
                onSave(created)
                dismiss()
            } catch {
                model.errorMessage = await session.message(for: error)
            }
        }
    }
}

#if DEBUG
#Preview("Locations") {
    LocationsView().previewEnvironment()
}
#endif

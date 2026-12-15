import HomeboxKit
import SwiftUI

/// "Locations" tab: nested locations with item counts.
struct LocationsView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @Environment(AddSheetPresenter.self) private var presenter

    @Environment(\.horizontalSizeClass) private var sizeClass
    /// iPad: the location shown next to the tree.
    @State private var selection: Route?
    /// Wide iPad: the middle column of the app's 3-column split view, which
    /// owns the selection.
    var splitSelection: Binding<Route?>? = nil

    private var tree: [LocationNode] { LocationNode.tree(from: store.locations) }

    var body: some View {
        if let splitSelection {
            content(selection: splitSelection)
        } else if sizeClass == .regular {
            InventorySplitView(selection: $selection, placeholder: "Select a location") {
                content(selection: $selection)
            }
        } else {
            NavigationStack {
                content(selection: nil)
                    .inventoryDestinations()
            }
        }
    }

    /// `selection` is set in a split view (iPad), nil in a navigation stack (iPhone).
    private func content(selection: Binding<Route?>?) -> some View {
        Group {
            if let selection {
                List(selection: selection) { rows }
            } else {
                List { rows }
            }
        }
        .overlay { overlay }
        .statusBanners()
        .navigationTitle("Locations")
        .toolbar {
            ToolbarItem(id: "locations.add", placement: .primaryAction) {
                Button("New Location", systemImage: "plus") { presenter.presentAdd(for: .locations) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(!store.hasLoaded)
                    .disabledWhenOffline()
            }
        }
        .refreshable { await load() }
    }

    private var rows: some View {
        OutlineGroup(tree, children: \.children) { node in
            NavigationLink(value: Route.location(node.id)) {
                LocationRow(name: node.name, itemCount: node.itemCount)
            }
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
    @Environment(AddSheetPresenter.self) private var presenter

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
            ToolbarItem(id: "location.add", placement: .primaryAction) {
                Menu("Add", systemImage: "plus") {
                    Button("Add Item Here", systemImage: "shippingbox") { presenter.present(.item(locationID: id)) }
                    Button("New Sub-location", systemImage: "mappin.and.ellipse") { presenter.present(.location(parentID: id)) }
                }
                .disabledWhenOffline()
            }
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
                OfflineEditingNotice()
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
                            .disabledWhenOffline()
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

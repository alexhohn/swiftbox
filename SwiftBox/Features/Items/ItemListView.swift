import HomeboxKit
import SwiftUI

/// "Items" tab: searchable list with quick filters by root location.
struct ItemListView: View {
    @Environment(InventoryStore.self) private var store
    @State private var rootFilter: UUID?
    @State private var showEditor = false

    var body: some View {
        NavigationStack {
            ItemsList(locationScope: rootFilter.map { .subtree($0) } ?? .everywhere) {
                if !store.locations.roots.isEmpty {
                    LocationFilterBar(selection: $rootFilter, roots: store.locations.roots)
                }
            }
            .navigationTitle("Items")
            .inventoryDestinations()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // TODO: barcode / QR scanning (VisionKit DataScannerViewController).
                    Button("Scan", systemImage: "barcode.viewfinder") {}
                        .disabled(true)
                        .help("Scanning arrives in a later version")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Item", systemImage: "plus") { showEditor = true }
                }
            }
            .sheet(isPresented: $showEditor) {
                ItemEditorView(mode: .create(locationID: nil))
            }
        }
    }
}

/// Which locations an item list covers.
enum LocationScope: Equatable {
    case everywhere
    /// A location and all its sub-locations.
    case subtree(UUID)
}

/// Reusable searchable item list, used by the Items tab and location screens.
struct ItemsList<Header: View>: View {
    var locationScope: LocationScope
    @ViewBuilder var header: () -> Header

    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var model = ItemListModel()
    @State private var search = ""

    private var filter: ItemListModel.Filter {
        var filter = ItemListModel.Filter(search: search, itemTypeIDs: store.itemTypeIDs)
        if case .subtree(let id) = locationScope {
            filter.locationIDs = store.locations.locationIDs(inSubtreeOf: id)
            if filter.locationIDs.isEmpty { filter.locationIDs = [id] }
        }
        return filter
    }

    var body: some View {
        List {
            header()
            ForEach(model.items) { item in
                NavigationLink(value: Route.item(item.id)) {
                    ItemRow(item: item, path: store.path(for: item))
                }
                .task {
                    if item.id == model.items.last?.id {
                        await report(session.run { try await model.loadMore(api: $0) })
                    }
                }
            }
            if model.isLoading && !model.items.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .listStyle(.plain)
        .overlay { overlay }
        .searchable(text: $search, prompt: "Search items")
        .task(id: TaskKey(filter: filter, revision: store.revision)) {
            if !search.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            await reload()
        }
        .refreshable {
            if let api = session.api { try? await store.load(api: api) }
            await reload()
        }
    }

    private struct TaskKey: Equatable {
        var filter: ItemListModel.Filter
        var revision: Int
    }

    private func reload() async {
        let filter = filter
        await report(session.run { try await model.reload(api: $0, filter: filter) })
    }

    private func report(_ message: String?) {
        if let message { model.errorMessage = message }
    }

    @ViewBuilder private var overlay: some View {
        if model.items.isEmpty {
            if let message = model.errorMessage {
                ContentUnavailableView {
                    Label("Cannot Load Items", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Retry") { Task { await reload() } }
                        .buttonStyle(.borderedProminent)
                }
            } else if !model.hasLoaded {
                ProgressView()
            } else if !search.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                ContentUnavailableView(
                    "No Items",
                    systemImage: "shippingbox",
                    description: Text("Tap + to add your first item.")
                )
            }
        }
    }
}

/// Horizontal chips: "All" plus one per root location.
struct LocationFilterBar: View {
    @Binding var selection: UUID?
    let roots: [LocationIndex.Node]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: Text("All"), isSelected: selection == nil) { selection = nil }
                ForEach(roots) { root in
                    chip(title: Text(root.name), isSelected: selection == root.id) {
                        selection = selection == root.id ? nil : root.id
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private func chip(title: Text, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) { title.font(.subheadline.weight(.medium)) }
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        if isSelected {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered).tint(.secondary)
        }
    }
}

struct ItemRow: View {
    let item: EntitySummary
    let path: String?

    var body: some View {
        HStack(spacing: 12) {
            ItemThumbnail(entityID: item.id, attachmentID: item.thumbnailId ?? item.imageId)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body)
                    .lineLimit(1)
                if let path {
                    Text(path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(Formatting.quantity(item.quantity))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Square photo thumbnail with a placeholder icon.
struct ItemThumbnail: View {
    @Environment(SessionModel.self) private var session
    let entityID: UUID
    let attachmentID: UUID?
    var cornerRadius: CGFloat = 10

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(.tint.opacity(0.12))
            if let attachmentID, let url = session.attachmentURL(entityID: entityID, attachmentID: attachmentID) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .clipShape(shape)
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Image(systemName: "shippingbox")
            .font(.title3)
            .foregroundStyle(.tint)
    }
}

#if DEBUG
#Preview("Items") {
    ItemListView().previewEnvironment()
}

#Preview("Items: empty") {
    ItemListView().previewEnvironment(MockInventoryAPI(items: []))
}
#endif

import HomeboxKit
import SwiftUI

/// "Items" tab: searchable list with quick filters by root location.
struct ItemListView: View {
    @Environment(InventoryStore.self) private var store
    @Environment(AddSheetPresenter.self) private var presenter
    @Environment(SessionModel.self) private var session
    @State private var rootFilter: UUID?
    @State private var tagFilter: UUID?
    @State private var warrantyFilter = false
    @State private var search = ""
    @State private var path: [Route] = []
    /// iPad: the item or location shown next to the list.
    @State private var selection: Route?
    /// Wide iPad: the middle column of the app's 3-column split view, which
    /// owns the selection.
    var splitSelection: Binding<Route?>? = nil
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showScanner = false
    @State private var isResolving = false
    @State private var scanMessage: String?

    var body: some View {
        Group {
            if let splitSelection {
                content(selection: splitSelection)
            } else if sizeClass == .regular {
                // iPad: list on the left, the selected item on the right.
                InventorySplitView(selection: $selection, placeholder: "Select an item") {
                    content(selection: $selection)
                }
            } else {
                NavigationStack(path: $path) {
                    content(selection: nil)
                        .inventoryDestinations()
                }
            }
        }
        .sheet(isPresented: $showScanner) {
            ScannerView { code in Task { await open(code) } }
        }
        .alert(
            "Scan",
            isPresented: Binding(get: { scanMessage != nil }, set: { if !$0 { scanMessage = nil } }),
            presenting: scanMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    /// The list with its filters and toolbar. `selection` is set in a split
    /// view (iPad), nil in a navigation stack (iPhone).
    private func content(selection: Binding<Route?>?) -> some View {
        Group {
            if warrantyFilter {
                ExpiringWarrantyList(isOn: $warrantyFilter, selection: selection)
            } else {
                ItemsList(locationScope: rootFilter.map { .subtree($0) } ?? .everywhere, tagFilter: $tagFilter, search: $search, selection: selection) {
                    if !store.locations.roots.isEmpty {
                        LocationFilterBar(selection: $rootFilter, roots: store.locations.roots)
                    }
                    TagFilterBar(selection: $tagFilter, tags: store.sortedTags, warrantyFilter: $warrantyFilter)
                }
            }
        }
        .statusBanners()
        .navigationTitle("Items")
        .toolbar {
            ToolbarItem(id: "items.scan", placement: .topBarLeading) {
                Button("Scan", systemImage: "qrcode.viewfinder") { showScanner = true }
                    .disabled(isResolving)
            }
            ToolbarItem(id: "items.add", placement: .primaryAction) {
                Button("Add Item", systemImage: "plus") { presenter.presentAdd(for: .items) }
                    .keyboardShortcut("n", modifiers: .command)
                    .disabledWhenOffline()
            }
        }
        .overlay {
            if isResolving {
                ProgressView("Looking up…")
                    .padding()
                    .glassBackground(in: .rect(cornerRadius: 16))
            }
        }
    }
}

extension ItemListView {
    /// Opens what a scanned code points to.
    private func open(_ code: ScannedCode) async {
        isResolving = true
        defer { isResolving = false }
        var outcome: ScanOutcome?
        if let message = await session.run({ outcome = try await ScanResolver.resolve(code, api: $0) }) {
            scanMessage = message
            return
        }
        switch outcome {
        case .open(let route):
            if let splitSelection {
                splitSelection.wrappedValue = route
            } else if sizeClass == .regular {
                selection = route
            } else {
                path = [route]
            }
        case .createItem(let barcode):
            // Let the scanner sheet finish closing before presenting the editor.
            try? await Task.sleep(for: .milliseconds(400))
            presenter.present(.item(locationID: nil, barcode: barcode))
        case .showMatches(let barcode):
            rootFilter = nil
            tagFilter = nil
            warrantyFilter = false
            search = barcode
            scanMessage = String(localized: "Several items contain this barcode. Here are the matches.")
        case .message(let message):
            scanMessage = message
        case nil:
            break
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
    /// Tag filter set from the chips or from a search suggestion.
    var tagFilter: Binding<UUID?> = .constant(nil)
    /// Search shared with the parent (e.g. after a barcode scan).
    var search: Binding<String>? = nil
    /// Set when the list drives a split view (iPad): rows select instead of pushing.
    var selection: Binding<Route?>? = nil
    @ViewBuilder var header: () -> Header

    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var model = ItemListModel()
    @State private var ownSearch = ""

    private var activeSearch: Binding<String> { search ?? $ownSearch }

    private var filter: ItemListModel.Filter {
        var filter = ItemListModel.Filter(search: activeSearch.wrappedValue, itemTypeIDs: store.itemTypeIDs)
        if let tag = tagFilter.wrappedValue { filter.tagIDs = [tag] }
        if case .subtree(let id) = locationScope {
            filter.locationIDs = store.locations.locationIDs(inSubtreeOf: id)
            if filter.locationIDs.isEmpty { filter.locationIDs = [id] }
        }
        return filter
    }

    var body: some View {
        Group {
            if let selection {
                List(selection: selection) { rows }
            } else {
                List { rows }
            }
        }
        .listStyle(.plain)
        .overlay { overlay }
        .searchable(text: activeSearch, prompt: "Search items")
        .searchSuggestions {
            // The server already matches tag names in the search; these
            // suggestions turn a tag name into an exact tag filter.
            ForEach(TagSearch.suggestions(for: activeSearch.wrappedValue, in: store.tags)) { tag in
                Button {
                    tagFilter.wrappedValue = tag.id
                    activeSearch.wrappedValue = ""
                } label: {
                    Label(tag.name, systemImage: "tag")
                }
            }
        }
        .task(id: TaskKey(filter: filter, revision: store.revision, inventory: session.connectivity.inventoryRevision)) {
            if !activeSearch.wrappedValue.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            await reload()
        }
        .refreshable {
            if let api = session.api { try? await store.load(api: api) }
            await reload()
        }
    }

    @ViewBuilder private var rows: some View {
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

    private struct TaskKey: Equatable {
        var filter: ItemListModel.Filter
        var revision: Int
        /// Bumped when queued offline quantities reach the server.
        var inventory: Int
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
            } else if !activeSearch.wrappedValue.isEmpty {
                ContentUnavailableView.search(text: activeSearch.wrappedValue)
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

/// Tag chips: "All tags" plus one per tag, single selection.
struct TagFilterBar: View {
    @Binding var selection: UUID?
    let tags: [Tag]
    /// "Warranty ending soon" chip, first in the row.
    @Binding var warrantyFilter: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                WarrantyFilterChip(isOn: $warrantyFilter)
                ForEach(tags) { tag in
                    let isSelected = selection == tag.id
                    Button {
                        selection = isSelected ? nil : tag.id
                    } label: {
                        Label(tag.name, systemImage: isSelected ? "tag.fill" : "tag")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .tint(Color(hex: tag.color) ?? .accentColor)
                    .modifier(ChipStyle(isSelected: isSelected))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 4)
        }
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

struct WarrantyFilterChip: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Label("Warranty Ending Soon", systemImage: isOn ? "exclamationmark.shield.fill" : "exclamationmark.shield")
                .font(.subheadline.weight(.medium))
                .symbolRenderingMode(.monochrome)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(.orange)
        .modifier(ChipStyle(isSelected: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Items whose warranty ends within 30 days, soonest first.
struct ExpiringWarrantyList: View {
    @Binding var isOn: Bool
    /// Set when the list drives a split view (iPad).
    var selection: Binding<Route?>? = nil
    @Environment(SessionModel.self) private var session
    @State private var model = WarrantyReminderModel()
    private let today = CalendarDay.today()

    @ViewBuilder private var rows: some View {
        HStack {
            WarrantyFilterChip(isOn: $isOn)
            Spacer()
        }
        .padding(.horizontal)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)

        ForEach(model.rows) { row in
            NavigationLink(value: Route.item(row.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.name)
                    if let end = row.expires {
                        let left = WarrantyReminderModel.daysLeft(until: end, today: today)
                        Text(left == 0 ? String(localized: "Last day today") : String(localized: "\(left) days left"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                        + Text(" · ") .font(.caption).foregroundStyle(.secondary)
                        + Text(end.date ?? .now, format: .dateTime.day().month(.wide).year())
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var body: some View {
        Group {
            if let selection {
                List(selection: selection) { rows }
            } else {
                List { rows }
            }
        }
        .listStyle(.plain)
        .overlay {
            if model.rows.isEmpty {
                if let message = model.errorMessage {
                    ContentUnavailableView {
                        Label("Cannot Load Items", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Retry") { Task { await load() } }.buttonStyle(.borderedProminent)
                    }
                } else if !model.hasLoaded {
                    ProgressView()
                } else {
                    ContentUnavailableView(
                        "No Warranty Ending Soon",
                        systemImage: "checkmark.shield",
                        description: Text("No warranty ends in the next 30 days.")
                    )
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        if let message = await session.run({ try await model.load(api: $0) }) {
            model.errorMessage = message
        }
    }
}

private struct ChipStyle: ViewModifier {
    let isSelected: Bool
    func body(content: Content) -> some View {
        if isSelected { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
    }
}

enum TagSearch {
    /// Tags whose name contains the search text, best matches first.
    static func suggestions(for search: String, in tags: [Tag], limit: Int = 5) -> [Tag] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        return tags
            .filter { $0.name.localizedStandardContains(text) }
            .sorted { lhs, rhs in
                let l = lhs.name.lowercased().hasPrefix(text.lowercased())
                let r = rhs.name.lowercased().hasPrefix(text.lowercased())
                if l != r { return l }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            .prefix(limit)
            .map { $0 }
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
            if let attachmentID {
                CachedAttachmentImage(entityID: entityID, attachmentID: attachmentID) {
                    placeholder
                } failure: {
                    placeholder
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

import HomeboxKit
import SwiftUI

@MainActor
@Observable
final class ItemListModel {
    private(set) var items: [EntitySummary] = []
    private(set) var total = 0
    private(set) var isLoading = false
    var errorMessage: String?

    private let pageSize = 50
    private var page = 1
    private var currentSearch = ""

    var canLoadMore: Bool { items.count < total }

    func reload(client: APIClient, search: String) async throws {
        currentSearch = search
        page = 1
        isLoading = true
        defer { isLoading = false }
        let result = try await client.entities(EntityQuery(search: search, page: page, pageSize: pageSize))
        guard search == currentSearch else { return } // a newer search started
        items = result.items
        total = result.total
        errorMessage = nil
    }

    func loadMore(client: APIClient) async throws {
        guard canLoadMore, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let result = try await client.entities(EntityQuery(search: currentSearch, page: page + 1, pageSize: pageSize))
        page += 1
        items += result.items
        total = result.total
    }
}

struct ItemListView: View {
    @Environment(SessionModel.self) private var session
    @State private var model = ItemListModel()
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.items) { item in
                    NavigationLink(value: item.id) {
                        ItemRow(item: item)
                    }
                    .task {
                        if item.id == model.items.last?.id { await run { try await model.loadMore(client: $0) } }
                    }
                }
                if model.isLoading && !model.items.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
            }
            .overlay { overlay }
            .navigationTitle("Items")
            .navigationDestination(for: UUID.self) { ItemDetailView(id: $0) }
            .searchable(text: $search, prompt: "Search items")
            .task(id: search) {
                if !search.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
                guard !Task.isCancelled else { return }
                await run { try await model.reload(client: $0, search: search) }
            }
            .refreshable { await run { try await model.reload(client: $0, search: search) } }
        }
    }

    @ViewBuilder private var overlay: some View {
        if let message = model.errorMessage, model.items.isEmpty {
            ContentUnavailableView {
                Label("Cannot Load Items", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Retry") { Task { await run { try await model.reload(client: $0, search: search) } } }
            }
        } else if model.items.isEmpty && model.isLoading {
            ProgressView()
        } else if model.items.isEmpty && !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else if model.items.isEmpty {
            ContentUnavailableView("No Items", systemImage: "shippingbox", description: Text("Items you add in Homebox appear here."))
        }
    }

    private func run(_ operation: (APIClient) async throws -> Void) async {
        guard let client = session.client else { return }
        do {
            try await operation(client)
        } catch is CancellationError {
        } catch HomeboxError.unauthorized {
            await session.handleUnauthorized()
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }
}

struct ItemRow: View {
    let item: EntitySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(item.name).font(.body)
                Spacer()
                if item.quantity != 1 {
                    Text(item.quantity, format: .number).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            HStack(spacing: 6) {
                if let parent = item.parent {
                    Label(parent.name, systemImage: parent.entityType?.isLocation == false ? "shippingbox" : "mappin.and.ellipse")
                        .labelStyle(.titleAndIcon)
                }
                if let assetId = item.assetId {
                    Text(assetId.description).monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

/// Minimal read-only detail screen (placeholder until the real design lands).
struct ItemDetailView: View {
    let id: UUID
    @Environment(SessionModel.self) private var session
    @State private var entity: Entity?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            if let entity {
                Section {
                    LabeledContent("Name", value: entity.name)
                    if !entity.description.isEmpty { Text(entity.description) }
                    LabeledContent("Quantity", value: entity.quantity, format: .number)
                    if let location = entity.location { LabeledContent("Location", value: location.name) }
                    if let assetId = entity.assetId { LabeledContent("Asset ID", value: assetId.description) }
                }
                if !entity.tags.isEmpty {
                    Section("Tags") { Text(entity.tags.map(\.name).joined(separator: ", ")) }
                }
                if !entity.manufacturer.isEmpty || !entity.modelNumber.isEmpty || !entity.serialNumber.isEmpty {
                    Section("Details") {
                        if !entity.manufacturer.isEmpty { LabeledContent("Manufacturer", value: entity.manufacturer) }
                        if !entity.modelNumber.isEmpty { LabeledContent("Model", value: entity.modelNumber) }
                        if !entity.serialNumber.isEmpty { LabeledContent("Serial", value: entity.serialNumber) }
                    }
                }
                if !entity.notes.isEmpty { Section("Notes") { Text(entity.notes) } }
            } else if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(entity?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let client = session.client else { return }
            do { entity = try await client.entity(id: id) } catch { errorMessage = error.localizedDescription }
        }
    }
}

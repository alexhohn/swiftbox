import HomeboxKit
import SwiftUI

/// Placeholder: nested locations from `GET /v1/entities/tree`.
/// The v1 design is built on top of this skeleton separately.
struct LocationsView: View {
    @Environment(SessionModel.self) private var session
    @State private var tree: [TreeItem] = []
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List(tree, children: \.childrenOrNil) { node in
                Label(node.name, systemImage: node.type == "location" ? "mappin.and.ellipse" : "shippingbox")
            }
            .overlay {
                if let errorMessage, tree.isEmpty {
                    ContentUnavailableView("Cannot Load Locations", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
                }
            }
            .navigationTitle("Locations")
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        guard let client = session.client else { return }
        do {
            tree = try await client.tree()
            errorMessage = nil
        } catch HomeboxError.unauthorized {
            await session.handleUnauthorized()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private extension TreeItem {
    var childrenOrNil: [TreeItem]? { children.isEmpty ? nil : children }
}

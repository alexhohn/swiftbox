import SwiftUI

/// iPad and other wide windows: the list on the left, the selected item or
/// location on the right. The detail column has its own stack, so links
/// inside a detail (an item's location, a sub-location…) push there.
struct InventorySplitView<Sidebar: View>: View {
    @Binding var selection: Route?
    /// Shown in the detail column when nothing is selected.
    var placeholder: LocalizedStringKey
    @ViewBuilder var sidebar: () -> Sidebar

    @State private var detailPath: [Route] = []

    var body: some View {
        NavigationSplitView {
            sidebar()
        } detail: {
            NavigationStack(path: $detailPath) {
                detail
                    .inventoryDestinations()
            }
        }
        .navigationSplitViewStyle(.balanced)
        // A new selection starts a fresh detail stack.
        .onChange(of: selection) { detailPath = [] }
    }

    @ViewBuilder private var detail: some View {
        switch selection {
        case .item(let id):
            ItemDetailView(id: id).id(id)
        case .location(let id):
            LocationDetailView(id: id).id(id)
        case nil:
            ContentUnavailableView(placeholder, systemImage: "sidebar.left")
        }
    }
}

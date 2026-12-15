import SwiftUI

/// Wide windows that are not a wide iPad (a large iPhone in landscape, an
/// iPad in a narrow Split View that is still "regular"): the list on the
/// left, the selected item or location on the right.
struct InventorySplitView<Sidebar: View>: View {
    @Binding var selection: Route?
    /// Shown in the detail column when nothing is selected.
    var placeholder: LocalizedStringKey
    @ViewBuilder var sidebar: () -> Sidebar

    var body: some View {
        NavigationSplitView {
            sidebar()
        } detail: {
            InventoryDetailColumn(selection: selection, placeholder: placeholder)
        }
        .navigationSplitViewStyle(.balanced)
    }
}

/// The detail column: the selected item or location. It has its own stack,
/// so links inside a detail (an item's location, a sub-location…) push there.
struct InventoryDetailColumn: View {
    var selection: Route?
    /// Shown when nothing is selected.
    var placeholder: LocalizedStringKey

    @State private var detailPath: [Route] = []

    var body: some View {
        NavigationStack(path: $detailPath) {
            detail
                .inventoryDestinations()
        }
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

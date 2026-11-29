import SwiftUI

@main
struct SwiftBoxApp: App {
    @State private var session = SwiftBoxApp.makeSession()

    /// Launch with `-demo` (Debug builds) to browse sample data without a server.
    private static func makeSession() -> SessionModel {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            return .preview(api: MockInventoryAPI())
        }
        #endif
        return SessionModel()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
        }
    }
}

struct RootView: View {
    @Environment(SessionModel.self) private var session

    var body: some View {
        Group {
            switch session.state {
            case .loading:
                ProgressView()
            case .loggedOut:
                LoginView()
            case .loggedIn:
                MainTabView()
            }
        }
        .task { await session.restore() }
    }
}

struct MainTabView: View {
    @Environment(SessionModel.self) private var session
    @State private var store = InventoryStore()
    @State private var presenter = AddSheetPresenter()
    @State private var tab: AppTab = .items

    var body: some View {
        // `.tabItem` keeps iOS 17 support; on iOS 26 the tab bar gets Liquid Glass automatically.
        TabView(selection: $tab) {
            ItemListView()
                .tabItem { Label("Items", systemImage: "shippingbox") }
                .tag(AppTab.items)
            LocationsView()
                .tabItem { Label("Locations", systemImage: "mappin.and.ellipse") }
                .tag(AppTab.locations)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        // One sheet for the whole app: each + says what it creates.
        .sheet(item: $presenter.sheet) { sheet in
            switch sheet {
            case .item(let locationID, let barcode):
                ItemEditorView(mode: .create(locationID: locationID, barcode: barcode))
            case .location(let parentID):
                LocationEditorView(parentID: parentID)
            }
        }
        .environment(store)
        .environment(presenter)
        .safeAreaInset(edge: .top, spacing: 0) {
            OfflineBanner()
                .animation(.default, value: session.connectivity.isOffline)
        }
        .environment(session.connectivity)
        .task {
            guard !store.hasLoaded else { return }
            if let api = session.api { store.restoreCached(from: api) }
            if let message = await session.run({ try await store.load(api: $0) }) {
                store.errorMessage = message
            }
        }
        .alert(
            "SwiftBox",
            isPresented: Binding(get: { session.toast != nil }, set: { if !$0 { session.toast = nil } }),
            presenting: session.toast
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }
}

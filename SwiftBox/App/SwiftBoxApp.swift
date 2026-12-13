import SwiftUI

@main
struct SwiftBoxApp: App {
    @State private var session = SwiftBoxApp.makeSession()

    /// Launch with `-demo` (Debug builds) to browse sample data without a server.
    private static func makeSession() -> SessionModel {
        _ = AppLanguageStore.atLaunch // remember the language this launch uses

        // `-demo` launch argument: same as "Try with demo data" (screenshots, UI tests).
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            return .demo()
        }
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
                // Only on a first launch without cache: say what is happening.
                ProgressView("Connecting to your Homebox server…")
            case .loggedOut:
                LoginView()
            case .loggedIn:
                // New account or collection: start from an empty inventory.
                MainTabView().id(session.activationID)
            }
        }
        .task { await session.restore() }
    }
}

/// Shown at the top of every tab in demo mode.
struct DemoBanner: View {
    var body: some View {
        Label("Demo mode — sample data, nothing is sent", systemImage: "theatermasks")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.accentColor.gradient, in: .capsule)
            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
    }
}

extension View {
    /// Demo and offline banners: a pill above the tab bar (inside the
    /// NavigationStack, so it never covers the toolbar or the large title).
    func statusBanners() -> some View {
        modifier(StatusBanners())
    }
}

private struct StatusBanners: ViewModifier {
    @Environment(SessionModel.self) private var session

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                // `-screenshots`: App Store captures of the demo, without the pill.
                if session.isDemo, !ProcessInfo.processInfo.arguments.contains("-screenshots") { DemoBanner() }
                OfflineBanner()
            }
            .padding(.horizontal)
            .padding(.bottom, 6)
            .animation(.default, value: session.connectivity.isOffline)
        }
    }
}

struct MainTabView: View {
    @Environment(SessionModel.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var store = InventoryStore()
    @State private var presenter = AddSheetPresenter()
    @State private var tab: AppTab = .items

    var body: some View {
        tabs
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

extension MainTabView {
    /// iPad in a wide window: Statistics and the top-level locations get
    /// their own entries in the sidebar. (Not on a large iPhone in landscape,
    /// which is also "regular".)
    private var isWideiPad: Bool {
        sizeClass == .regular && UIDevice.current.userInterfaceIdiom == .pad
    }

    @ViewBuilder private var tabs: some View {
        if #available(iOS 18, *) {
            // iPad: tab bar at the top that turns into a sidebar.
            // iPhone: the usual tab bar (Liquid Glass on iOS 26).
            TabView(selection: $tab) {
                Tab("Items", systemImage: "shippingbox", value: AppTab.items) { ItemListView() }
                Tab("Locations", systemImage: "mappin.and.ellipse", value: AppTab.locations) { LocationsView() }
                if isWideiPad {
                    Tab("Statistics", systemImage: "chart.bar.xaxis", value: AppTab.statistics) {
                        NavigationStack { StatisticsView().statusBanners() }
                    }
                }
                Tab("Settings", systemImage: "gearshape", value: AppTab.settings) { SettingsView() }
                if isWideiPad, !store.locations.roots.isEmpty {
                    // Sidebar shortcuts to each room; hidden from the compact tab bar.
                    TabSection("Locations") {
                        // Same order as the Locations tree.
                        ForEach(LocationNode.tree(from: store.locations)) { root in
                            Tab(root.name, systemImage: "mappin.and.ellipse", value: AppTab.room(root.id)) {
                                NavigationStack {
                                    LocationDetailView(id: root.id)
                                        .statusBanners()
                                        .inventoryDestinations()
                                }
                            }
                            .defaultVisibility(.hidden, for: .tabBar)
                        }
                    }
                    // Hide the section too, or the top tab bar shows an
                    // overflow chevron in portrait.
                    .defaultVisibility(.hidden, for: .tabBar)
                }
            }
            .tabViewStyle(.sidebarAdaptable)
            .onChange(of: isWideiPad) { _, shows in
                if !shows, tab != .items, tab != .locations, tab != .settings { tab = .items }
            }
        } else {
            // `.tabItem` keeps iOS 17 support.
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
        }
    }
}

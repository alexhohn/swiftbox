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

    var body: some View {
        // `.tabItem` keeps iOS 17 support; on iOS 26 the tab bar gets Liquid Glass automatically.
        TabView {
            ItemListView()
                .tabItem { Label("Items", systemImage: "shippingbox") }
            LocationsView()
                .tabItem { Label("Locations", systemImage: "mappin.and.ellipse") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .environment(store)
        .task {
            guard !store.hasLoaded else { return }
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

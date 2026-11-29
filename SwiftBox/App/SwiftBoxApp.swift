import SwiftUI

@main
struct SwiftBoxApp: App {
    @State private var session = SessionModel()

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
    }
}

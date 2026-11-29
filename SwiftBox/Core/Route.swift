import Foundation
import SwiftUI

/// Navigation destinations shared by the Items and Locations stacks.
enum Route: Hashable {
    case item(UUID)
    case location(UUID)
}

extension View {
    func inventoryDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .item(let id): ItemDetailView(id: id)
            case .location(let id): LocationDetailView(id: id)
            }
        }
    }
}

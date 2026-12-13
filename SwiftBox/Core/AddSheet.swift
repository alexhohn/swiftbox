import Foundation
import Observation

/// The app's tabs.
enum AppTab: Hashable {
    case items, locations, settings
    /// iPad only: statistics get their own tab in the sidebar.
    case statistics
    /// iPad only: a top-level location (room) as a sidebar shortcut.
    case room(UUID)

    /// What the tab's + button creates.
    var addSheet: AddSheet? {
        switch self {
        case .items: .item(locationID: nil)
        case .locations: .location(parentID: nil)
        case .room(let id): .item(locationID: id)
        case .settings, .statistics: nil
        }
    }
}

/// A creation sheet. Presented from a single place (`MainTabView`) so the
/// tabs never share sheet state or toolbar actions.
enum AddSheet: Identifiable, Hashable {
    /// `barcode`: a retail barcode just scanned, to prefill the form.
    case item(locationID: UUID?, barcode: String? = nil)
    case location(parentID: UUID?)

    var id: Self { self }
}

@MainActor
@Observable
final class AddSheetPresenter {
    var sheet: AddSheet?

    init() {}

    func present(_ sheet: AddSheet?) {
        self.sheet = sheet
    }

    /// The + button of a tab.
    func presentAdd(for tab: AppTab) {
        present(tab.addSheet)
    }
}

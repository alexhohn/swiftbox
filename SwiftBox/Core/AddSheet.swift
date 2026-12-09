import Foundation
import Observation

/// The app's tabs.
enum AppTab: Hashable {
    case items, locations, settings

    /// What the tab's + button creates.
    var addSheet: AddSheet? {
        switch self {
        case .items: .item(locationID: nil)
        case .locations: .location(parentID: nil)
        case .settings: nil
        }
    }
}

/// A creation sheet. Presented from a single place (`MainTabView`) so the
/// tabs never share sheet state or toolbar actions.
enum AddSheet: Identifiable, Hashable {
    /// `barcode`: a retail barcode just scanned, to prefill the form.
    case item(locationID: UUID?, barcode: String? = nil)
    case location(parentID: UUID?)
    /// Items found by Apple Intelligence in photos (Settings › Experimental).
    case photoIntake(locationID: UUID?)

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

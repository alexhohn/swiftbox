import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

@MainActor
@Suite("Add buttons")
struct AddSheetTests {
    @Test func eachTabPlusOpensItsOwnForm() {
        #expect(AppTab.items.addSheet == .item(locationID: nil))
        #expect(AppTab.locations.addSheet == .location(parentID: nil))
        #expect(AppTab.settings.addSheet == nil)
    }

    @Test func presenterShowsTheRequestedForm() {
        let presenter = AddSheetPresenter()
        presenter.presentAdd(for: .locations)
        #expect(presenter.sheet == .location(parentID: nil))
        presenter.present(nil)
        presenter.presentAdd(for: .items)
        #expect(presenter.sheet == .item(locationID: nil))
        let shelf = UUID()
        presenter.present(.location(parentID: shelf))
        #expect(presenter.sheet == .location(parentID: shelf))
        #expect(AddSheet.item(locationID: nil).id != AddSheet.location(parentID: nil).id)
    }

    @Test func newLocationAppearsInTreeAfterReload() async throws {
        let api = MockInventoryAPI()
        let store = InventoryStore()
        try await store.load(api: api)
        let model = LocationEditorModel(parentID: MockInventoryAPI.Sample.garageID)
        model.name = "Étagère B"
        model.description = "Au fond à gauche"
        let created = try await model.save(api: api, locationTypeID: store.locationTypeID)
        await store.didChange(api: api)

        let body = try #require(api.created.last)
        #expect(body.entityTypeId == MockInventoryAPI.Sample.locationType.id)
        #expect(body.description == "Au fond à gauche")
        #expect(api.items.allSatisfy { $0.id != created.id }) // not an item
        #expect(store.locations.path(to: created.id) == ["Garage", "Étagère B"])
        #expect(store.locations.childLocations(of: MockInventoryAPI.Sample.garageID).map(\.name).contains("Étagère B"))
    }
}

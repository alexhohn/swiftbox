import Foundation
import HomeboxKit
import SwiftUI
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample
private typealias Demo = MockInventoryAPI.DemoText

private func isolatedDefaults() -> LastLocationStore {
    let name = "SwiftBoxTests-\(UUID().uuidString)"
    return LastLocationStore(defaults: UserDefaults(suiteName: name)!)
}

@MainActor
@Suite("Item list")
struct ItemListModelTests {
    @Test func queryCarriesSearchLocationsAndTypes() {
        let model = ItemListModel(pageSize: 20)
        let typeID = UUID()
        let filter = ItemListModel.Filter(search: "vis", locationIDs: [Sample.garageID, Sample.workbenchID], itemTypeIDs: [typeID])
        let query = model.query(for: filter, page: 2)
        #expect(query.search == "vis")
        #expect(query.page == 2)
        #expect(query.pageSize == 20)
        #expect(query.parentIDs == [Sample.garageID, Sample.workbenchID])
        #expect(query.entityTypeIDs == [typeID])
    }

    @Test func reloadThenPaginate() async throws {
        let api = MockInventoryAPI()
        let model = ItemListModel(pageSize: 3)
        try await model.reload(api: api, filter: .init())
        #expect(model.items.count == 3)
        #expect(model.total == 4)
        #expect(model.canLoadMore)
        try await model.loadMore(api: api)
        #expect(model.items.count == 4)
        #expect(!model.canLoadMore)
        #expect(api.queries.map(\.page) == [1, 2])
    }

    @Test func filterByLocationSubtree() async throws {
        let api = MockInventoryAPI()
        let store = InventoryStore()
        try await store.load(api: api)
        let model = ItemListModel()
        let ids = store.locations.locationIDs(inSubtreeOf: Sample.garageID)
        try await model.reload(api: api, filter: .init(locationIDs: ids))
        // Two items on the workbench, one directly in the garage; not the kitchen one.
        #expect(Set(model.items.map(\.name)) == [Demo.drill, Demo.screwsBox, Demo.extensionCord])
    }

    @Test func errorsPropagate() async {
        let api = MockInventoryAPI()
        api.error = HomeboxError.transport("offline")
        let model = ItemListModel()
        await #expect(throws: HomeboxError.transport("offline")) {
            try await model.reload(api: api, filter: .init())
        }
        #expect(!model.hasLoaded)
    }
}

@MainActor
@Suite("Inventory store")
struct InventoryStoreTests {
    @Test func pathsAndCounts() async throws {
        let api = MockInventoryAPI()
        let store = InventoryStore()
        try await store.load(api: api)
        let drill = try #require(api.items.first { $0.id == Sample.drillID })
        #expect(store.path(for: drill.summary) == "Garage › \(Demo.workbench)")
        #expect(store.path(for: drill) == "Garage › \(Demo.workbench)")
        #expect(store.locations.itemCount(in: Sample.garageID) == 3)
        #expect(store.locations.itemCount(in: Sample.workbenchID) == 2)
        #expect(store.locationTypeID == Sample.locationType.id)
        #expect(store.itemTypeIDs == [Sample.itemType.id])
    }

    @Test func locationOutlineIsSortedWithCounts() async throws {
        let store = InventoryStore()
        try await store.load(api: MockInventoryAPI())
        let tree = LocationNode.tree(from: store.locations)
        let names = ["Garage", Demo.kitchen]
        #expect(tree.map(\.name) == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        #expect(tree.first { $0.name == Demo.kitchen }?.itemCount == 1)
        let garage = try #require(tree.first { $0.name == "Garage" })
        #expect(garage.itemCount == 3)
        #expect(garage.children?.map(\.name) == [Demo.workbench])
        #expect(garage.children?.first?.children == nil) // leaf: no disclosure arrow
    }
}

@MainActor
@Suite("Item detail")
struct ItemDetailModelTests {
    @Test func quantityChangesAreSaved() async throws {
        let api = MockInventoryAPI()
        let model = ItemDetailModel(id: Sample.drillID)
        try await model.load(api: api)
        try await model.changeQuantity(by: 1, api: api)
        #expect(model.entity?.quantity == 2)
        #expect(api.patches.map(\.quantity) == [2])
        try await model.changeQuantity(by: -1, api: api)
        try await model.changeQuantity(by: -1, api: api)
        #expect(model.entity?.quantity == 0)
        #expect(!model.canDecrement)
        try await model.changeQuantity(by: -1, api: api) // stays at 0, nothing to send
        #expect(api.patches.map(\.quantity) == [2, 1, 0])
    }

    @Test func failedSaveRevertsQuantity() async throws {
        let api = MockInventoryAPI()
        let model = ItemDetailModel(id: Sample.drillID)
        try await model.load(api: api)
        api.error = HomeboxError.server(status: 500, message: "boom")
        await #expect(throws: HomeboxError.self) {
            try await model.changeQuantity(by: 1, api: api)
        }
        #expect(model.entity?.quantity == 1)
        #expect(!model.isSavingQuantity)
    }

    @Test func rapidTapsAreCoalesced() async throws {
        let api = MockInventoryAPI()
        let model = ItemDetailModel(id: Sample.drillID)
        try await model.load(api: api)
        api.latency = .milliseconds(50)
        async let first: Void = model.changeQuantity(by: 1, api: api)
        try await Task.sleep(for: .milliseconds(10))
        try await model.changeQuantity(by: 1, api: api) // returns at once: a save is in flight
        try await model.changeQuantity(by: 1, api: api)
        try await first
        #expect(model.entity?.quantity == 4)
        #expect(api.patches.map(\.quantity) == [2, 4])
    }
}

@MainActor
@Suite("Item editor")
struct ItemEditorModelTests {
    @Test func proposesLastUsedLocation() {
        let last = isolatedDefaults()
        last.locationID = Sample.workbenchID
        #expect(ItemEditorModel(mode: .create(locationID: nil), lastLocation: last).locationID == Sample.workbenchID)
        // An explicit location wins.
        #expect(ItemEditorModel(mode: .create(locationID: Sample.kitchenID), lastLocation: last).locationID == Sample.kitchenID)
        // A location that no longer exists is not proposed.
        let gone = ItemEditorModel(mode: .create(locationID: nil), lastLocation: last, knownLocationIDs: [Sample.kitchenID])
        #expect(gone.locationID == nil)
    }

    @Test func nameIsRequired() {
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: isolatedDefaults())
        #expect(!model.canSave)
        model.name = "   "
        #expect(!model.canSave)
        model.name = " Tournevis "
        #expect(model.canSave)
        #expect(model.trimmedName == "Tournevis")
    }

    @Test func typedQuantityMustBeInRange() {
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: isolatedDefaults())
        model.name = "Vis"
        #expect(model.quantityIsValid)
        #expect(model.canSave)

        model.quantity = 0
        #expect(!model.quantityIsValid)
        #expect(!model.canSave)

        model.quantity = 1_000_001
        #expect(!model.canSave)

        model.quantity = 1_000_000
        #expect(model.canSave)
    }

    @Test func addFieldCanPresetAnExistingName() {
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: isolatedDefaults())
        model.addField(name: "Tension")
        #expect(model.fields.last?.name == "Tension")
    }

    @Test func typedQuantityIsSaved() async throws {
        let api = MockInventoryAPI()
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: isolatedDefaults())
        model.name = "Vis"
        model.quantity = 42
        _ = try await model.save(api: api)
        let body = try #require(api.created.first)
        #expect(body.quantity == 42)
    }

    @Test func createUploadsPhotosAndRemembersLocation() async throws {
        let api = MockInventoryAPI()
        let last = isolatedDefaults()
        let model = ItemEditorModel(mode: .create(locationID: Sample.garageID), lastLocation: last)
        model.name = "Escabeau"
        model.quantity = 2
        model.tagIDs = [Sample.toolsTag.id]
        model.addPhoto(jpegData: Data([1]))
        model.addPhoto(jpegData: Data([2]))
        let saved = try await model.save(api: api)
        #expect(saved.name == "Escabeau")
        let body = try #require(api.created.first)
        #expect(body.quantity == 2)
        #expect(body.parentId == Sample.garageID)
        #expect(body.tagIds == [Sample.toolsTag.id])
        #expect(api.uploads.map(\.0) == [saved.id, saved.id])
        #expect(api.uploads.map(\.1.primary) == [true, false])
        #expect(api.uploads.allSatisfy { $0.1.type == "photo" && $0.1.mimeType == "image/jpeg" })
        #expect(last.locationID == Sample.garageID)
    }

    @Test func editSendsOnlyEditedChanges() async throws {
        let api = MockInventoryAPI()
        var entity = try await api.entity(id: Sample.drillID)
        entity.quantity = 0.5
        let model = ItemEditorModel(mode: .edit(entity), lastLocation: isolatedDefaults())
        #expect(model.quantity == 1)
        #expect(model.locationID == Sample.workbenchID)
        model.name = "Perceuse"
        _ = try await model.save(api: api)
        let update = try #require(api.updates.first)
        #expect(update.name == "Perceuse")
        #expect(update.quantity == 0.5) // stepper untouched: keep the real value
        #expect(update.parentId == Sample.workbenchID)
        #expect(Set(update.tagIds) == Set(entity.tags.map(\.id)))
        #expect(api.created.isEmpty)
    }

    @Test func editCanMoveItem() async throws {
        let api = MockInventoryAPI()
        let entity = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(entity), lastLocation: isolatedDefaults())
        model.locationID = Sample.kitchenID
        model.quantity = 3
        _ = try await model.save(api: api)
        let update = try #require(api.updates.first)
        #expect(update.parentId == Sample.kitchenID)
        #expect(update.locationId == nil)
        #expect(update.quantity == 3)
    }

    @Test func failedUploadsAreReportedAfterSaving() async throws {
        let api = MockInventoryAPI()
        api.failUploads = true
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: isolatedDefaults())
        model.name = "Lampe"
        model.addPhoto(jpegData: Data([1]))
        do {
            _ = try await model.save(api: api)
            Issue.record("expected a partial failure")
        } catch let error as PartialSaveError {
            #expect(error.failedUploads == 1)
            #expect(error.entity.name == "Lampe")
        }
        #expect(api.created.count == 1)
    }
}

@MainActor
@Suite("Location editor")
struct LocationEditorModelTests {
    @Test func createsALocationUnderParent() async throws {
        let api = MockInventoryAPI()
        let model = LocationEditorModel(parentID: Sample.garageID)
        #expect(!model.canSave)
        model.name = "Étagère B"
        let created = try await model.save(api: api, locationTypeID: Sample.locationType.id)
        #expect(created.name == "Étagère B")
        let body = try #require(api.created.first)
        #expect(body.parentId == Sample.garageID)
        #expect(body.entityTypeId == Sample.locationType.id)
    }

    @Test func requiresALocationType() async {
        let model = LocationEditorModel()
        model.name = "Cave"
        await #expect(throws: MissingLocationType.self) {
            _ = try await model.save(api: MockInventoryAPI(), locationTypeID: nil)
        }
    }
}

@Suite("Formatting")
struct FormattingTests {
    @Test func quantity() {
        let fr = Locale(identifier: "fr_FR")
        #expect(Formatting.quantity(3, locale: fr) == "× 3")
        #expect(Formatting.quantity(1.5, locale: fr) == "× 1,5")
        #expect(Formatting.quantity(2, locale: Locale(identifier: "en_US")) == "× 2")
    }

    @Test func hexColors() {
        #expect(Color(hex: "#0F766E") != nil)
        #expect(Color(hex: "0f766e") != nil)
        #expect(Color(hex: "") == nil)
        #expect(Color(hex: "#FFF") == nil)
    }

    @Test func calendarDayRoundTrip() throws {
        let day = CalendarDay(year: 2024, month: 3, day: 14)
        let date = try #require(day.date)
        #expect(CalendarDay(date: date) == day)
    }
}

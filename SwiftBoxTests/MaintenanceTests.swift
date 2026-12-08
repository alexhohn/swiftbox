import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample
private typealias Demo = MockInventoryAPI.DemoText

@MainActor
@Suite("Maintenance")
struct MaintenanceTests {
    let today = CalendarDay(year: 2026, month: 11, day: 30)

    @Test func orderAndOverdue() {
        let done = MaintenanceEntry(name: "Fait", completedDate: CalendarDay(year: 2026, month: 10, day: 1))
        let soon = MaintenanceEntry(name: "Bientôt", scheduledDate: CalendarDay(year: 2026, month: 12, day: 5))
        let late = MaintenanceEntry(name: "En retard", scheduledDate: CalendarDay(year: 2026, month: 11, day: 1))
        let sorted = [done, soon, late].sorted(by: MaintenanceEntry.displayOrder)
        #expect(sorted.map(\.name) == ["En retard", "Bientôt", "Fait"])
        #expect(late.isOverdue(today: today))
        #expect(!soon.isOverdue(today: today))
        #expect(!done.isOverdue(today: today))
    }

    @Test func createEditMarkDoneDelete() async throws {
        let api = MockInventoryAPI()
        let model = MaintenanceModel(entityID: Sample.drillID)
        try await model.load(api: api)
        #expect(model.entries.isEmpty)

        var draft = MaintenanceDraft()
        draft.name = "  Changer les charbons "
        draft.cost = 12.5
        draft.scheduledDate = today.adding(days: 10)
        #expect(draft.isValid)
        try await model.save(draft.input, editing: nil, api: api)
        let created = try #require(model.entries.first)
        #expect(created.name == "Changer les charbons")
        #expect(created.cost == 12.5)

        var edit = MaintenanceDraft(entry: created)
        edit.description = "Pièces Makita"
        try await model.save(edit.input, editing: created, api: api)
        #expect(model.entries.first?.description == "Pièces Makita")
        #expect(model.entries.count == 1)

        try await model.markDone(created, today: today, api: api)
        #expect(model.entries.first?.completedDate == today)
        #expect(model.done.count == 1 && model.upcoming.isEmpty)

        try await model.delete(try #require(model.entries.first), api: api)
        #expect(model.entries.isEmpty)
        #expect(try await api.maintenance(entityID: Sample.drillID, status: .both).isEmpty)
    }

    @Test func draftNeedsANameAndADate() {
        var draft = MaintenanceDraft()
        #expect(!draft.isValid)                 // no name
        draft.name = "Vidange"
        #expect(draft.isValid)                  // planned today by default
        draft.scheduledDate = nil
        #expect(!draft.isValid)                 // no date at all
        draft.completedDate = today
        #expect(draft.isValid)
        draft.cost = -1
        #expect(!draft.isValid)
    }

    @Test func upcomingAcrossItems() async throws {
        let api = MockInventoryAPI.demo()
        let model = UpcomingMaintenanceModel()
        try await model.load(api: api)
        let realToday = CalendarDay.today()
        #expect(model.overdue(today: realToday).map(\.name) == [Demo.annualService])
        #expect(model.later(today: realToday).map(\.name) == [Demo.sharpenBlade, Demo.replaceBrushes])
        #expect(model.entries.allSatisfy { $0.itemID != nil && $0.itemName != nil })
        #expect(!model.entries.contains { $0.name == "Vidange" }) // done

        let overdue = try #require(model.overdue(today: realToday).first)
        try await model.markDone(overdue, today: realToday, api: api)
        #expect(!model.entries.contains { $0.id == overdue.id })
        try await model.load(api: api)
        #expect(model.overdue(today: realToday).isEmpty)
    }

    @Test func offlineMaintenanceComesFromTheCache() async throws {
        let cache = OfflineCache(directory: FileManager.default.temporaryDirectory.appending(path: "maint-\(UUID())"))
        let base = MockInventoryAPI.demo()
        let connectivity = ConnectivityModel(monitorNetwork: false)
        let api = CachingInventoryAPI(base: base, cache: cache, connectivity: connectivity)
        let online = try await api.allMaintenance(status: .scheduled)
        base.error = HomeboxError.network(code: URLError.notConnectedToInternet.rawValue, details: "offline")
        #expect(try await api.allMaintenance(status: .scheduled).count == online.count)
        connectivity.networkChanged(available: false)
        await #expect(throws: OfflineWriteError.self) {
            _ = try await api.createMaintenance(entityID: Sample.drillID, MaintenanceInput(name: "x", scheduledDate: .today()))
        }
    }
}

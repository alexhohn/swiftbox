import Foundation
import Testing
@testable import HomeboxKit

/// Opt-in tests against a running Homebox server:
/// HOMEBOX_IT_URL=http://localhost:7799 HOMEBOX_IT_USER=... HOMEBOX_IT_PASSWORD=... swift test
/// Only against a disposable server (scripts/test-server.sh): the write tests
/// create items, maintenance entries and imported rows.
@Suite("Live server", .serialized, .enabled(if: ProcessInfo.processInfo.environment["HOMEBOX_IT_URL"] != nil))
struct LiveServerTests {
    @Test func loginListAndTree() async throws {
        let env = ProcessInfo.processInfo.environment
        let auth = AuthService(store: InMemoryTokenStore())
        try await auth.login(
            serverURL: try APIClient.normalizeServerURL(env["HOMEBOX_IT_URL"]!),
            username: env["HOMEBOX_IT_USER"] ?? "", password: env["HOMEBOX_IT_PASSWORD"] ?? ""
        )
        let client = try await auth.makeClient()
        let user = try await client.currentUser()
        let page = try await client.entities(EntityQuery(pageSize: 100))
        let tree = try await client.tree()
        print("user:", user.email, "items:", page.total, page.items.map(\.name))
        print("tree:", tree.map { "\($0.name) > \($0.children.map(\.name))" })
        #expect(page.total > 0)
        for item in page.items.prefix(20) {
            let entity = try await client.entity(id: item.id)
            if !entity.attachments.isEmpty { print("photo:", entity.name, entity.attachments.map(\.type)) }
        }
    }

    private func client() async throws -> APIClient {
        let env = ProcessInfo.processInfo.environment
        let auth = AuthService(store: InMemoryTokenStore())
        try await auth.login(
            serverURL: try APIClient.normalizeServerURL(env["HOMEBOX_IT_URL"]!),
            username: env["HOMEBOX_IT_USER"] ?? "", password: env["HOMEBOX_IT_PASSWORD"] ?? ""
        )
        return try await auth.makeClient()
    }

    @Test func maintenanceRoundTrip() async throws {
        let c = try await client()
        let item = try await c.createEntity(EntityCreate(name: "Tondeuse (test maintenance)"))
        let today = CalendarDay.today()
        let created = try await c.createMaintenance(entityID: item.id, MaintenanceInput(name: "Vidange", description: "huile", cost: 25.5, scheduledDate: today))
        #expect(created.cost == 25.5 && created.scheduledDate == today && created.completedDate == nil)
        let upcoming = try #require(try await c.allMaintenance(status: .scheduled).first { $0.id == created.id })
        #expect(upcoming.itemID == item.id && upcoming.itemName == item.name)
        let done = try await c.updateMaintenance(id: created.id, MaintenanceInput(name: "Vidange", description: "huile", cost: 30, scheduledDate: today, completedDate: today))
        #expect(done.completedDate == today && done.cost == 30)
        #expect(try await c.maintenance(entityID: item.id, status: .completed).map(\.id) == [created.id])
        #expect(try await c.maintenance(entityID: item.id, status: .scheduled).isEmpty)
        try await c.deleteMaintenance(id: created.id)
        #expect(try await c.maintenance(entityID: item.id, status: .both).isEmpty)
    }

    @Test func csvImportExportAndStatistics() async throws {
        let c = try await client()
        let ref = "swiftbox-it-\(UUID().uuidString.prefix(8))"
        let csv = Data("""
        HB.import_ref,HB.location,HB.tags,HB.name,HB.quantity,HB.purchase_price
        \(ref),Test import / Étagère,Import test,Objet importé \(ref),2,10
        """.utf8)
        let preview = try CSVImportPreview.read(csv)
        #expect(preview.rowCount == 1 && preview.rowsWithImportRef == 1)

        let before = try await c.statistics()
        try await c.importCSV(csv, filename: "test.csv")
        let after = try await c.statistics()
        #expect(after.totalItems == before.totalItems + 1)
        // Same import reference again: updates, does not duplicate.
        try await c.importCSV(csv)
        #expect(try await c.statistics().totalItems == after.totalItems)

        let export = String(decoding: try await c.exportCSV(), as: UTF8.self)
        #expect(export.contains("Objet importé \(ref)"))
        #expect(try CSVImportPreview.read(Data(export.utf8)).rowCount >= after.totalItems)
        #expect(try await c.tagTotals().contains { $0.name == "Import test" })
        #expect(try await c.locationTotals().contains { $0.name == "Étagère" })

        await #expect(throws: HomeboxError.self) { try await c.importCSV(Data("HB.name,HB.location\nVis\n".utf8)) }
    }
}

import Foundation
import Testing
@testable import HomeboxKit

@Suite("Maintenance")
struct MaintenanceModelTests {
    @Test func decodesStringCostAndEmptyDates() throws {
        let json = #"[{"id":"e40ce38b-b038-419f-a4d4-4cab9f9d3091","name":"Vidange","description":"","cost":"49.9","scheduledDate":"2026-12-15","completedDate":"","itemName":"Tondeuse","itemID":"bc62163e-6101-4163-bb70-d2f9ce55af3b"}]"#
        let entries = try HomeboxCoding.makeDecoder().decode([MaintenanceEntry].self, from: Data(json.utf8))
        let entry = try #require(entries.first)
        #expect(entry.cost == 49.9)
        #expect(entry.scheduledDate == CalendarDay(year: 2026, month: 12, day: 15))
        #expect(entry.completedDate == nil && !entry.isCompleted)
        #expect(entry.itemName == "Tondeuse")
    }

    @Test func inputSendsCostAsStringAndEmptyDates() throws {
        let input = MaintenanceInput(name: "Vidange", cost: 49.9, scheduledDate: CalendarDay(year: 2026, month: 12, day: 15))
        #expect(input.isValid)
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(input)) as? [String: Any])
        #expect(json["cost"] as? String == "49.9")
        #expect(json["completedDate"] as? String == "")
        #expect(!MaintenanceInput(name: "Sans date").isValid)
        #expect(!MaintenanceInput(name: " ", scheduledDate: CalendarDay(year: 2026, month: 1, day: 1)).isValid)
    }
}

extension APIClientTests {
    @Test func maintenanceRequests() async throws {
        let session = MockURLProtocol.session { request in
            request.httpMethod == "DELETE" ? .init(status: 204, body: Data()) : .init(status: 200, body: Data("[]".utf8))
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none) { "T" }
        let item = UUID()
        _ = try await client.maintenance(entityID: item, status: .scheduled)
        var request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.url?.path() == "/api/v1/entities/\(item.uuidString.lowercased())/maintenance")
        #expect(request.url?.query() == "status=scheduled")
        _ = try await client.allMaintenance()
        request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.url?.path() == "/api/v1/maintenance")
        try await client.deleteMaintenance(id: item)
        request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.httpMethod == "DELETE")
    }
}

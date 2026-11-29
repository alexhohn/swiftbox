import Foundation
import Testing
@testable import HomeboxKit

@Suite("Warranty and purchase")
struct WarrantyTests {
    let today = CalendarDay(year: 2026, month: 11, day: 29)
    var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    @Test func status() {
        #expect(WarrantyStatus(lifetime: true, expires: CalendarDay(year: 2020, month: 1, day: 1), today: today) == .lifetime)
        #expect(WarrantyStatus(lifetime: false, expires: nil, today: today) == .none)
        #expect(WarrantyStatus(lifetime: false, expires: today, today: today) == .until(today)) // last day still covered
        let yesterday = CalendarDay(year: 2026, month: 11, day: 28)
        #expect(WarrantyStatus(lifetime: false, expires: yesterday, today: today) == .expired(yesterday))
    }

    @Test func expiresSoonWithin30Days() {
        let in30 = CalendarDay(year: 2026, month: 12, day: 29)
        let in31 = CalendarDay(year: 2026, month: 12, day: 30)
        #expect(WarrantyStatus.until(today).expiresSoon(today: today, calendar: utc))
        #expect(WarrantyStatus.until(in30).expiresSoon(today: today, calendar: utc))
        #expect(!WarrantyStatus.until(in31).expiresSoon(today: today, calendar: utc))
        #expect(!WarrantyStatus.expired(CalendarDay(year: 2026, month: 11, day: 1)).expiresSoon(today: today, calendar: utc))
        #expect(!WarrantyStatus.lifetime.expiresSoon(today: today, calendar: utc))
        #expect(today.adding(days: 3, calendar: utc) == CalendarDay(year: 2026, month: 12, day: 2))
    }

    @Test func purchaseInfoDetection() throws {
        var entity = try decode(Entity.self, "entity-item")
        entity.purchasePrice = 0; entity.purchaseFrom = ""; entity.purchaseDate = nil
        entity.lifetimeWarranty = false; entity.warrantyExpires = nil; entity.warrantyDetails = ""
        entity.soldDate = nil; entity.soldPrice = 0; entity.soldTo = ""; entity.soldNotes = ""
        #expect(!entity.hasPurchaseOrWarrantyInfo)
        entity.lifetimeWarranty = true
        #expect(entity.hasPurchaseOrWarrantyInfo)
    }

    @Test func updateSendsWarrantyFields() throws {
        var update = EntityUpdate(entity: try decode(Entity.self, "entity-item"))
        update.purchasePrice = 129.9
        update.purchaseDate = CalendarDay(year: 2024, month: 3, day: 14)
        update.warrantyExpires = nil
        update.lifetimeWarranty = true
        update.warrantyDetails = "Makita, 3 ans"
        let json = try #require(JSONSerialization.jsonObject(with: HomeboxCoding.makeEncoder().encode(update)) as? [String: Any])
        #expect(json["purchasePrice"] as? Double == 129.9)
        #expect(json["purchaseDate"] as? String == "2024-03-14")
        #expect(json["warrantyExpires"] as? String == "") // cleared
        #expect(json["lifetimeWarranty"] as? Bool == true)
    }

    @Test func csvExport() throws {
        let id1 = UUID(), id2 = UUID()
        let lines = [
            "HB.import_ref,HB.location,HB.name,HB.asset_id,HB.warranty_expires,HB.lifetime_warranty,HB.url,HB.notes",
            ",Garage / Établi,\"Perceuse, sans fil\",000-012,2026-12-10,false,http://h:7745/item/\(id1.uuidString.lowercased()),\"ligne 1\nligne \"\"2\"\"\"",
            ",Cuisine,Robot,000-013,,true,/item/\(id2.uuidString.lowercased()),",
            ",Garage,Garage,,,false,http://h:7745/location/\(UUID().uuidString.lowercased()),",
        ]
        let csv = lines.joined(separator: "\r\n") + "\r\n"
        let rows = WarrantyRow.parse(csv: Data(csv.utf8))
        #expect(rows.map(\.id) == [id1, id2]) // the location row is skipped
        #expect(rows[0].name == "Perceuse, sans fil")
        #expect(rows[0].assetID == AssetID(rawValue: 12))
        #expect(rows[0].expires == CalendarDay(year: 2026, month: 12, day: 10))
        #expect(rows[0].status(today: today).expiresSoon(today: today, calendar: utc))
        #expect(rows[1].lifetime && rows[1].expires == nil)
        #expect(CSV.parse(csv)[1][7] == "ligne 1\nligne \"2\"")
        #expect(WarrantyRow.parse(csv: Data()).isEmpty)
    }

    @Test func groupDecoding() throws {
        let json = #"{"id":"e40ce38b-b038-419f-a4d4-4cab9f9d3091","name":"Maison","currency":"CHF","createdAt":"2026-11-29T14:55:54+01:00"}"#
        let group = try HomeboxCoding.makeDecoder().decode(HomeboxGroup.self, from: Data(json.utf8))
        #expect(group.currency == "CHF")
    }
}

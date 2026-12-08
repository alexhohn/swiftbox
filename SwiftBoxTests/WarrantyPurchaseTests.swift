import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample
private typealias Demo = MockInventoryAPI.DemoText

@MainActor
@Suite("Purchase and warranty")
struct WarrantyPurchaseTests {
    private func defaults() -> LastLocationStore {
        LastLocationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }

    @Test func currencyComesFromTheCollection() async throws {
        let api = MockInventoryAPI()
        api.currency = "eur"
        let store = InventoryStore()
        try await store.load(api: api)
        #expect(store.currencyCode == "EUR")

        let fallback = InventoryStore()
        let noCurrency = MockInventoryAPI()
        noCurrency.currency = nil
        try await fallback.load(api: noCurrency)
        #expect(fallback.currencyCode == "CHF")
    }

    @Test func moneyFormatting() {
        let text = Money.format(129.9, currency: "CHF", locale: Locale(identifier: "fr_CH"))
        #expect(text.contains("129.90") || text.contains("129,90"))
        #expect(text.contains("CHF"))
    }

    @Test func editorLoadsAndSavesPurchaseFields() async throws {
        let api = MockInventoryAPI()
        let drill = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        #expect(model.purchasePrice == 189.9)
        #expect(model.purchaseFrom == "Brico+Loisirs")
        #expect(model.warrantyExpires == drill.warrantyExpires)
        model.purchasePrice = 149.5
        model.purchaseDate = CalendarDay(year: 2024, month: 3, day: 14)
        _ = try await model.save(api: api)
        let sent = try #require(api.updates.last)
        #expect(sent.purchasePrice == 149.5)
        #expect(sent.purchaseDate == CalendarDay(year: 2024, month: 3, day: 14))
        #expect(sent.warrantyExpires == drill.warrantyExpires)
        #expect(!sent.lifetimeWarranty)
    }

    @Test func lifetimeWarrantyClearsTheEndDate() async throws {
        let api = MockInventoryAPI()
        let drill = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        model.lifetimeWarranty = true
        let saved = try await model.save(api: api)
        let sent = try #require(api.updates.last)
        #expect(sent.lifetimeWarranty && sent.warrantyExpires == nil)
        #expect(saved.warrantyStatus(today: .today()) == .lifetime)
    }

    @Test func newItemGetsPurchaseInfoWithAPut() async throws {
        let api = MockInventoryAPI()
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: defaults())
        model.name = "Lave-linge"
        #expect(!model.hasPurchaseOrWarranty)
        model.purchasePrice = 799
        model.warrantyExpires = CalendarDay(year: 2028, month: 5, day: 1)
        _ = try await model.save(api: api)
        let sent = try #require(api.updates.last)
        #expect(sent.purchasePrice == 799)
        #expect(sent.warrantyExpires == CalendarDay(year: 2028, month: 5, day: 1))
    }

    @Test func noPurchaseInfoNoExtraRequest() async throws {
        let api = MockInventoryAPI()
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: defaults())
        model.name = "Gourde"
        _ = try await model.save(api: api)
        #expect(api.updates.isEmpty)
    }

    @Test func negativePriceCannotBeSaved() {
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: defaults())
        model.name = "Lampe"
        model.purchasePrice = -1
        #expect(!model.canSave)
    }

    @Test func warrantyEndingSoonList() async throws {
        let api = MockInventoryAPI()
        let today = CalendarDay.today()
        let index = try #require(api.items.firstIndex { $0.name == Demo.extensionCord })
        api.items[index].warrantyExpires = today.adding(days: 3)              // soonest
        let robot = try #require(api.items.firstIndex { $0.name == Demo.standMixer })
        api.items[robot].warrantyExpires = today.adding(days: 45)             // too far
        let screws = try #require(api.items.firstIndex { $0.name == Demo.screwsBox })
        api.items[screws].warrantyExpires = today.adding(days: -2)            // expired
        let model = WarrantyReminderModel()
        try await model.load(api: api, today: today)
        // The drill expires in 12 days (sample data).
        #expect(model.rows.map(\.name) == [Demo.extensionCord, Demo.drill])
        #expect(WarrantyReminderModel.daysLeft(until: try #require(today.adding(days: 3)), today: today) == 3)
    }

    @Test func badgeStates() {
        let today = CalendarDay(year: 2026, month: 11, day: 29)
        #expect(WarrantyStatus(lifetime: true, expires: nil, today: today) == .lifetime)
        let past = CalendarDay(year: 2025, month: 1, day: 1)
        #expect(WarrantyStatus(lifetime: false, expires: past, today: today) == .expired(past))
    }
}

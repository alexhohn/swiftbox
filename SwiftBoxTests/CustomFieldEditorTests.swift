import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample
private typealias Demo = MockInventoryAPI.DemoText

@MainActor
@Suite("Custom fields in the editor")
struct CustomFieldEditorTests {
    private func defaults() -> LastLocationStore {
        LastLocationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }
    let today = CalendarDay(year: 2026, month: 11, day: 29)

    @Test func editLoadsTypedFields() async throws {
        let api = MockInventoryAPI()
        let drill = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        #expect(model.fields.map(\.name) == [Demo.voltage, Demo.batteries, Demo.lentOut, Demo.nextService])
        #expect(model.fields[1].value == .number(2))
        #expect(model.fields[2].value == .boolean(false))
        #expect(model.fields.allSatisfy { $0.serverID != nil })
    }

    @Test func editInPlaceKeepsIDs() async throws {
        let api = MockInventoryAPI()
        let drill = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        model.fields[0].value = .text("20 V")
        model.addField(kind: .number, today: today)
        model.fields[4].name = "Poids (kg)"
        model.fields[4].value = .number(1.8)
        _ = try await model.save(api: api)
        let sent = try #require(api.updates.last).fields
        #expect(sent.prefix(4).map(\.id) == drill.fields.map(\.id))
        #expect(sent[0].textValue == "20 V")
        #expect(sent[4].id == nil && sent[4].type == "number" && sent[4].textValue == "1.8")
    }

    @Test func reorderAndDeleteRecreateInOrder() async throws {
        let api = MockInventoryAPI()
        let drill = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        model.moveFields(from: [3], to: 0)   // date first
        model.deleteFields(at: [1])          // remove the voltage
        _ = try await model.save(api: api)
        let sent = try #require(api.updates.last).fields
        #expect(sent.map(\.name) == [Demo.nextService, Demo.batteries, Demo.lentOut])
        #expect(sent.allSatisfy { $0.id == nil }) // server keeps creation order
        #expect(sent[0].type == "time")
    }

    @Test func changingTypeConvertsTheValue() {
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: defaults())
        model.addField(kind: .text, today: today)
        model.fields[0].value = .text("3")
        model.changeKind(of: model.fields[0].id, to: .number, today: today)
        #expect(model.fields[0].value == .number(3))
        model.changeKind(of: model.fields[0].id, to: .date, today: today)
        #expect(model.fields[0].value == .date(today))
    }

    @Test func fieldsNeedANameToSave() {
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: defaults())
        model.name = "Lampe"
        model.addField(today: today)
        #expect(!model.canSave)
        model.fields[0].name = "Couleur"
        #expect(model.canSave)
        model.fields[0].value = .text(String(repeating: "x", count: 501))
        #expect(!model.canSave)
    }

    @Test func newItemGetsFieldsWithASecondRequest() async throws {
        let api = MockInventoryAPI()
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: defaults())
        model.name = "Vélo"
        model.addField(kind: .boolean, today: today)
        model.fields[0].name = "Électrique"
        model.fields[0].value = .boolean(true)
        let saved = try await model.save(api: api)
        #expect(api.created.count == 1)
        let sent = try #require(api.updates.last)
        #expect(sent.id == saved.id)
        #expect(sent.fields.map(\.name) == ["Électrique"])
        #expect(sent.fields.first?.booleanValue == true)
        #expect(saved.fields.first?.value == .boolean(true))
    }

    @Test func noFieldsNoExtraRequest() async throws {
        let api = MockInventoryAPI()
        let model = ItemEditorModel(mode: .create(locationID: nil), lastLocation: defaults())
        model.name = "Gourde"
        _ = try await model.save(api: api)
        #expect(api.updates.isEmpty)
    }
}

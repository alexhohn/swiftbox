import Foundation
import Testing
@testable import HomeboxKit

@Suite("Custom fields")
struct CustomFieldTests {
    let today = CalendarDay(year: 2026, month: 11, day: 29)

    @Test func writesTextValueForTheWebApp() {
        let number = EntityField(name: "Puissance", value: .number(1.5))
        #expect(number.type == "number")
        #expect(number.textValue == "1.5")
        #expect(number.numberValue == 2)
        #expect(EntityField(name: "N", value: .number(12)).textValue == "12")
        let flag = EntityField(name: "Sous garantie", value: .boolean(true))
        #expect(flag.type == "boolean" && flag.booleanValue && flag.textValue == "true")
        let date = EntityField(name: "Révision", value: .date(CalendarDay(year: 2024, month: 3, day: 14)))
        #expect(date.type == "time" && date.textValue == "2024-03-14")
        #expect(EntityField(name: "Note", value: .text("bleu")).type == "text")
    }

    @Test func readsTypedValuesAndWebAppFields() {
        #expect(EntityField(type: "number", name: "n", textValue: "1.5", numberValue: 2).value == .number(1.5))
        #expect(EntityField(type: "number", name: "n", textValue: "", numberValue: 7).value == .number(7))
        #expect(EntityField(type: "boolean", name: "b", booleanValue: true).value == .boolean(true))
        #expect(EntityField(type: "time", name: "d", textValue: "2024-03-14").value == .date(CalendarDay(year: 2024, month: 3, day: 14)))
        #expect(EntityField(type: "time", name: "d", textValue: "bientôt").value == .text("bientôt"))
        // The web app writes everything as text.
        #expect(EntityField(type: "text", name: "t", textValue: "42").value == .text("42"))
    }

    @Test func roundTripThroughServerFields() {
        let values: [CustomFieldValue] = [.text("x"), .number(-3.25), .boolean(false), .date(today)]
        for value in values {
            #expect(EntityField(name: "f", value: value).value == value)
        }
    }

    @Test func typeConversionKeepsWhatItCan() {
        #expect(CustomFieldValue.text("12,5").converted(to: .number, today: today) == .number(12.5))
        #expect(CustomFieldValue.text("oui").converted(to: .boolean, today: today) == .boolean(true))
        #expect(CustomFieldValue.text("2024-03-14").converted(to: .date, today: today) == .date(CalendarDay(year: 2024, month: 3, day: 14)))
        #expect(CustomFieldValue.text("?").converted(to: .date, today: today) == .date(today))
        #expect(CustomFieldValue.number(3).converted(to: .text, today: today) == .text("3"))
    }

    @Test func fieldsKeepIDsUnlessReordered() throws {
        let entity = try decode(Entity.self, "entity-item")
        let a = EntityField(id: UUID(), type: "text", name: "A", textValue: "a")
        let b = EntityField(id: UUID(), type: "text", name: "B", textValue: "b")
        let original = [a, b]
        var update = EntityUpdate(entity: entity)

        var edited = a
        edited.textValue = "a2"
        update.setFields([edited, b, EntityField(name: "C", value: .text("c"))], original: original)
        #expect(update.fields.map(\.id) == [a.id, b.id, nil]) // in place, new one appended

        update.setFields([b], original: original) // A deleted
        #expect(update.fields.map(\.id) == [b.id])

        update.setFields([b, a], original: original) // reordered
        #expect(update.fields.map(\.name) == ["B", "A"])
        #expect(update.fields.allSatisfy { $0.id == nil })

        update.setFields([EntityField(name: "Z", value: .text("z")), a, b], original: original) // new one first
        #expect(update.fields.allSatisfy { $0.id == nil })
    }
}

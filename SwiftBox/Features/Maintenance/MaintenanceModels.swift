import Foundation
import HomeboxKit
import Observation

extension MaintenanceEntry {
    /// Planned, not done, and the planned day is before today.
    func isOverdue(today: CalendarDay) -> Bool {
        guard !isCompleted, let scheduledDate else { return false }
        return scheduledDate < today
    }

    /// Upcoming first (soonest first), then done (most recent first).
    static func displayOrder(_ lhs: MaintenanceEntry, _ rhs: MaintenanceEntry) -> Bool {
        switch (lhs.isCompleted, rhs.isCompleted) {
        case (false, true): return true
        case (true, false): return false
        case (false, false):
            return (lhs.scheduledDate ?? .distantFuture) < (rhs.scheduledDate ?? .distantFuture)
        case (true, true):
            return (lhs.completedDate ?? .distantPast) > (rhs.completedDate ?? .distantPast)
        }
    }
}

extension CalendarDay {
    static let distantFuture = CalendarDay(year: 9999, month: 12, day: 31)
    static let distantPast = CalendarDay(year: 1, month: 1, day: 1)
}

/// Maintenance log of one item.
@MainActor
@Observable
final class MaintenanceModel {
    let entityID: UUID
    private(set) var entries: [MaintenanceEntry] = []
    private(set) var hasLoaded = false
    var errorMessage: String?

    init(entityID: UUID) {
        self.entityID = entityID
    }

    var upcoming: [MaintenanceEntry] { entries.filter { !$0.isCompleted } }
    var done: [MaintenanceEntry] { entries.filter(\.isCompleted) }

    func load(api: any InventoryAPI) async throws {
        entries = try await api.maintenance(entityID: entityID, status: .both).sorted(by: MaintenanceEntry.displayOrder)
        hasLoaded = true
        errorMessage = nil
    }

    /// Creates (`editing == nil`) or updates an entry.
    func save(_ input: MaintenanceInput, editing: MaintenanceEntry?, api: any InventoryAPI) async throws {
        if let editing {
            let updated = try await api.updateMaintenance(id: editing.id, input)
            if let index = entries.firstIndex(where: { $0.id == editing.id }) { entries[index] = updated }
        } else {
            entries.append(try await api.createMaintenance(entityID: entityID, input))
        }
        entries.sort(by: MaintenanceEntry.displayOrder)
    }

    func markDone(_ entry: MaintenanceEntry, today: CalendarDay = .today(), api: any InventoryAPI) async throws {
        var input = MaintenanceInput(entry: entry)
        input.completedDate = today
        try await save(input, editing: entry, api: api)
    }

    func delete(_ entry: MaintenanceEntry, api: any InventoryAPI) async throws {
        try await api.deleteMaintenance(id: entry.id)
        entries.removeAll { $0.id == entry.id }
    }
}

/// "Upcoming maintenance" across the collection.
@MainActor
@Observable
final class UpcomingMaintenanceModel {
    private(set) var entries: [MaintenanceEntry] = []
    private(set) var hasLoaded = false
    var errorMessage: String?

    func load(api: any InventoryAPI) async throws {
        entries = try await api.allMaintenance(status: .scheduled)
            .filter { !$0.isCompleted }
            .sorted(by: MaintenanceEntry.displayOrder)
        hasLoaded = true
        errorMessage = nil
    }

    func overdue(today: CalendarDay = .today()) -> [MaintenanceEntry] { entries.filter { $0.isOverdue(today: today) } }
    func later(today: CalendarDay = .today()) -> [MaintenanceEntry] { entries.filter { !$0.isOverdue(today: today) } }

    func markDone(_ entry: MaintenanceEntry, today: CalendarDay = .today(), api: any InventoryAPI) async throws {
        var input = MaintenanceInput(entry: entry)
        input.completedDate = today
        _ = try await api.updateMaintenance(id: entry.id, input)
        entries.removeAll { $0.id == entry.id }
    }
}

/// Form state of the maintenance editor.
struct MaintenanceDraft: Equatable {
    var name = ""
    var description = ""
    var cost: Double?
    var scheduledDate: CalendarDay? = .today()
    var completedDate: CalendarDay?

    init() {}

    init(entry: MaintenanceEntry) {
        name = entry.name
        description = entry.description
        cost = entry.cost == 0 ? nil : entry.cost
        scheduledDate = entry.scheduledDate
        completedDate = entry.completedDate
    }

    var input: MaintenanceInput {
        MaintenanceInput(name: name.trimmingCharacters(in: .whitespacesAndNewlines), description: description,
                         cost: cost ?? 0, scheduledDate: scheduledDate, completedDate: completedDate)
    }

    var isValid: Bool { input.isValid }
}

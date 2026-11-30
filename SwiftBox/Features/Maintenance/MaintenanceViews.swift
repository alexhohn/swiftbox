import HomeboxKit
import SwiftUI

/// One maintenance entry: name, date and status.
struct MaintenanceRow: View {
    let entry: MaintenanceEntry
    var itemName: String?
    var currency: String
    var today = CalendarDay.today()

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name)
                if let itemName {
                    Text(itemName).font(.subheadline).foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    Text(dateText).foregroundStyle(entry.isOverdue(today: today) ? Color.red : .secondary)
                    if entry.cost != 0 {
                        Text("·").foregroundStyle(.secondary)
                        Text(Money.format(entry.cost, currency: currency)).foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        if entry.isCompleted { return "checkmark.circle.fill" }
        return entry.isOverdue(today: today) ? "exclamationmark.circle.fill" : "clock"
    }

    private var color: Color {
        if entry.isCompleted { return .green }
        return entry.isOverdue(today: today) ? .red : .accentColor
    }

    private var dateText: String {
        func format(_ day: CalendarDay) -> String {
            day.date?.formatted(.dateTime.day().month(.abbreviated).year()) ?? day.description
        }
        if let done = entry.completedDate { return String(localized: "Done on \(format(done))") }
        if let planned = entry.scheduledDate {
            return entry.isOverdue(today: today)
                ? String(localized: "Overdue since \(format(planned))")
                : String(localized: "Planned for \(format(planned))")
        }
        return ""
    }
}

/// "Maintenance" on the item screen.
struct MaintenanceSection: View {
    let entityID: UUID
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var model: MaintenanceModel
    @State private var editing: MaintenanceEditorTarget?
    @State private var pendingDeletion: MaintenanceEntry?

    init(entityID: UUID) {
        self.entityID = entityID
        _model = State(initialValue: MaintenanceModel(entityID: entityID))
    }

    var body: some View {
        Section {
            ForEach(model.entries) { entry in
                Button { editing = .edit(entry) } label: {
                    MaintenanceRow(entry: entry, currency: store.currencyCode).foregroundStyle(.primary)
                }
                .swipeActions(edge: .leading) {
                    if !entry.isCompleted {
                        Button("Mark as Done", systemImage: "checkmark") { run { try await model.markDone(entry, api: $0) } }
                            .tint(.green)
                    }
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = entry }
                }
            }
            Button {
                editing = .create
            } label: {
                Label("Add Maintenance", systemImage: "plus.circle.fill")
            }
            .disabledWhenOffline()
            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.footnote)
            }
        } header: {
            Text("Maintenance")
        }
        .task { if !model.hasLoaded { run { try await model.load(api: $0) } } }
        .sheet(item: $editing) { target in
            MaintenanceEditorView(target: target) { input in
                try await save(input, editing: target.entry)
            }
        }
        .confirmationDialog(
            "Delete this maintenance?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { entry in
            Button("Delete “\(entry.name)”", role: .destructive) { run { try await model.delete(entry, api: $0) } }
        }
    }

    private func save(_ input: MaintenanceInput, editing entry: MaintenanceEntry?) async throws {
        guard let api = session.api else { return }
        try await model.save(input, editing: entry, api: api)
    }

    private func run(_ operation: @escaping @MainActor (any InventoryAPI) async throws -> Void) {
        Task {
            if let message = await session.run(operation) { model.errorMessage = message }
        }
    }
}

enum MaintenanceEditorTarget: Identifiable {
    case create
    case edit(MaintenanceEntry)

    var id: String {
        if case .edit(let entry) = self { return entry.id.uuidString }
        return "new"
    }

    var entry: MaintenanceEntry? {
        if case .edit(let entry) = self { return entry }
        return nil
    }
}

/// Sheet to plan or record a maintenance.
struct MaintenanceEditorView: View {
    let target: MaintenanceEditorTarget
    var save: (MaintenanceInput) async throws -> Void
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MaintenanceDraft
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(target: MaintenanceEditorTarget, save: @escaping (MaintenanceInput) async throws -> Void) {
        self.target = target
        self.save = save
        _draft = State(initialValue: target.entry.map(MaintenanceDraft.init(entry:)) ?? MaintenanceDraft())
    }

    var body: some View {
        NavigationStack {
            Form {
                OfflineEditingNotice()
                Section {
                    TextField("Task (e.g. Oil change)", text: $draft.name).font(.headline)
                    LabeledContent("Cost") {
                        HStack(spacing: 6) {
                            TextField("0.00", value: $draft.cost, format: .number.precision(.fractionLength(0...2)))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                            Text(store.currencyCode).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    OptionalDatePicker(title: "Planned Date", day: $draft.scheduledDate)
                    OptionalDatePicker(title: "Done Date", day: $draft.completedDate)
                } footer: {
                    Text("Set a planned date, a done date, or both.")
                }
                Section("Description") {
                    TextField("Description", text: $draft.description, axis: .vertical).lineLimit(2...6)
                }
                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            .navigationTitle(target.entry == nil ? "New Maintenance" : "Edit Maintenance")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save", systemImage: "checkmark") { submit() }
                            .disabled(!draft.isValid)
                            .disabledWhenOffline()
                    }
                }
            }
        }
    }

    private func submit() {
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                try await save(draft.input)
                dismiss()
            } catch {
                errorMessage = await session.message(for: error)
            }
        }
    }
}

/// Settings › Upcoming maintenance: every planned task, overdue first.
struct UpcomingMaintenanceView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var model = UpcomingMaintenanceModel()

    var body: some View {
        List {
            let overdue = model.overdue()
            if !overdue.isEmpty {
                Section("Overdue") { rows(overdue) }
            }
            let later = model.later()
            if !later.isEmpty {
                Section("Upcoming") { rows(later) }
            }
        }
        .overlay {
            if model.entries.isEmpty {
                if let message = model.errorMessage {
                    ContentUnavailableView {
                        Label("Cannot Load Maintenance", systemImage: "wifi.exclamationmark")
                    } description: { Text(message) } actions: {
                        Button("Retry") { Task { await load() } }.buttonStyle(.borderedProminent)
                    }
                } else if !model.hasLoaded {
                    ProgressView()
                } else {
                    ContentUnavailableView("Nothing Planned", systemImage: "wrench.and.screwdriver",
                                           description: Text("Plan maintenance from an item's screen."))
                }
            }
        }
        .navigationTitle("Upcoming Maintenance")
        .task { await load() }
        .refreshable { await load() }
    }

    @ViewBuilder
    private func rows(_ entries: [MaintenanceEntry]) -> some View {
        ForEach(entries) { entry in
            Group {
                if let itemID = entry.itemID {
                    NavigationLink(value: Route.item(itemID)) {
                        MaintenanceRow(entry: entry, itemName: entry.itemName, currency: store.currencyCode)
                    }
                } else {
                    MaintenanceRow(entry: entry, itemName: entry.itemName, currency: store.currencyCode)
                }
            }
            .swipeActions(edge: .leading) {
                Button("Mark as Done", systemImage: "checkmark") {
                    Task {
                        if let message = await session.run({ try await model.markDone(entry, api: $0) }) {
                            model.errorMessage = message
                        }
                    }
                }
                .tint(.green)
            }
        }
    }

    private func load() async {
        if let message = await session.run({ try await model.load(api: $0) }) { model.errorMessage = message }
    }
}

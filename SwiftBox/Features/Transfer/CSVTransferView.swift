import HomeboxKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Import & Export (CSV).
struct CSVTransferView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var model = CSVTransferModel()
    @State private var showImporter = false
    @State private var confirmImport = false

    var body: some View {
        Form {
            OfflineEditingNotice()
            exportSection
            importSection
            if let pending = model.pending {
                pendingSection(pending)
            }
            if let result = model.result {
                resultSection(result)
            }
        }
        .navigationTitle("Import & Export")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { result in
            switch result {
            case let .success(url): model.choose(fileAt: url)
            case .failure: model.fileProblem = String(localized: "The file could not be read.")
            }
        }
        .confirmationDialog(confirmTitle, isPresented: $confirmImport, titleVisibility: .visible) {
            Button("Import") { Task { await runImport() } }
        } message: {
            Text("Items are added to this collection, with any missing locations and tags. Rows with an import reference update the item imported with it before. This cannot be undone from the app.")
        }
    }

    private var confirmTitle: String {
        let count = model.pending?.preview.rowCount ?? 0
        return String(localized: "Import \(count) rows?")
    }

    // MARK: Export

    private var exportSection: some View {
        Section {
            Button {
                Task {
                    model.errorMessage = nil
                    if let message = await session.run({ try await model.export(api: $0) }) { model.errorMessage = message }
                }
            } label: {
                HStack {
                    Label("Export Inventory", systemImage: "square.and.arrow.up.on.square")
                    Spacer()
                    if model.isExporting { ProgressView() }
                }
            }
            .disabled(model.isExporting)
            .disabledWhenOffline()
            if let exported = model.exported {
                ShareLink(item: exported.url) {
                    Label {
                        VStack(alignment: .leading) {
                            Text("Share \(exported.url.lastPathComponent)")
                            if let rows = exported.rowCount {
                                Text("\(rows) rows (items and locations)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "doc.text")
                    }
                }
            }
        } header: {
            Text("CSV Export")
        } footer: {
            Text("A CSV file made by your server, in the Homebox format: it can be opened in a spreadsheet or imported again.")
        }
    }

    // MARK: Import

    private var importSection: some View {
        Section {
            Button {
                model.fileProblem = nil
                showImporter = true
            } label: {
                Label("Choose a CSV File…", systemImage: "doc.badge.plus")
            }
            .disabled(model.isImporting)
            .disabledWhenOffline()
            if let problem = model.fileProblem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if let message = model.errorMessage {
                Label(message, systemImage: "xmark.octagon")
                    .foregroundStyle(.red)
            }
        } header: {
            Text("CSV Import")
        } footer: {
            Text("Homebox CSV format, with HB.name, HB.location, HB.tags… columns. Nothing is sent before you confirm.")
        }
    }

    private func pendingSection(_ pending: CSVTransferModel.PendingImport) -> some View {
        Section {
            LabeledContent("File", value: pending.filename)
            LabeledContent("Rows", value: "\(pending.preview.rowCount)")
            if !pending.preview.sampleNames.isEmpty {
                LabeledContent("For Example", value: pending.preview.sampleNames.joined(separator: ", "))
            }
            if pending.preview.rowsWithImportRef > 0 {
                LabeledContent("With Import Reference", value: "\(pending.preview.rowsWithImportRef)")
            }
            if !pending.preview.locations.isEmpty {
                LabeledContent("Locations", value: "\(pending.preview.locations.count)")
            }
            if !pending.preview.tags.isEmpty {
                LabeledContent("Tags", value: "\(pending.preview.tags.count)")
            }
            Button {
                confirmImport = true
            } label: {
                HStack {
                    Label("Import…", systemImage: "square.and.arrow.down")
                    Spacer()
                    if model.isImporting { ProgressView() }
                }
            }
            .disabled(model.isImporting)
            .disabledWhenOffline()
            Button("Cancel", role: .cancel) { model.cancelImport() }
                .disabled(model.isImporting)
        } header: {
            Text("Ready to Import")
        }
    }

    private func resultSection(_ result: CSVTransferModel.ImportResult) -> some View {
        Section {
            Label("Import finished", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
            LabeledContent("File", value: result.filename)
            LabeledContent("Rows Sent", value: "\(result.rowCount)")
            if let before = result.itemsBefore, let after = result.itemsAfter, let added = result.itemsAdded {
                LabeledContent("New Items", value: "\(added)")
                LabeledContent("Items in Collection", value: "\(before) → \(after)")
            }
        } header: {
            Text("Result")
        } footer: {
            if let added = result.itemsAdded, added < result.rowCount {
                Text("The other rows updated items imported before, or were locations.")
            }
        }
    }

    private func runImport() async {
        model.errorMessage = nil
        if let message = await session.run({ try await model.confirmImport(api: $0) }) {
            model.errorMessage = message
            return
        }
        if let api = session.api { await store.didChange(api: api) }
    }
}

#if DEBUG
#Preview {
    NavigationStack { CSVTransferView() }.previewEnvironment()
}
#endif

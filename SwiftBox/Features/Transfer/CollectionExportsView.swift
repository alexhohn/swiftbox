import HomeboxKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Collection Backup: tracked server-side zip exports and imports.
struct CollectionExportsView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var jobs: [CollectionExport] = []
    @State private var isLoading = true
    @State private var isStarting = false
    @State private var downloaded: URL?
    @State private var showImporter = false
    @State private var pendingZip: (data: Data, filename: String)?
    @State private var confirmImport = false
    @State private var pendingDeletion: CollectionExport?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            OfflineEditingNotice()
            Section {
                Button {
                    Task { await startExport() }
                } label: {
                    HStack {
                        Label("Back Up Collection", systemImage: "arrow.up.doc.on.clipboard")
                        Spacer()
                        if isStarting { ProgressView() }
                    }
                }
                .disabled(isStarting)
                .disabledWhenOffline()
                if let downloaded {
                    ShareLink(item: downloaded) {
                        Label("Share Collection Backup", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("Full Backup")
            } footer: {
                Text("The server writes a zip with every item, attachment and setting in this collection. Downloads are only available while the server keeps the job.")
            }

            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("Choose a Backup Zip…", systemImage: "doc.badge.plus")
                }
                .disabledWhenOffline()
            } header: {
                Text("Restore")
            } footer: {
                Text("A backup can only be imported into an empty collection. This cannot be undone from the app.")
            }

            Section("Jobs") {
                if isLoading {
                    ProgressView()
                } else if jobs.isEmpty {
                    Text("No Backups Yet").foregroundStyle(.secondary)
                } else {
                    ForEach(jobs) { job in
                        JobRow(job: job, onDownload: { Task { await download(job) } })
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = job }
                                    .disabledWhenOffline()
                            }
                    }
                }
            }
        }
        .navigationTitle("Collection Backup")
        .task { await load() }
        .refreshable { await load() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
            switch result {
            case let .success(url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    pendingZip = (try Data(contentsOf: url), url.lastPathComponent)
                    confirmImport = true
                } catch {
                    errorMessage = String(localized: "The file could not be read.")
                }
            case .failure:
                errorMessage = String(localized: "The file could not be read.")
            }
        }
        .confirmationDialog("Restore this backup?", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("Restore", role: .destructive) {
                if let pendingZip { Task { await restore(pendingZip) } }
            }
        } message: {
            if let pendingZip {
                Text("“\(pendingZip.filename)” will replace the contents of this collection once the server finishes the job.")
            }
        }
        .confirmationDialog(
            "Delete this job?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { job in
            Button("Delete", role: .destructive) { Task { await remove(job) } }
        } message: { _ in
            Text("The downloaded file, if any, is not deleted.")
        }
        .alert(
            "Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private func load() async {
        var list: [CollectionExport] = []
        let message = await session.run { list = try await $0.collectionExports() }
        isLoading = false
        if let message {
            errorMessage = message
        } else {
            jobs = list
        }
    }

    private func startExport() async {
        isStarting = true
        defer { isStarting = false }
        var job: CollectionExport?
        let message = await session.run { job = try await $0.startCollectionExport() }
        if let message {
            errorMessage = message
            return
        }
        // `load()` already contains the new job: the server (and the offline
        // cache) list it. Inserting it again would show the export twice.
        await load()
        if let job { await poll(job) }
    }

    /// Refreshes a pending job a few times so the user sees progress.
    private func poll(_ job: CollectionExport) async {
        guard !job.isFinished else { return }
        for _ in 0..<8 {
            try? await Task.sleep(for: .seconds(2))
            var updated: CollectionExport?
            let message = await session.run { updated = try await $0.collectionExport(id: job.id) }
            if let message {
                errorMessage = message
                return
            }
            guard let updated else { return }
            jobs.firstIndex { $0.id == job.id }.map { jobs[$0] = updated }
            if updated.isFinished { break }
        }
    }

    private func download(_ job: CollectionExport) async {
        var data: Data?
        let message = await session.run { data = try await $0.downloadCollectionExport(id: job.id) }
        guard let message else {
            if let data {
                let url = FileManager.default.temporaryDirectory
                    .appending(path: "swiftbox-collection-\(Self.dateString(job.createdAt)).zip")
                try? data.write(to: url)
                downloaded = url
            }
            return
        }
        errorMessage = message
    }

    private func restore(_ zip: (data: Data, filename: String)) async {
        var job: CollectionExport?
        let message = await session.run { job = try await $0.importCollectionZip(zip.data, filename: zip.filename) }
        pendingZip = nil
        if let message {
            errorMessage = message
            return
        }
        await load()
        if let job { await poll(job) }
        Task {
            _ = await session.run { try await store.load(api: $0) }
        }
    }

    private func remove(_ job: CollectionExport) async {
        let message = await session.run { try await $0.deleteCollectionExport(id: job.id) }
        if let message {
            errorMessage = message
        } else {
            jobs.removeAll { $0.id == job.id }
        }
    }

    private static func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

private struct JobRow: View {
    let job: CollectionExport
    var onDownload: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(job.kind.capitalized, systemImage: job.kind == "import" ? "square.and.arrow.down" : "square.and.arrow.up")
                Spacer()
                Text(job.status.capitalized).font(.caption).foregroundStyle(.secondary)
            }
            if !job.isFinished {
                ProgressView(value: Double(job.progress) / 100)
            }
            if let error = job.error, !error.isEmpty {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            if job.isFinished && job.status.lowercased() != "failed" && job.kind != "import" {
                Button("Download", systemImage: "arrow.down.circle") { onDownload() }
                    .font(.caption)
            }
        }
        .padding(.vertical, 2)
    }
}

#if DEBUG
#Preview {
    NavigationStack { CollectionExportsView() }.previewEnvironment()
}
#endif

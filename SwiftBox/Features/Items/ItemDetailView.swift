import HomeboxKit
import QuickLook
import SwiftUI

struct ItemDetailView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model: ItemDetailModel
    @State private var isEditing = false
    @State private var showDuplicate = false
    @State private var showLabel = false
    @State private var showQRCode = false
    @State private var supportsLabels = false
    @State private var confirmDelete = false
    @State private var duplicateOptions = DuplicateOptions()
    @State private var previewURL: URL?
    @State private var openingAttachmentID: UUID?
    @State private var maintenanceModel: MaintenanceModel
    @State private var maintenanceEditing: MaintenanceEditorTarget?
    @State private var maintenancePendingDeletion: MaintenanceEntry?

    init(id: UUID) {
        _model = State(initialValue: ItemDetailModel(id: id))
        _maintenanceModel = State(initialValue: MaintenanceModel(entityID: id))
    }

    var body: some View {
        Group {
            if let entity = model.entity {
                content(entity)
            } else if let message = model.errorMessage {
                ContentUnavailableView {
                    Label("Cannot Load Item", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(model.entity?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.entity != nil {
                ToolbarItem(placement: .primaryAction) { actionsMenu }
            }
        }
        .sheet(isPresented: $isEditing) {
            if let entity = model.entity {
                ItemEditorView(mode: .edit(entity)) { updated in
                    model.apply(updated)
                }
            }
        }
        .sheet(isPresented: $showDuplicate) {
            NavigationStack {
                Form {
                    Section {
                        TextField("Name prefix", text: $duplicateOptions.copyPrefix)
                        Toggle("Copy attachments", isOn: $duplicateOptions.copyAttachments)
                        Toggle("Copy custom fields", isOn: $duplicateOptions.copyCustomFields)
                        Toggle("Copy maintenance", isOn: $duplicateOptions.copyMaintenance)
                    }
                }
                .navigationTitle("Duplicate Item")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showDuplicate = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Duplicate") { duplicate() }
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showLabel) {
            if let entity = model.entity {
                LabelPrintView(item: entity)
            }
        }
        .sheet(isPresented: $showQRCode) { qrCodeSheet }
        .sheet(item: $maintenanceEditing) { target in
            MaintenanceEditorView(target: target) { input in
                guard let api = session.api else { return }
                try await maintenanceModel.save(input, editing: target.entry, api: api)
            }
        }
        .confirmationDialog(
            "Delete this maintenance?",
            isPresented: Binding(
                get: { maintenancePendingDeletion != nil },
                set: { if !$0 { maintenancePendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: maintenancePendingDeletion
        ) { entry in
            Button("Delete “\(entry.name)”", role: .destructive) {
                Task {
                    if let message = await session.run({ try await maintenanceModel.delete(entry, api: $0) }) {
                        model.errorMessage = message
                    }
                }
            }
        }
        .confirmationDialog("Delete this item?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        }
        .quickLookPreview($previewURL)
        .task { if model.entity == nil { await load() } }
        .onChange(of: session.connectivity.inventoryRevision) { _, _ in
            // A quantity saved offline has just reached the server.
            guard !model.isSavingQuantity else { return }
            Task { await load() }
        }
        .refreshable { await load() }
        .alert(
            "Error",
            isPresented: Binding(
                get: { model.entity != nil && model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            ),
            presenting: model.errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    @ViewBuilder
    private var qrCodeSheet: some View {
        NavigationStack {
            Group {
                if let itemURL {
                    QRCodeSheet(url: itemURL)
                }
            }
            .navigationTitle("QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showQRCode = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    @ViewBuilder
    private var actionsMenu: some View {
        Menu {
            Button("Edit", systemImage: "pencil") { isEditing = true }
                .disabledWhenOffline()
            Button("Duplicate", systemImage: "doc.on.doc") { showDuplicate = true }
                .disabledWhenOffline()
            if supportsLabels {
                Button("Label", systemImage: "tag") { showLabel = true }
                    .disabledWhenOffline()
            }
            Button("QR Code", systemImage: "qrcode") { showQRCode = true }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                .disabledWhenOffline()
        } label: {
            Label("Actions", systemImage: "ellipsis.circle")
        }
    }

    /// The server URL is absent in demo mode; a placeholder still produces a
    /// scannable code for the sample item.
    private var itemURL: String? {
        guard let entity = model.entity else { return nil }
        let server = session.serverURL ?? URL(string: "https://homebox.local")!
        return server.appending(path: "item/\(entity.id.uuidString.lowercased())").absoluteString
    }

    /// Downloads the file, then opens it in QuickLook.
    private func open(_ attachment: Attachment, of entity: Entity) {
        openingAttachmentID = attachment.id
        Task {
            defer { openingAttachmentID = nil }
            let message = await session.run { api in
                let file = try await api.downloadAttachment(entityID: entity.id, attachmentID: attachment.id)
                previewURL = try AttachmentFiles.write(
                    file.data, attachmentID: attachment.id, title: attachment.title,
                    mimeType: file.mimeType ?? attachment.mimeType
                )
            }
            if let message { model.errorMessage = message }
        }
    }

    private func load() async {
        let message = await session.run { api in
            try await model.load(api: api)
            if session.isDemo {
                supportsLabels = true
            } else if let status = try? await api.status() {
                supportsLabels = status.labelPrinting ?? false
            } else {
                supportsLabels = false
            }
        }
        if let message { model.errorMessage = message }
        await loadMaintenanceIfNeeded()
    }

    /// The item loads before we know whether maintenance applies to it.
    private func loadMaintenanceIfNeeded() async {
        guard let entity = model.entity, !entity.isLocation, !maintenanceModel.hasLoaded else { return }
        if let message = await session.run({ try await maintenanceModel.load(api: $0) }) {
            maintenanceModel.errorMessage = message
        }
    }

    private func changeQuantity(by delta: Double) {
        Task {
            if let message = await session.run({ try await model.changeQuantity(by: delta, api: $0) }) {
                model.errorMessage = message
            } else {
                store.markItemsChanged()
            }
        }
    }

    private func duplicate() {
        showDuplicate = false
        Task {
            guard let id = model.entity?.id else { return }
            let options = duplicateOptions
            let message = await session.run { api in
                _ = try await api.duplicateEntity(id: id, options: options)
            }
            if let message {
                model.errorMessage = message
            } else {
                store.markItemsChanged()
                dismiss()
            }
        }
    }

    private func delete() {
        Task {
            guard let id = model.entity?.id else { return }
            let message = await session.run { api in
                try await api.deleteEntity(id: id)
            }
            if let message {
                model.errorMessage = message
            } else {
                store.markItemsChanged()
                dismiss()
            }
        }
    }

    @ViewBuilder
    private func content(_ entity: Entity) -> some View {
        List {
            Section {
                PhotoCarousel(entityID: entity.id, photos: model.photos)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(entity.name)
                        .font(.title2.bold())
                    if !entity.tags.isEmpty {
                        TagChips(tags: entity.tags)
                    }
                }
                .padding(.vertical, 4)

                HStack {
                    Label("Quantity", systemImage: "number")
                    Spacer()
                    QuantityControl(
                        quantity: entity.quantity,
                        canDecrement: model.canDecrement,
                        decrement: { changeQuantity(by: -1) },
                        increment: { changeQuantity(by: 1) }
                    )
                }

                Button { showQRCode = true } label: {
                    Label("QR Code", systemImage: "qrcode")
                }
                .accessibilityIdentifier("item.showQRCode")
            }

            Section {
                if let location = entity.location ?? entity.parent {
                    NavigationLink(value: Route.location(location.id)) {
                        LabeledContent {
                            Text(store.path(for: entity) ?? location.name)
                                .multilineTextAlignment(.trailing)
                        } label: {
                            Label("Location", systemImage: "mappin.and.ellipse")
                        }
                    }
                } else {
                    LabeledContent {
                        Text("None")
                    } label: {
                        Label("Location", systemImage: "mappin.and.ellipse")
                    }
                }
                if let assetId = entity.assetId {
                    LabeledContent {
                        Text(assetId.description).monospacedDigit()
                    } label: {
                        Label("Asset ID", systemImage: "barcode")
                    }
                }
            }

            if entity.hasPurchaseOrWarrantyInfo {
                PurchaseWarrantySection(entity: entity, currency: store.currencyCode)
            }

            if !entity.isLocation {
                MaintenanceSection(
                    model: maintenanceModel,
                    editing: $maintenanceEditing,
                    pendingDeletion: $maintenancePendingDeletion
                )
            }

            if !entity.description.isEmpty {
                Section("Description") {
                    Text(entity.description)
                        .textSelection(.enabled)
                }
            }

            ForEach(entity.documentsByKind, id: \.kind) { group in
                Section {
                    ForEach(group.attachments) { attachment in
                        Button {
                            open(attachment, of: entity)
                        } label: {
                            AttachmentRow(
                                title: attachment.title,
                                kind: group.kind,
                                isPDF: attachment.isPDF,
                                isLoading: openingAttachmentID == attachment.id
                            )
                        }
                        .disabled(openingAttachmentID != nil)
                    }
                } header: {
                    if group.kind == entity.documentsByKind.first?.kind {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Documents").font(.headline).textCase(nil).foregroundStyle(.primary)
                            Label(group.kind.pluralTitle, systemImage: group.kind.systemImage)
                        }
                    } else {
                        Label(group.kind.pluralTitle, systemImage: group.kind.systemImage)
                    }
                }
            }

            if !entity.fields.isEmpty {
                Section("Custom Fields") {
                    ForEach(Array(entity.fields.enumerated()), id: \.offset) { _, field in
                        CustomFieldRow(field: field)
                    }
                }
            }

            if !entity.notes.isEmpty {
                Section("Notes") {
                    Text(entity.notes)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

/// "Purchase and warranty", with a warranty badge.
struct PurchaseWarrantySection: View {
    let entity: Entity
    let currency: String
    var today = CalendarDay.today()

    var body: some View {
        Section("Purchase and Warranty") {
            let status = entity.warrantyStatus(today: today)
            if status != .none {
                WarrantyBadge(status: status, today: today)
            }
            if entity.purchasePrice != 0 {
                LabeledContent("Purchase Price", value: Money.format(entity.purchasePrice, currency: currency))
            }
            if !entity.purchaseFrom.isEmpty {
                LabeledContent("Purchased From", value: entity.purchaseFrom)
            }
            if let date = entity.purchaseDate?.date {
                LabeledContent("Purchase Date") { Text(date, format: .dateTime.day().month(.wide).year()) }
            }
            if !entity.warrantyDetails.isEmpty {
                LabeledContent("Warranty Details") {
                    Text(entity.warrantyDetails).multilineTextAlignment(.trailing)
                }
            }
            if let sold = entity.soldDate?.date {
                LabeledContent("Sold On") { Text(sold, format: .dateTime.day().month(.wide).year()) }
            }
            if entity.soldPrice != 0 {
                LabeledContent("Sold For", value: Money.format(entity.soldPrice, currency: currency))
            }
            if !entity.soldTo.isEmpty {
                LabeledContent("Sold To", value: entity.soldTo)
            }
        }
    }
}

/// « Garantie jusqu'au … », « Garantie à vie » or « Garantie expirée ».
struct WarrantyBadge: View {
    let status: WarrantyStatus
    let today: CalendarDay

    var body: some View {
        switch status {
        case .none:
            EmptyView()
        case .lifetime:
            badge(Text("Lifetime Warranty"), systemImage: "infinity", color: .accentColor)
        case .until(let end):
            let soon = status.expiresSoon(today: today)
            badge(
                Text("Warranty until \(end.date ?? .now, format: .dateTime.day().month(.wide).year())"),
                systemImage: soon ? "exclamationmark.shield" : "checkmark.shield",
                color: soon ? .orange : .accentColor
            )
        case .expired(let end):
            badge(
                Text("Warranty Expired (\(end.date ?? .now, format: .dateTime.day().month(.abbreviated).year()))"),
                systemImage: "xmark.shield",
                color: .secondary
            )
        }
    }

    private func badge(_ text: Text, systemImage: String, color: Color) -> some View {
        Label { text } icon: { Image(systemName: systemImage) }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.14), in: .capsule)
    }
}

/// One custom field on the detail screen, formatted for its type.
struct CustomFieldRow: View {
    let field: EntityField

    var body: some View {
        LabeledContent(field.name) {
            switch field.value {
            case .text(let text):
                if let url = URL(string: text), let scheme = url.scheme, ["http", "https"].contains(scheme.lowercased()) {
                    Link(text, destination: url).lineLimit(1)
                } else {
                    Text(text).textSelection(.enabled).multilineTextAlignment(.trailing)
                }
            case .number(let number):
                Text(number, format: .number.precision(.fractionLength(0...4))).monospacedDigit()
            case .boolean(let value):
                HStack(spacing: 6) {
                    Image(systemName: value ? "checkmark.circle.fill" : "xmark.circle")
                    Text(value ? "Yes" : "No")
                }
                .foregroundStyle(value ? Color.accentColor : .secondary)
            case .date(let day):
                if let date = day.date {
                    Text(date, format: .dateTime.day().month(.wide).year())
                } else {
                    Text(day.description)
                }
            }
        }
    }
}

/// − / + buttons around the quantity.
struct QuantityControl: View {
    let quantity: Double
    let canDecrement: Bool
    let decrement: () -> Void
    let increment: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button("Decrease", systemImage: "minus", action: decrement)
                .disabled(!canDecrement)
            Text(quantity, format: .number.precision(.fractionLength(0...2)))
                .font(.body.monospacedDigit().weight(.semibold))
                .frame(minWidth: 36)
                .contentTransition(.numericText(value: quantity))
                .animation(.snappy, value: quantity)
            Button("Increase", systemImage: "plus", action: increment)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .accessibilityElement(children: .contain)
        .accessibilityValue(Text(quantity, format: .number))
    }
}

/// Paged photos, or a placeholder when the item has none.
struct PhotoCarousel: View {
    @Environment(SessionModel.self) private var session
    let entityID: UUID
    let photos: [Attachment]

    var body: some View {
        Group {
            if photos.isEmpty {
                ZStack {
                    Rectangle().fill(.tint.opacity(0.1))
                    Label("No Photos", systemImage: "photo.on.rectangle")
                        .foregroundStyle(.secondary)
                }
            } else {
                TabView {
                    ForEach(photos) { photo in
                        CachedAttachmentImage(entityID: entityID, attachmentID: photo.id) {
                            ProgressView()
                        } failure: {
                            Image(systemName: "photo.badge.exclamationmark")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .accessibilityLabel(Text(photo.title))
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
            }
        }
        .frame(height: 280)
    }
}

/// Tags as small colored capsules.
struct TagChips: View {
    let tags: [Tag]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tags) { tag in
                    let color = Color(hex: tag.color) ?? .accentColor
                    Text(tag.name)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(color.opacity(0.18), in: .capsule)
                        .foregroundStyle(color)
                }
            }
        }
    }
}

/// The sheet opens first, then draws the code: no network call and no race
/// with the toolbar menu dismissal.
struct QRCodeSheet: View {
    let url: String
    @State private var image: UIImage?

    var body: some View {
        VStack(spacing: 16) {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .accessibilityIdentifier("item.qr.image")
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 240)
            .padding()
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))

            Text("Scan this code with the Homebox app to open this item.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .task { image = QRCodeImage.make(from: url) }
    }
}

extension CalendarDay {
    /// Midnight of this day in the current calendar.
    var date: Date? { Calendar.current.date(from: dateComponents) }

    init(date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }
}

extension Color {
    /// `#RRGGBB` or `RRGGBB`; `nil` for anything else (Homebox sends "" when unset).
    init?(hex: String) {
        var string = hex.trimmingCharacters(in: .whitespaces)
        if string.hasPrefix("#") { string.removeFirst() }
        guard string.count == 6, let value = UInt32(string, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

#if DEBUG
#Preview("Item") {
    NavigationStack {
        ItemDetailView(id: MockInventoryAPI.Sample.drillID)
            .inventoryDestinations()
    }
    .previewEnvironment()
}
#endif

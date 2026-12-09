import Foundation
import HomeboxKit
import SwiftUI

/// In-memory Homebox: the demo mode (App Review, trying the app without a
/// server), SwiftUI previews and unit tests. Records every write. Never
/// touches the network.
@MainActor
final class MockInventoryAPI: InventoryAPI {
    enum Sample {
        static let itemType = EntityType.sample(name: "Item", isLocation: false)
        static let locationType = EntityType.sample(name: "Location", isLocation: true)
        static let garageID = UUID(uuidString: "2919AF6E-4D31-4A23-BF36-9547C8A8A450")!
        static let workbenchID = UUID(uuidString: "BC62163E-6101-4163-BB70-D2F9CE55AF3B")!
        static let kitchenID = UUID(uuidString: "843FACEE-A737-464D-902B-BC6A4D2D55EA")!
        static let drillID = UUID(uuidString: "E40CE38B-B038-419F-A4D4-4CAB9F9D3091")!
        static let invoiceID = UUID(uuidString: "5A1E0F2B-77C4-4D2B-9A55-0B1E7C3D9F10")!
        static let toolsTag = Tag.sample(name: DemoText.tools, color: "#0F766E")
        static let warrantyTag = Tag.sample(name: DemoText.underWarranty, color: "#B45309")
        static let itemTemplateID = UUID(uuidString: "3D07D5BF-5BDF-4E61-9E3C-4880C7C13A8F")!
        static let memberID = UUID(uuidString: "A716B5E5-D3BA-4258-9A19-C4CF18203E46")!
        static let invitationID = UUID(uuidString: "9D8F2B27-14F1-4F5D-9E74-28365B5D48B7")!
        static let notifierID = UUID(uuidString: "2C7A8B14-9F60-4D8A-8E7C-0A6D5B3F1E22")!
        static let exportJobID = UUID(uuidString: "7B2A5C50-9F7E-4D20-8B4A-640F4E9F2D33")!
        static let consumableTypeID = UUID(uuidString: "18F4C659-4C4E-4CE1-8E11-3BD9DA7D0F2A")!
        static let productBarcode = "3600522058124"
    }

    /// Text of the demo inventory, translated like the rest of the app.
    enum DemoText {
        static let workbench = String(localized: "Workbench", comment: "Demo inventory location")
        static let kitchen = String(localized: "Kitchen", comment: "Demo inventory location")
        static let drill = String(localized: "Cordless drill", comment: "Demo inventory item")
        static let screwsBox = String(localized: "Box of 4×40 screws", comment: "Demo inventory item")
        static let extensionCord = String(localized: "10 m extension cord", comment: "Demo inventory item")
        static let standMixer = String(localized: "Stand mixer", comment: "Demo inventory item")
        static let coffeeMachine = String(localized: "Coffee machine", comment: "Demo inventory item")
        static let chefKnives = String(localized: "Chef's knives", comment: "Demo inventory item")
        static let roadBike = String(localized: "Road bike", comment: "Demo inventory item")
        static let mower = String(localized: "Lawn mower", comment: "Demo inventory item")
        static let spiritLevel = String(localized: "Spirit level", comment: "Demo inventory item")
        static let tools = String(localized: "Tools", comment: "Demo inventory tag")
        static let underWarranty = String(localized: "Under warranty", comment: "Demo inventory tag")
        static let voltage = String(localized: "Voltage", comment: "Demo inventory custom field")
        static let batteries = String(localized: "Batteries", comment: "Demo inventory custom field")
        static let lentOut = String(localized: "Lent out", comment: "Demo inventory custom field")
        static let nextService = String(localized: "Next service", comment: "Demo inventory custom field")
        static let drillDescription = String(localized: "Makita 18 V, two batteries.", comment: "Demo inventory item description")
        static let warrantyDetails = String(localized: "3 years, Makita registration", comment: "Demo inventory warranty details")
        static let invoiceFile = String(localized: "Brico receipt.pdf", comment: "Demo inventory attachment")
        static let manualFile = String(localized: "Makita manual.pdf", comment: "Demo inventory attachment")
        static let warrantyFile = String(localized: "3-year warranty.pdf", comment: "Demo inventory attachment")
        static let sharpenBlade = String(localized: "Sharpen the blade", comment: "Demo maintenance entry")
        static let oilChange = String(localized: "Oil change", comment: "Demo maintenance entry")
        static let annualService = String(localized: "Annual service", comment: "Demo maintenance entry")
        static let replaceBrushes = String(localized: "Replace the brushes", comment: "Demo maintenance entry")
        static let labelTemplate = String(localized: "50 × 25 label", comment: "Demo label template")
        static let labelTemplateDescription = String(localized: "Demo template", comment: "Demo label template description")
        static let continuousTape = String(localized: "Continuous tape 62 mm", comment: "Demo label preset")
        static let anyContent = String(localized: "Any content", comment: "Demo barcode format")
        static let shortCodes = String(localized: "Short codes", comment: "Demo barcode format")
        static let preview = String(localized: "Preview", comment: "Demo label preview")
        static let groupName = String(localized: "Home", comment: "Demo collection name")
        static let newCollection = String(localized: "New collection", comment: "Demo accepted invitation")
        static let templateName = String(localized: "Drill", comment: "Demo item template")
        static let templateDescription = String(localized: "Template for cordless tools", comment: "Demo item template description")
        static let templateNotes = String(localized: "Batteries included", comment: "Demo item template notes")
        static let templateDefaultDescription = String(localized: "Cordless tool", comment: "Demo item template default description")
        static let shampoo = String(localized: "Repairing shampoo", comment: "Demo product lookup")
        static let shampooDescription = String(localized: "250 ml bottle", comment: "Demo product lookup")
    }

    var types: [EntityType] = [Sample.itemType, Sample.locationType]
    var tagList: [Tag] = [Sample.toolsTag, Sample.warrantyTag]
    var treeItems: [TreeItem]
    var items: [Entity]
    var failUploads = false
    var error: Error?
    /// Called before each item is created; throw to make that one fail (tests).
    var willCreateEntity: ((EntityCreate) throws -> Void)?
    /// Delay before each response, to see loading states in previews.
    var latency: Duration = .zero

    private(set) var created: [EntityCreate] = []
    private(set) var updates: [EntityUpdate] = []
    private(set) var patches: [EntityPatch] = []
    private(set) var deletedEntities: [UUID] = []
    private(set) var duplicates: [(UUID, DuplicateOptions)] = []
    private(set) var labelRenders: [(UUID, LabelRenderRequest)] = []
    private(set) var templateItemsCreated: [(UUID, TemplateItemCreation)] = []
    private(set) var invitationCreations: [GroupInvitationCreation] = []
    private(set) var acceptedInvitations: [String] = []
    private(set) var removedMembers: [UUID] = []
    private(set) var revokedInvitations: [UUID] = []
    private(set) var uploads: [(UUID, AttachmentUpload)] = []
    private(set) var queries: [EntityQuery] = []
    private(set) var productSearches: [String] = []
    private(set) var qrCodesRequested: [String] = []
    private(set) var createdTypes: [EntityTypeCreate] = []
    private(set) var updatedTypes: [EntityTypeUpdate] = []
    private(set) var deletedTypes: [UUID] = []
    private(set) var notifierCreations: [NotifierCreate] = []
    private(set) var notifierUpdates: [(UUID, NotifierUpdate)] = []
    private(set) var deletedNotifiers: [UUID] = []
    private(set) var testedNotifierURLs: [String] = []
    private(set) var zipImports: [String] = []
    private(set) var exportsDeleted: [UUID] = []
    var submittedExportJobs: [CollectionExport] = []

    init(items: [Entity]? = nil) {
        let garage = Entity.sample(id: Sample.garageID, name: "Garage", type: Sample.locationType)
        let workbench = Entity.sample(id: Sample.workbenchID, name: DemoText.workbench, type: Sample.locationType, parent: garage)
        let kitchen = Entity.sample(id: Sample.kitchenID, name: DemoText.kitchen, type: Sample.locationType)
        let defaultItems = [
            Entity.sample(id: Sample.drillID, name: DemoText.drill, quantity: 1, parent: workbench,
                          tags: [Sample.toolsTag, Sample.warrantyTag], assetId: AssetID(rawValue: 12),
                          purchaseDate: CalendarDay(year: 2024, month: 3, day: 14),
                          description: DemoText.drillDescription),
            Entity.sample(name: DemoText.screwsBox, quantity: 3, parent: workbench, tags: [Sample.toolsTag]),
            Entity.sample(name: DemoText.extensionCord, quantity: 2, parent: garage),
            Entity.sample(name: DemoText.standMixer, quantity: 1, parent: kitchen),
        ]
        var items = items ?? defaultItems
        if let index = items.firstIndex(where: { $0.id == Sample.drillID }) {
            items[index].fields = [
                EntityField(id: UUID(), name: DemoText.voltage, value: .text("18 V")),
                EntityField(id: UUID(), name: DemoText.batteries, value: .number(2)),
                EntityField(id: UUID(), name: DemoText.lentOut, value: .boolean(false)),
                EntityField(id: UUID(), name: DemoText.nextService, value: .date(CalendarDay(year: 2027, month: 3, day: 1))),
            ]
            items[index].purchasePrice = 189.9
            items[index].purchaseFrom = "Brico+Loisirs"
            items[index].warrantyExpires = CalendarDay.today().adding(days: 12)
            items[index].warrantyDetails = DemoText.warrantyDetails
            items[index].attachments = [
                .sample(id: Sample.invoiceID, type: "receipt", title: DemoText.invoiceFile, mimeType: "application/pdf"),
                .sample(type: "manual", title: DemoText.manualFile, mimeType: "application/pdf"),
                .sample(type: "warranty", title: DemoText.warrantyFile, mimeType: "application/pdf"),
            ]
        }
        self.items = items
        func leaves(_ parent: UUID) -> [TreeItem] {
            items.filter { $0.parent?.id == parent }.map { TreeItem(id: $0.id, name: $0.name, type: "item", children: []) }
        }
        treeItems = [
            TreeItem(id: garage.id, name: garage.name, type: "location", children: [
                TreeItem(id: workbench.id, name: workbench.name, type: "location", children: leaves(workbench.id)),
            ] + leaves(garage.id)),
            TreeItem(id: kitchen.id, name: kitchen.name, type: "location", children: leaves(kitchen.id)),
        ]
    }

    /// The demo inventory: the sample data plus more items, with photos
    /// drawn on the device (no network, no bundled pictures).
    static func demo() -> MockInventoryAPI {
        let base = MockInventoryAPI()
        let garage = Entity.sample(id: Sample.garageID, name: "Garage", type: Sample.locationType)
        let workbench = Entity.sample(id: Sample.workbenchID, name: DemoText.workbench, type: Sample.locationType, parent: garage)
        let kitchen = Entity.sample(id: Sample.kitchenID, name: DemoText.kitchen, type: Sample.locationType)
        let extras = [
            Entity.sample(name: DemoText.coffeeMachine, quantity: 1, parent: kitchen, tags: [Sample.warrantyTag], assetId: AssetID(rawValue: 21)),
            Entity.sample(name: DemoText.chefKnives, quantity: 3, parent: kitchen),
            Entity.sample(name: DemoText.roadBike, quantity: 1, parent: garage, assetId: AssetID(rawValue: 7)),
            Entity.sample(name: DemoText.mower, quantity: 1, parent: garage, tags: [Sample.toolsTag]),
            Entity.sample(name: DemoText.spiritLevel, quantity: 2, parent: workbench, tags: [Sample.toolsTag]),
        ]
        let api = MockInventoryAPI(items: base.items + extras)
        api.items = base.items + extras
        // Purchase prices, so the statistics have something to show.
        let prices: [String: Double] = [
            DemoText.standMixer: 449, DemoText.coffeeMachine: 329, DemoText.chefKnives: 65,
            DemoText.roadBike: 1290, DemoText.mower: 380, DemoText.spiritLevel: 24.9, DemoText.extensionCord: 19.9,
        ]
        for index in api.items.indices {
            if let price = prices[api.items[index].name] { api.items[index].purchasePrice = price }
        }
        let today = CalendarDay.today()
        if let mower = api.items.first(where: { $0.name == DemoText.mower }) {
            api.maintenanceLog[mower.id] = [
                MaintenanceEntry(name: DemoText.sharpenBlade, cost: 25, scheduledDate: today.adding(days: 9)),
                MaintenanceEntry(name: DemoText.oilChange, cost: 18.5, scheduledDate: today.adding(days: -40), completedDate: today.adding(days: -38)),
            ]
        }
        if let bike = api.items.first(where: { $0.name == DemoText.roadBike }) {
            api.maintenanceLog[bike.id] = [MaintenanceEntry(name: DemoText.annualService, cost: 89, scheduledDate: today.adding(days: -3))]
        }
        api.maintenanceLog[Sample.drillID] = [MaintenanceEntry(name: DemoText.replaceBrushes, scheduledDate: today.adding(days: 60))]
        let photos: [String: (String, [UIColor])] = [
            DemoText.drill: ("wrench.and.screwdriver.fill", [.systemTeal, .systemGreen]),
            DemoText.screwsBox: ("shippingbox.fill", [.systemOrange, .systemBrown]),
            DemoText.extensionCord: ("powerplug.fill", [.systemYellow, .systemOrange]),
            DemoText.standMixer: ("frying.pan.fill", [.systemPink, .systemRed]),
            DemoText.coffeeMachine: ("cup.and.saucer.fill", [.brown, .systemBrown]),
            DemoText.chefKnives: ("fork.knife", [.systemGray, .darkGray]),
            DemoText.roadBike: ("bicycle", [.systemBlue, .systemIndigo]),
            DemoText.mower: ("leaf.fill", [.systemGreen, .systemMint]),
            DemoText.spiritLevel: ("ruler.fill", [.systemPurple, .systemIndigo]),
        ]
        for index in api.items.indices {
            guard let (symbol, colors) = photos[api.items[index].name], let data = DemoPhotos.jpeg(symbol: symbol, colors: colors) else { continue }
            let photo = Attachment.sample(type: "photo", title: "photo.jpg", mimeType: "image/jpeg", primary: true)
            api.items[index].attachments.insert(photo, at: 0)
            api.files[photo.id] = data
        }
        return api
    }

    private func respond<T>(_ value: T) async throws -> T {
        if latency > .zero { try await Task.sleep(for: latency) }
        if let error { throw error }
        return value
    }

    func entities(_ query: EntityQuery) async throws -> EntityListResult {
        queries.append(query)
        var matching = items
        if let search = query.search, !search.isEmpty {
            // Like the server: names and tag names match.
            matching = matching.filter { item in
                item.name.localizedStandardContains(search) || item.tags.contains { $0.name.localizedStandardContains(search) }
            }
        }
        if !query.tagIDs.isEmpty {
            matching = matching.filter { item in
                query.matchAllTags
                    ? query.tagIDs.allSatisfy { id in item.tags.contains { $0.id == id } }
                    : item.tags.contains { query.tagIDs.contains($0.id) }
            }
        }
        if !query.parentIDs.isEmpty {
            matching = matching.filter { $0.parent.map { query.parentIDs.contains($0.id) } ?? false }
        }
        let size = query.pageSize ?? matching.count
        let page = max(1, query.page ?? 1)
        let slice = matching.dropFirst((page - 1) * size).prefix(size)
        return try await respond(EntityListResult(
            page: page, pageSize: size, total: matching.count, totalPrice: nil, items: slice.map(\.summary)
        ))
    }

    func entity(id: UUID) async throws -> Entity {
        guard let item = items.first(where: { $0.id == id }) else { throw HomeboxError.server(status: 404, message: "not found") }
        return try await respond(item)
    }

    func entities(assetID: AssetID) async throws -> EntityListResult {
        let matching = items.filter { $0.assetId == assetID }
        return try await respond(EntityListResult(page: 1, pageSize: matching.count, total: matching.count, items: matching.map(\.summary)))
    }

    func entityTypes() async throws -> [EntityType] { try await respond(types) }
    func tags() async throws -> [Tag] { try await respond(tagList) }
    func tree(withItems: Bool) async throws -> [TreeItem] { try await respond(treeItems) }
    func status() async throws -> APISummary { throw HomeboxError.transport("offline preview") }

    // MARK: Labels

    private var labelTemplateList: [LabelTemplateSummary] {
        let date = "2026-11-29T14:55:54.912792+01:00"
        return [decodeSample([
            "id": "3F2B67E0-2B7C-4E73-9C4D-7C4D0E2B8B11", "name": DemoText.labelTemplate,
            "description": DemoText.labelTemplateDescription, "width": 50, "height": 25,
            "preset": "brother_dk2205", "isShared": true, "isOwner": true,
            "createdAt": date, "updatedAt": date,
        ])]
    }

    func labelTemplates() async throws -> [LabelTemplateSummary] { try await respond(labelTemplateList) }

    func labelPresets() async throws -> [LabelPreset] {
        try await respond([
            decodeSample([
                "key": "brother_dk2205", "name": "DK-2205", "brand": "Brother",
                "description": DemoText.continuousTape, "width": 62, "height": 100,
                "continuous": true, "twoColor": false,
            ]) as LabelPreset,
        ])
    }

    func barcodeFormats() async throws -> [BarcodeFormatInfo] {
        try await respond([
            decodeSample([
                "format": "qr", "name": "QR Code", "description": DemoText.anyContent,
                "is2D": true, "maxLength": 0, "contentType": "any",
            ]) as BarcodeFormatInfo,
            decodeSample([
                "format": "code128", "name": "Code 128", "description": DemoText.shortCodes,
                "is2D": false, "maxLength": 0, "contentType": "alphanumeric",
            ]) as BarcodeFormatInfo,
        ])
    }

    func previewLabelTemplate(id: UUID) async throws -> Data {
        guard let template = labelTemplateList.first(where: { $0.id == id }) else {
            throw HomeboxError.server(status: 404, message: "not found")
        }
        return try await respond(DemoLabels.png(title: template.name, subtitle: DemoText.preview))
    }

    func renderLabelTemplate(id: UUID, _ request: LabelRenderRequest) async throws -> Data {
        labelRenders.append((id, request))
        guard labelTemplateList.contains(where: { $0.id == id }) else {
            throw HomeboxError.server(status: 404, message: "not found")
        }
        let names = request.itemIds.compactMap { id in items.first { $0.id == id }?.name }
        guard !names.isEmpty else { throw HomeboxError.server(status: 404, message: "not found") }
        let title = names.joined(separator: " · ")
        let data = request.format == .pdf ? DemoLabels.pdf(title: title) : DemoLabels.png(title: title)
        return try await respond(data)
    }

    func labelImage(entityID: UUID) async throws -> Data {
        guard let item = items.first(where: { $0.id == entityID }) else {
            throw HomeboxError.server(status: 404, message: "not found")
        }
        let location = item.location?.name ?? item.parent?.name ?? ""
        return try await respond(DemoLabels.png(title: item.name, subtitle: location))
    }

    func labelImage(assetID: AssetID) async throws -> Data {
        guard let item = items.first(where: { $0.assetId == assetID }) else {
            throw HomeboxError.server(status: 404, message: "not found")
        }
        return try await respond(DemoLabels.png(title: item.name, subtitle: assetID.description))
    }

    var currency: String? = "CHF"
    func group() async throws -> HomeboxGroup {
        try await respond(HomeboxGroup(id: UUID(), name: DemoText.groupName, currency: currency))
    }

    private(set) var currencyChoices: [Currency] = [
        Currency(name: "Swiss Franc", code: "CHF", local: "Swiss Franc", symbol: "CHF", decimals: 2),
        Currency(name: "Euro", code: "EUR", local: "Euro", symbol: "€", decimals: 2),
        Currency(name: "US Dollar", code: "USD", local: "US Dollar", symbol: "$", decimals: 2),
    ]

    func currencies() async throws -> [Currency] { try await respond(currencyChoices) }

    private(set) var groupUpdates: [GroupUpdate] = []
    private(set) var createdGroups: [GroupCreation] = []
    private(set) var deletedGroup = false

    func updateGroup(_ body: GroupUpdate) async throws -> HomeboxGroup {
        groupUpdates.append(body)
        currency = body.currency
        return try await respond(HomeboxGroup(id: UUID(), name: body.name, currency: body.currency))
    }

    func createGroup(_ body: GroupCreation) async throws -> HomeboxGroup {
        createdGroups.append(body)
        return try await respond(HomeboxGroup(id: UUID(), name: body.name, currency: "CHF"))
    }

    func deleteGroup() async throws {
        deletedGroup = true
        try await respond(())
    }

    // MARK: Profile and security

    private(set) var profileUpdate: UserProfileUpdate?
    private(set) var passwordChanges: [PasswordChange] = []
    private(set) var didLogOutEverywhere = false
    private(set) var apiKeyCreations: [APIKeyCreation] = []
    private(set) var deletedAPIKeys: [UUID] = []

    func updateProfile(_ body: UserProfileUpdate) async throws -> User {
        profileUpdate = body
        return try await respond(decodeSample([
            "id": Sample.memberID.uuidString, "name": body.name, "email": body.email,
            "isSuperuser": false, "defaultGroupId": UUID().uuidString, "groupIds": [],
        ]) as User)
    }

    func changePassword(_ body: PasswordChange) async throws {
        passwordChanges.append(body)
        try await respond(())
    }

    func logoutAllSessions() async throws {
        didLogOutEverywhere = true
        try await respond(())
    }

    private var apiKeyRows: [APIKey] = [
        APIKey(id: UUID(), userID: Sample.memberID, name: "Home Assistant",
               createdAt: .now.addingTimeInterval(-86_400), expiresAt: nil, lastUsedAt: .now),
    ]

    func apiKeys() async throws -> [APIKey] { try await respond(apiKeyRows) }

    func createAPIKey(_ body: APIKeyCreation) async throws -> CreatedAPIKey {
        apiKeyCreations.append(body)
        let key = APIKey(id: UUID(), userID: Sample.memberID, name: body.name,
                         createdAt: .now, expiresAt: body.expiresAt, lastUsedAt: nil)
        apiKeyRows.append(key)
        return try await respond(CreatedAPIKey(
            id: key.id, userID: key.userID, name: key.name, createdAt: key.createdAt,
            expiresAt: key.expiresAt, lastUsedAt: nil, token: "hbapi_demo_token"))
    }

    func deleteAPIKey(id: UUID) async throws {
        deletedAPIKeys.append(id)
        apiKeyRows.removeAll { $0.id == id }
        try await respond(())
    }

    // MARK: Members and invitations

    private var memberList: [GroupMember] {
        [decodeSample([
            "id": Sample.memberID.uuidString, "name": "Al", "email": "al@example.com",
        ])]
    }

    private var invitationList: [GroupInvitation] {
        [decodeSample([
            "id": Sample.invitationID.uuidString, "token": "demo-token",
            "expiresAt": "2026-12-01T00:00:00Z", "uses": 3,
        ])]
    }

    func groupMembers() async throws -> [GroupMember] { try await respond(memberList) }

    func groupInvitations() async throws -> [GroupInvitation] { try await respond(invitationList) }

    func createGroupInvitation(_ body: GroupInvitationCreation) async throws -> GroupInvitation {
        invitationCreations.append(body)
        let invitation: GroupInvitation = decodeSample([
            "id": UUID().uuidString, "token": "new-token", "uses": body.uses,
        ])
        return try await respond(invitation)
    }

    func acceptGroupInvitation(token: String) async throws -> GroupInvitationAcceptance {
        acceptedInvitations.append(token)
        return try await respond(decodeSample([
            "id": UUID().uuidString, "name": DemoText.newCollection,
        ]) as GroupInvitationAcceptance)
    }

    func deleteGroupInvitation(id: UUID) async throws {
        revokedInvitations.append(id)
        try await respond(())
    }

    func removeGroupMember(id: UUID) async throws {
        removedMembers.append(id)
        try await respond(())
    }

    // MARK: Item templates

    private var templateList: [EntityTemplateSummary] {
        [decodeSample([
            "id": Sample.itemTemplateID.uuidString, "name": DemoText.templateName,
            "description": DemoText.templateDescription,
        ])]
    }

    func itemTemplates() async throws -> [EntityTemplateSummary] { try await respond(templateList) }

    func itemTemplate(id: UUID) async throws -> EntityTemplate {
        guard id == Sample.itemTemplateID else {
            throw HomeboxError.server(status: 404, message: "not found")
        }
        let template: EntityTemplate = decodeSample([
            "id": id.uuidString, "name": DemoText.templateName, "description": DemoText.templateDescription,
            "notes": DemoText.templateNotes, "defaultName": DemoText.drill,
            "defaultDescription": DemoText.templateDefaultDescription, "defaultManufacturer": "Makita",
            "defaultModelNumber": "18 V", "defaultQuantity": 1,
            "defaultLocation": ["id": Sample.workbenchID.uuidString, "name": DemoText.workbench],
            "defaultTags": [["id": Sample.toolsTag.id.uuidString, "name": Sample.toolsTag.name]],
            "defaultWarrantyDetails": "", "defaultInsured": false, "defaultLifetimeWarranty": false,
            "fields": [], "includePurchaseFields": true, "includeSoldFields": false,
            "includeWarrantyFields": true,
        ])
        return try await respond(template)
    }

    func createItem(from templateID: UUID, creation: TemplateItemCreation) async throws -> Entity {
        templateItemsCreated.append((templateID, creation))
        guard templateList.contains(where: { $0.id == templateID }) else {
            throw HomeboxError.server(status: 404, message: "not found")
        }
        let parent = items.first { $0.id == Sample.workbenchID }
        var entity = Entity.sample(
            name: creation.name, quantity: creation.quantity ?? 1, parent: parent,
            tags: tagList.filter { creation.tagIds.contains($0.id) },
            description: creation.description ?? ""
        )
        items.append(entity)
        return try await respond(entity)
    }

    // MARK: Product lookup, QR codes and server settings

    func productSearch(barcode: String) async throws -> [BarcodeProduct] {
        productSearches.append(barcode)
        guard barcode == Sample.productBarcode else { return try await respond([]) }
        let product: BarcodeProduct = decodeSample([
            "barcode": barcode, "imageURL": "", "manufacturer": "L'Oréal", "modelNumber": "",
            "notes": "", "search_engine_name": "openbeautyfacts.org",
            "item": [
                "name": DemoText.shampoo, "quantity": 1, "description": DemoText.shampooDescription,
                "parentId": NSNull(), "tagIds": [],
            ],
        ])
        return try await respond([product])
    }

    func qrcode(data: String) async throws -> Data {
        qrCodesRequested.append(data)
        return try await respond(DemoLabels.png(title: "QR Code", subtitle: data))
    }

    func createEntityType(_ body: EntityTypeCreate) async throws -> EntityType {
        createdTypes.append(body)
        let type = EntityType.sample(name: body.name, isLocation: body.isLocation, icon: body.icon)
        types.append(type)
        return try await respond(type)
    }

    func updateEntityType(_ body: EntityTypeUpdate) async throws -> EntityType {
        updatedTypes.append(body)
        guard let index = types.firstIndex(where: { $0.id == body.id }) else {
            throw HomeboxError.server(status: 404, message: nil)
        }
        var type = types[index]
        type.name = body.name
        type.isLocation = body.isLocation
        type.icon = body.icon
        types[index] = type
        return try await respond(type)
    }

    func deleteEntityType(id: UUID) async throws {
        deletedTypes.append(id)
        types.removeAll { $0.id == id }
        try await respond(())
    }

    private var notifierList: [Notifier] {
        [decodeSample([
            "id": Sample.notifierID.uuidString, "name": "Home Assistant", "url": "http://homeassistant.test/api/webhook",
            "isActive": true, "createdAt": "2026-11-29T14:55:54Z", "updatedAt": "2026-11-29T14:55:54Z",
        ])]
    }

    func notifiers() async throws -> [Notifier] { try await respond(notifierList) }

    func createNotifier(_ body: NotifierCreate) async throws -> Notifier {
        notifierCreations.append(body)
        let notifier: Notifier = decodeSample([
            "id": UUID().uuidString, "name": body.name, "url": body.url, "isActive": body.isActive,
            "createdAt": "2026-11-29T14:55:54Z", "updatedAt": "2026-11-29T14:55:54Z",
        ])
        return try await respond(notifier)
    }

    func updateNotifier(id: UUID, _ body: NotifierUpdate) async throws -> Notifier {
        notifierUpdates.append((id, body))
        let notifier: Notifier = decodeSample([
            "id": id.uuidString, "name": body.name, "url": body.url, "isActive": body.isActive,
            "createdAt": "2026-11-29T14:55:54Z", "updatedAt": "2026-11-29T14:55:54Z",
        ])
        return try await respond(notifier)
    }

    func deleteNotifier(id: UUID) async throws {
        deletedNotifiers.append(id)
        try await respond(())
    }

    func testNotifier(url: String) async throws {
        testedNotifierURLs.append(url)
        try await respond(())
    }

    private var exportJobs: [CollectionExport] {
        submittedExportJobs + [decodeSample([
            "id": Sample.exportJobID.uuidString, "kind": "export", "status": "completed", "progress": 100,
            "createdAt": "2026-11-29T14:55:54Z", "updatedAt": "2026-11-29T14:55:54Z",
        ])]
    }

    func collectionExports() async throws -> [CollectionExport] { try await respond(exportJobs) }

    func startCollectionExport() async throws -> CollectionExport {
        let job: CollectionExport = decodeSample([
            "id": UUID().uuidString, "kind": "export", "status": "pending", "progress": 0,
            "createdAt": "2026-11-29T14:55:54Z", "updatedAt": "2026-11-29T14:55:54Z",
        ])
        submittedExportJobs.insert(job, at: 0)
        return try await respond(job)
    }

    func collectionExport(id: UUID) async throws -> CollectionExport {
        guard let job = exportJobs.first(where: { $0.id == id }) else {
            throw HomeboxError.server(status: 404, message: nil)
        }
        // The demo has no real worker: finish submitted jobs on the first poll.
        var finished = job
        if !finished.isFinished {
            finished.status = "completed"
            finished.progress = 100
            if let index = submittedExportJobs.firstIndex(where: { $0.id == id }) {
                submittedExportJobs[index] = finished
            }
        }
        return try await respond(finished)
    }

    func deleteCollectionExport(id: UUID) async throws {
        exportsDeleted.append(id)
        submittedExportJobs.removeAll { $0.id == id }
        try await respond(())
    }

    func downloadCollectionExport(id: UUID) async throws -> Data {
        try await respond(Data("PK\u{03}\u{04}demo collection zip".utf8))
    }

    func importCollectionZip(_ data: Data, filename: String) async throws -> CollectionExport {
        zipImports.append(filename)
        let job: CollectionExport = decodeSample([
            "id": UUID().uuidString, "kind": "import", "status": "pending", "progress": 0,
            "createdAt": "2026-11-29T14:55:54Z", "updatedAt": "2026-11-29T14:55:54Z",
        ])
        submittedExportJobs.insert(job, at: 0)
        return try await respond(job)
    }

    /// The same columns as `GET /v1/entities/export` (subset).
    func exportCSV() async throws -> Data {
        var lines = ["HB.url,HB.name,HB.asset_id,HB.warranty_expires,HB.lifetime_warranty"]
        for item in items {
            let name = "\"" + item.name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            lines.append("/item/\(item.id.uuidString.lowercased()),\(name),\(item.assetId?.description ?? ""),\(item.warrantyExpires?.description ?? ""),\(item.lifetimeWarranty)")
        }
        return try await respond(Data((lines.joined(separator: "\r\n") + "\r\n").utf8))
    }

    private(set) var imports: [String] = []

    /// Validates like the server, then adds each named row as a root item.
    func importCSV(_ data: Data, filename: String) async throws {
        let preview: CSVImportPreview
        do { preview = try CSVImportPreview.read(data) } catch {
            throw HomeboxError.server(status: 500, message: "invalid CSV")
        }
        imports.append(filename)
        for name in preview.names where !items.contains(where: { $0.name == name }) {
            items.append(Entity.sample(name: name, quantity: 1))
        }
        try await respond(())
    }

    /// Same rules as the server: the total multiplies by quantity, the
    /// per-location and per-tag values do not; items count under their
    /// direct location.
    func statistics() async throws -> GroupStatistics {
        func countLocations(_ nodes: [TreeItem]) -> Int {
            nodes.reduce(0) { $0 + ($1.type == "location" ? 1 + countLocations($1.children) : 0) }
        }
        return try await respond(GroupStatistics(
            totalItems: items.count,
            totalLocations: countLocations(treeItems),
            totalTags: tagList.count,
            totalItemPrice: items.reduce(0) { $0 + $1.purchasePrice * $1.quantity },
            totalWithWarranty: items.filter { $0.lifetimeWarranty || $0.warrantyExpires != nil }.count
        ))
    }

    func locationTotals() async throws -> [OrganizerTotal] {
        let index = LocationIndex(tree: treeItems)
        let totals = index.locationRows.map { row in
            OrganizerTotal(id: row.id, name: row.name,
                           total: items.filter { $0.parent?.id == row.id }.reduce(0) { $0 + $1.purchasePrice })
        }
        return try await respond(totals.filter { $0.total > 0 })
    }

    func tagTotals() async throws -> [OrganizerTotal] {
        let totals = tagList.map { tag in
            OrganizerTotal(id: tag.id, name: tag.name,
                           total: items.filter { $0.tags.contains { $0.id == tag.id } }.reduce(0) { $0 + $1.purchasePrice })
        }
        return try await respond(totals.filter { $0.total > 0 })
    }

    func purchasePriceHistory(from start: Date?, to end: Date?) async throws -> ValueOverTime {
        let start = start ?? .now.addingTimeInterval(-30 * 86_400)
        let end = end ?? .now
        let total = items.reduce(0) { $0 + $1.purchasePrice * $1.quantity }
        let entries = (0..<5).map { step in
            let date = start.addingTimeInterval(Double(step) * (end.timeIntervalSince(start) / 4))
            return ValueOverTimeEntry(date: date, value: total * Double(step) / 4,
                                      name: date.formatted(.dateTime.month(.abbreviated).day()))
        }
        return try await respond(ValueOverTime(valueAtStart: 0, valueAtEnd: total,
                                               start: start, end: end, entries: entries))
    }

    func billOfMaterials() async throws -> Data {
        var csv = "name,quantity,location\n"
        for item in items {
            csv += "\(item.name),\(item.quantity),\(item.location?.name ?? item.parent?.name ?? "")\n"
        }
        return try await respond(Data(csv.utf8))
    }

    private(set) var deletedTags: [UUID] = []

    func createTag(_ body: TagCreate) async throws -> Tag {
        let tag = Tag.sample(name: body.name, color: body.color)
        tagList.append(tag)
        return try await respond(tag)
    }

    func updateTag(_ body: TagUpdate) async throws -> Tag {
        guard let index = tagList.firstIndex(where: { $0.id == body.id }) else { throw HomeboxError.server(status: 404, message: nil) }
        tagList[index].name = body.name
        tagList[index].color = body.color
        return try await respond(tagList[index])
    }

    /// Maintenance entries, by item.
    var maintenanceLog: [UUID: [MaintenanceEntry]] = [:]

    func maintenance(entityID: UUID, status: MaintenanceStatus) async throws -> [MaintenanceEntry] {
        let entries = (maintenanceLog[entityID] ?? []).filter { status == .both || $0.isCompleted == (status == .completed) }
        return try await respond(entries)
    }

    func allMaintenance(status: MaintenanceStatus) async throws -> [MaintenanceEntry] {
        let entries = maintenanceLog.flatMap { itemID, log in
            log.map { entry in
                var entry = entry
                entry.itemID = itemID
                entry.itemName = items.first { $0.id == itemID }?.name
                return entry
            }
        }
        return try await respond(entries.filter { status == .both || $0.isCompleted == (status == .completed) })
    }

    func createMaintenance(entityID: UUID, _ input: MaintenanceInput) async throws -> MaintenanceEntry {
        if let error { throw error }
        let entry = MaintenanceEntry(name: input.name, description: input.description, cost: input.cost,
                                     scheduledDate: input.scheduledDate, completedDate: input.completedDate)
        maintenanceLog[entityID, default: []].append(entry)
        return try await respond(entry)
    }

    func updateMaintenance(id: UUID, _ input: MaintenanceInput) async throws -> MaintenanceEntry {
        if let error { throw error }
        for (itemID, log) in maintenanceLog {
            guard let index = log.firstIndex(where: { $0.id == id }) else { continue }
            var entry = log[index]
            entry.name = input.name
            entry.description = input.description
            entry.cost = input.cost
            entry.scheduledDate = input.scheduledDate
            entry.completedDate = input.completedDate
            maintenanceLog[itemID]![index] = entry
            return try await respond(entry)
        }
        throw HomeboxError.server(status: 404, message: "not found")
    }

    func deleteMaintenance(id: UUID) async throws {
        if let error { throw error }
        for itemID in maintenanceLog.keys { maintenanceLog[itemID]?.removeAll { $0.id == id } }
    }

    func deleteTag(id: UUID) async throws {
        if let error { throw error }
        deletedTags.append(id)
        tagList.removeAll { $0.id == id }
        for index in items.indices { items[index].tags.removeAll { $0.id == id } }
    }

    func createEntity(_ body: EntityCreate) async throws -> Entity {
        try willCreateEntity?(body)
        created.append(body)
        let parent = body.parentId.flatMap { id in items.first { $0.id == id } }
        let type = types.first { $0.id == body.entityTypeId } ?? Sample.itemType
        let entity = Entity.sample(name: body.name, quantity: body.quantity, type: type, parent: parent, description: body.description)
        if type.isLocation {
            let node = TreeItem(id: entity.id, name: entity.name, type: "location")
            if let parentID = body.parentId { treeItems = Self.insert(node, under: parentID, in: treeItems) } else { treeItems.append(node) }
        } else {
            items.append(entity)
        }
        return try await respond(entity)
    }

    private static func insert(_ node: TreeItem, under parentID: UUID, in tree: [TreeItem]) -> [TreeItem] {
        tree.map { item in
            var item = item
            if item.id == parentID { item.children.append(node) } else { item.children = insert(node, under: parentID, in: item.children) }
            return item
        }
    }

    func updateEntity(_ body: EntityUpdate) async throws -> Entity {
        updates.append(body)
        guard let index = items.firstIndex(where: { $0.id == body.id }) else { throw HomeboxError.server(status: 404, message: nil) }
        items[index].name = body.name
        items[index].quantity = body.quantity
        items[index].description = body.description
        items[index].purchasePrice = body.purchasePrice
        items[index].purchaseFrom = body.purchaseFrom
        items[index].purchaseDate = body.purchaseDate
        items[index].lifetimeWarranty = body.lifetimeWarranty
        items[index].warrantyExpires = body.warrantyExpires
        items[index].warrantyDetails = body.warrantyDetails
        items[index].fields = body.fields.map { field in
            var field = field
            if field.id == nil { field.id = UUID() }
            return field
        }
        return try await respond(items[index])
    }

    func patchEntity(_ body: EntityPatch) async throws -> Entity {
        patches.append(body)
        if let error { throw error }
        guard let index = items.firstIndex(where: { $0.id == body.id }) else { throw HomeboxError.server(status: 404, message: nil) }
        if let quantity = body.quantity { items[index].quantity = quantity }
        if let tagIDs = body.tagIds { items[index].tags = tagList.filter { tagIDs.contains($0.id) } }
        return try await respond(items[index])
    }

    func deleteEntity(id: UUID) async throws {
        if let error { throw error }
        deletedEntities.append(id)
        guard let item = items.first(where: { $0.id == id }) else { throw HomeboxError.server(status: 404, message: nil) }
        items.removeAll { $0.id == id }
        treeItems = Self.remove(id, in: treeItems)
    }

    func duplicateEntity(id: UUID, options: DuplicateOptions) async throws -> Entity {
        duplicates.append((id, options))
        if let error { throw error }
        guard let source = items.first(where: { $0.id == id }) else { throw HomeboxError.server(status: 404, message: nil) }
        var copy = source
        copy.id = UUID()
        copy.name = options.copyPrefix + source.name
        if !options.copyAttachments { copy.attachments = [] }
        if !options.copyCustomFields { copy.fields = [] }
        if !options.copyMaintenance { maintenanceLog[copy.id] = [] }
        items.append(copy)
        return try await respond(copy)
    }

    private static func remove(_ id: UUID, in tree: [TreeItem]) -> [TreeItem] {
        tree.compactMap { item in
            guard item.id != id else { return nil }
            var item = item
            item.children = remove(id, in: item.children)
            return item
        }
    }

    func entityPath(id: UUID) async throws -> [EntityPath] {
        guard let entity = items.first(where: { $0.id == id }) else { throw HomeboxError.server(status: 404, message: nil) }
        var chain: [EntitySummary] = []
        var parent = entity.parent
        while let step = parent {
            chain.insert(step, at: 0)
            parent = step.parent
        }
        chain.append(entity.summary)
        return try await respond(chain.map {
            EntityPath(id: $0.id, name: $0.name, type: $0.isLocation ? "location" : "item")
        })
    }

    func customFieldNames() async throws -> [String] {
        try await respond(Set(items.flatMap(\.fields).map(\.name)).sorted())
    }

    func customFieldValues(field: String) async throws -> [String] {
        let values = items.flatMap(\.fields)
            .filter { $0.name == field }
            .map(\.value.textValue)
            .filter { !$0.isEmpty }
        return try await respond(Array(Set(values)).sorted())
    }

    func uploadAttachment(entityID: UUID, _ upload: AttachmentUpload) async throws -> Entity {
        uploads.append((entityID, upload))
        if failUploads { throw HomeboxError.server(status: 500, message: "upload failed") }
        guard let index = items.firstIndex(where: { $0.id == entityID }) else { throw HomeboxError.server(status: 404, message: nil) }
        let hasPrimary = items[index].attachments.contains { $0.type == "photo" && $0.primary }
        items[index].attachments.append(.sample(
            type: upload.type ?? "attachment",
            title: upload.filename,
            mimeType: upload.mimeType,
            primary: upload.type == "photo" && (upload.primary || !hasPrimary)
        ))
        files[items[index].attachments.last!.id] = upload.data
        return try await respond(items[index])
    }

    private(set) var attachmentUpdates: [(UUID, AttachmentUpdate)] = []
    private(set) var deletedAttachments: [UUID] = []
    /// Bytes served by `downloadAttachment`, by attachment ID.
    var files: [UUID: Data] = [:]

    func updateAttachment(entityID: UUID, attachmentID: UUID, _ body: AttachmentUpdate) async throws -> Entity {
        attachmentUpdates.append((attachmentID, body))
        guard let index = items.firstIndex(where: { $0.id == entityID }) else { throw HomeboxError.server(status: 404, message: nil) }
        for i in items[index].attachments.indices {
            if items[index].attachments[i].id == attachmentID {
                items[index].attachments[i].type = body.type
                items[index].attachments[i].primary = body.type == "photo" && body.primary
            } else if body.primary, items[index].attachments[i].type == "photo" {
                items[index].attachments[i].primary = false
            }
        }
        return try await respond(items[index])
    }

    func deleteAttachment(entityID: UUID, attachmentID: UUID) async throws {
        if let error { throw error }
        deletedAttachments.append(attachmentID)
        guard let index = items.firstIndex(where: { $0.id == entityID }) else { throw HomeboxError.server(status: 404, message: nil) }
        items[index].attachments.removeAll { $0.id == attachmentID }
    }

    func downloadAttachment(entityID: UUID, attachmentID: UUID) async throws -> (data: Data, mimeType: String?) {
        let attachment = items.first { $0.id == entityID }?.attachments.first { $0.id == attachmentID }
        guard let attachment else { throw HomeboxError.server(status: 404, message: "not found") }
        return try await respond((files[attachmentID] ?? Data("%PDF-1.4\n".utf8), attachment.mimeType))
    }

    nonisolated func attachmentURL(entityID: UUID, attachmentID: UUID, attachmentToken: String) -> URL {
        // Not fetched: the demo loads files through `downloadAttachment`.
        URL(string: "swiftbox-demo://attachments/\(attachmentID.uuidString)")!
    }
}

/// Placeholder "photos" for the demo: a symbol on a gradient.
enum DemoPhotos {
    static func jpeg(symbol: String, colors: [UIColor], size: CGSize = CGSize(width: 900, height: 675)) -> Data? {
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let cg = colors.map(\.cgColor) as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cg, locations: nil) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            let config = UIImage.SymbolConfiguration(pointSize: size.height * 0.42, weight: .regular)
            if let glyph = UIImage(systemName: symbol, withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let rect = CGRect(x: (size.width - glyph.size.width) / 2, y: (size.height - glyph.size.height) / 2,
                                  width: glyph.size.width, height: glyph.size.height)
                glyph.draw(in: rect)
            }
        }
        return image.jpegData(compressionQuality: 0.85)
    }
}

/// Placeholder labels for the demo and previews: real PNG/PDF bytes, so the
/// label screens behave exactly as they do with a server.
enum DemoLabels {
    static func png(title: String, subtitle: String = "") -> Data {
        let size = CGSize(width: 600, height: 300)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            draw(title: title, subtitle: subtitle, in: CGRect(origin: .zero, size: size), context: context.cgContext)
        }
        return image.pngData() ?? Data()
    }

    static func pdf(title: String, subtitle: String = "") -> Data {
        let bounds = CGRect(origin: .zero, size: CGSize(width: 300, height: 150))
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            draw(title: title, subtitle: subtitle, in: bounds, context: context.cgContext)
        }
    }

    private static func draw(title: String, subtitle: String, in rect: CGRect, context: CGContext) {
        UIColor.white.setFill()
        context.fill(rect)
        UIColor.label.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 8, height: rect.height))

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let titleRect = CGRect(x: 16, y: rect.height * 0.25, width: rect.width - 32, height: rect.height * 0.3)
        (title as NSString).draw(in: titleRect, withAttributes: [
            .font: UIFont.boldSystemFont(ofSize: 28), .foregroundColor: UIColor.label, .paragraphStyle: style,
        ])
        if !subtitle.isEmpty {
            let subtitleRect = CGRect(x: 16, y: rect.height * 0.58, width: rect.width - 32, height: rect.height * 0.2)
            (subtitle as NSString).draw(in: subtitleRect, withAttributes: [
                .font: UIFont.systemFont(ofSize: 18), .foregroundColor: UIColor.secondaryLabel, .paragraphStyle: style,
            ])
        }
    }
}

private let sampleDate = Date(timeIntervalSince1970: 1_764_000_000)

extension EntityType {
    static func sample(name: String, isLocation: Bool, icon: String = "") -> EntityType {
        decodeSample(["id": UUID().uuidString, "name": name, "description": "", "isLocation": isLocation, "icon": icon])
    }
}

extension Attachment {
    static func sample(id: UUID = UUID(), type: String, title: String, mimeType: String? = nil, primary: Bool = false) -> Attachment {
        var json: [String: Any] = ["id": id.uuidString, "type": type, "primary": primary, "path": "", "title": title]
        if let mimeType { json["mimeType"] = mimeType }
        return decodeSample(json)
    }
}

extension Tag {
    static func sample(name: String, color: String = "") -> Tag {
        decodeSample(["id": UUID().uuidString, "name": name, "description": "", "color": color, "icon": ""])
    }
}

extension Entity {
    static func sample(
        id: UUID = UUID(),
        name: String,
        quantity: Double = 1,
        type: EntityType = MockInventoryAPI.Sample.itemType,
        parent: Entity? = nil,
        tags: [Tag] = [],
        assetId: AssetID? = nil,
        purchaseDate: CalendarDay? = nil,
        description: String = ""
    ) -> Entity {
        var json: [String: Any] = [
            "id": id.uuidString, "name": name, "description": description, "quantity": quantity,
            "insured": false, "archived": false, "assetId": assetId?.description ?? "",
            "tags": [], "attachments": [], "fields": [],
            "syncChildEntityLocations": false, "serialNumber": "", "modelNumber": "", "manufacturer": "",
            "lifetimeWarranty": false, "warrantyExpires": "", "warrantyDetails": "",
            "purchasePrice": 0, "purchaseDate": purchaseDate?.description ?? "", "purchaseFrom": "",
            "soldDate": "", "soldTo": "", "soldPrice": 0, "soldNotes": "", "notes": "",
        ]
        json["entityType"] = encodeSample(type)
        if let parent { json["parent"] = encodeSample(parent.summary) }
        if !tags.isEmpty { json["tags"] = tags.map(encodeSample) }
        return decodeSample(json)
    }

    /// The list representation of this entity.
    var summary: EntitySummary {
        var json: [String: Any] = [
            "id": id.uuidString, "name": name, "description": description, "quantity": quantity,
            "insured": insured, "archived": archived, "assetId": assetId?.description ?? "",
            "purchasePrice": purchasePrice, "tags": tags.map(encodeSample),
        ]
        if let entityType { json["entityType"] = encodeSample(entityType) }
        if let parent { json["parent"] = encodeSample(parent) }
        if let photo = attachments.first(where: { $0.type == "photo" && $0.primary }) {
            json["imageId"] = photo.id.uuidString
        }
        return decodeSample(json)
    }
}

private func encodeSample<T: Encodable>(_ value: T) -> Any {
    let data = try! HomeboxCoding.makeEncoder().encode(value)
    return try! JSONSerialization.jsonObject(with: data)
}

private func decodeSample<T: Decodable>(_ json: [String: Any]) -> T {
    var json = json
    let stamp = sampleDate.formatted(.iso8601)
    json["createdAt"] = json["createdAt"] ?? stamp
    json["updatedAt"] = json["updatedAt"] ?? stamp
    let data = try! JSONSerialization.data(withJSONObject: json)
    return try! HomeboxCoding.makeDecoder().decode(T.self, from: data)
}

#if DEBUG
extension View {
    /// Logged-in session and inventory backed by `MockInventoryAPI`.
    func previewEnvironment(_ api: MockInventoryAPI = MockInventoryAPI()) -> some View {
        let session = SessionModel.preview(api: api)
        let store = InventoryStore()
        return environment(session)
            .environment(store)
            .environment(AddSheetPresenter())
            .task { try? await store.load(api: api) }
    }
}
#endif

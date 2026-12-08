import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample
private typealias Demo = MockInventoryAPI.DemoText

@MainActor
@Suite("Collections and templates")
struct CollectionTemplateTests {
    private func makeCache() -> OfflineCache {
        OfflineCache(directory: FileManager.default.temporaryDirectory.appending(path: "SwiftBoxGroups-\(UUID().uuidString)"))
    }

    @Test func demoTemplatesCreateAnItemWithTheChosenLocation() async throws {
        let api = MockInventoryAPI.demo()
        let templates = try await api.itemTemplates()
        let summary = try #require(templates.first)
        let template = try await api.itemTemplate(id: summary.id)
        #expect(template.defaultManufacturer == "Makita")
        #expect(template.defaultLocation?.name == Demo.workbench)

        let creation = TemplateItemCreation(name: "Nouvelle perceuse", parentId: Sample.workbenchID)
        let created = try await api.createItem(from: summary.id, creation: creation)
        #expect(created.name == "Nouvelle perceuse")
        #expect(api.templateItemsCreated.count == 1)
        #expect(api.templateItemsCreated.first?.0 == summary.id)
        #expect(api.items.contains { $0.id == created.id })
    }

    @Test func demoMembersAndInvitationsRecordEveryWrite() async throws {
        let api = MockInventoryAPI()
        #expect(try await api.groupMembers().first?.name == "Al")
        let invitation = try #require(try await api.groupInvitations().first)
        #expect(invitation.token == "demo-token")

        let created = try await api.createGroupInvitation(GroupInvitationCreation(uses: 5))
        #expect(created.uses == 5)
        let joined = try await api.acceptGroupInvitation(token: created.token ?? "")
        #expect(!joined.name.isEmpty)
        try await api.deleteGroupInvitation(id: invitation.id)
        try await api.removeGroupMember(id: Sample.memberID)

        #expect(api.invitationCreations == [GroupInvitationCreation(uses: 5)])
        #expect(api.acceptedInvitations == ["new-token"])
        #expect(api.revokedInvitations == [Sample.invitationID])
        #expect(api.removedMembers == [Sample.memberID])
    }

    @Test func collectionReadsAreCachedAndWritesNeedTheNetwork() async throws {
        let base = MockInventoryAPI.demo()
        let connectivity = ConnectivityModel(monitorNetwork: false)
        let api = CachingInventoryAPI(base: base, cache: makeCache(), connectivity: connectivity)

        let members = try await api.groupMembers()
        let templates = try await api.itemTemplates()
        connectivity.networkChanged(available: false)
        #expect(try await api.groupMembers() == members)
        #expect(try await api.itemTemplates() == templates)

        await #expect(throws: OfflineWriteError.self) {
            _ = try await api.createGroupInvitation(GroupInvitationCreation(uses: 1))
        }
        await #expect(throws: OfflineWriteError.self) {
            _ = try await api.createItem(from: Sample.itemTemplateID,
                                         creation: TemplateItemCreation(name: "Hors ligne", parentId: Sample.workbenchID))
        }
        #expect(base.invitationCreations.isEmpty)
        #expect(base.templateItemsCreated.isEmpty)
    }
}

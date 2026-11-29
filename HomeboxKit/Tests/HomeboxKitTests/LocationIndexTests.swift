import Foundation
import Testing
@testable import HomeboxKit

private func node(_ name: String, _ type: String = "location", _ children: [TreeItem] = []) -> TreeItem {
    TreeItem(id: UUID(), name: name, type: type, children: children)
}

@Suite("LocationIndex")
struct LocationIndexTests {
    let drill = node("Perceuse", "item")
    let screws = node("Vis", "item")
    let bitInBox = node("Embout", "item")
    lazy var box = node("Coffret", "item", [bitInBox])
    lazy var workbench = node("Établi", "location", [drill, box])
    lazy var garage = node("Garage", "location", [workbench, screws])
    let attic = node("Grenier")

    @Test mutating func pathsGoFromRootToNode() {
        let index = LocationIndex(tree: [garage, attic])
        #expect(index.path(to: workbench.id) == ["Garage", "Établi"])
        #expect(index.pathString(forParent: workbench.id) == "Garage › Établi")
        #expect(index.pathString(forParent: box.id) == "Garage › Établi › Coffret")
        #expect(index.pathString(forParent: nil, fallbackName: "Ailleurs") == "Ailleurs")
        #expect(index.pathString(forParent: UUID(), fallbackName: "Inconnu") == "Inconnu")
    }

    @Test mutating func countsIncludeSubLocationsAndContainers() {
        let index = LocationIndex(tree: [garage, attic])
        // Perceuse + Coffret + Embout (in Coffret)
        #expect(index.itemCount(in: workbench.id) == 3)
        // + Vis
        #expect(index.itemCount(in: garage.id) == 4)
        #expect(index.itemCount(in: attic.id) == 0)
        #expect(index.itemCount(in: UUID()) == 0)
    }

    @Test mutating func rootsAndSubtrees() {
        let looseItem = node("Objet sans emplacement", "item")
        let index = LocationIndex(tree: [garage, attic, looseItem])
        #expect(index.roots.map(\.name) == ["Garage", "Grenier"])
        #expect(Set(index.locationIDs(inSubtreeOf: garage.id)) == [garage.id, workbench.id])
        #expect(index.locationIDs(inSubtreeOf: drill.id).isEmpty)
        #expect(index.rootLocation(of: bitInBox.id) == garage.id)
        #expect(index.rootLocation(of: attic.id) == attic.id)
        #expect(index.childLocations(of: garage.id).map(\.name) == ["Établi"])
    }

    @Test mutating func locationRowsAreDepthFirstWithoutItems() {
        let index = LocationIndex(tree: [garage, attic])
        let rows = index.locationRows
        #expect(rows.map(\.name) == ["Garage", "Établi", "Grenier"])
        #expect(rows.map(\.depth) == [0, 1, 0])
        #expect(rows[1].path == ["Garage", "Établi"])
    }

    @Test func realServerTree() throws {
        let tree = try decode([TreeItem].self, "entities-tree-with-items")
        let index = LocationIndex(tree: tree)
        let garage = try #require(index.roots.first { !index.childLocations(of: $0.id).isEmpty && $0.name == "Garage" })
        let shelf = try #require(index.childLocations(of: garage.id).first { $0.name == "Shelf A" })
        #expect(index.path(to: shelf.id) == ["Garage", "Shelf A"])
        #expect(index.itemCount(in: garage.id) >= index.itemCount(in: shelf.id))
        #expect(index.itemCount(in: shelf.id) >= 1)
    }
}

import Foundation

/// Lookup tables built from `GET /v1/entities/tree?withItems=true`: location
/// paths ("Garage › Workbench"), item counts including sub-locations, and the
/// flattened list used by location pickers.
public struct LocationIndex: Sendable, Equatable {
    public struct Node: Sendable, Equatable, Identifiable {
        public let id: UUID
        public let name: String
        public let isLocation: Bool
        public let parentID: UUID?
        public let childIDs: [UUID]
    }

    /// A location with its depth in the tree, in display order.
    public struct Row: Sendable, Equatable, Identifiable {
        public let id: UUID
        public let name: String
        public let depth: Int
        public let path: [String]
    }

    public private(set) var nodes: [UUID: Node] = [:]
    /// Root locations, in server order.
    public private(set) var rootIDs: [UUID] = []
    private var counts: [UUID: Int] = [:]

    public static let empty = LocationIndex(tree: [])

    public init(tree: [TreeItem]) {
        for root in tree { insert(root, parent: nil) }
        rootIDs = tree.filter { $0.type == "location" }.map(\.id)
        for root in tree { _ = countItems(root) }
    }

    private mutating func insert(_ item: TreeItem, parent: UUID?) {
        nodes[item.id] = Node(
            id: item.id,
            name: item.name,
            isLocation: item.type == "location",
            parentID: parent,
            childIDs: item.children.map(\.id)
        )
        for child in item.children { insert(child, parent: item.id) }
    }

    /// Items under a node, recursively (an item inside a box counts too).
    @discardableResult
    private mutating func countItems(_ item: TreeItem) -> Int {
        var total = 0
        for child in item.children {
            total += (child.type == "location" ? 0 : 1) + countItems(child)
        }
        counts[item.id] = total
        return total
    }

    public subscript(id: UUID) -> Node? { nodes[id] }

    public var roots: [Node] { rootIDs.compactMap { nodes[$0] } }

    /// Number of items in a location and all its sub-locations.
    public func itemCount(in locationID: UUID) -> Int { counts[locationID] ?? 0 }

    /// Names from the root down to `id`, inclusive.
    public func path(to id: UUID) -> [String] {
        var names: [String] = []
        var current = nodes[id]
        var seen = Set<UUID>()
        while let node = current, seen.insert(node.id).inserted {
            names.append(node.name)
            current = node.parentID.flatMap { nodes[$0] }
        }
        return names.reversed()
    }

    /// Path of the place an item is stored in, from its parent's ID.
    /// Falls back to `fallbackName` when the parent is not in the tree.
    public func pathString(forParent parentID: UUID?, fallbackName: String? = nil, separator: String = " › ") -> String? {
        if let parentID, nodes[parentID] != nil {
            return path(to: parentID).joined(separator: separator)
        }
        return fallbackName
    }

    /// The location itself and every location below it.
    public func locationIDs(inSubtreeOf id: UUID) -> [UUID] {
        guard let node = nodes[id], node.isLocation else { return [] }
        var result = [id]
        for child in node.childIDs { result += locationIDs(inSubtreeOf: child) }
        return result
    }

    /// The root location containing `id` (itself if it is a root).
    public func rootLocation(of id: UUID) -> UUID? {
        var current = nodes[id]
        var rootLocation: UUID?
        var seen = Set<UUID>()
        while let node = current, seen.insert(node.id).inserted {
            if node.isLocation { rootLocation = node.id }
            current = node.parentID.flatMap { nodes[$0] }
        }
        return rootLocation
    }

    /// Direct sub-locations of a location.
    public func childLocations(of id: UUID) -> [Node] {
        (nodes[id]?.childIDs ?? []).compactMap { nodes[$0] }.filter(\.isLocation)
    }

    /// Every location, depth-first, for pickers.
    public var locationRows: [Row] {
        var rows: [Row] = []
        func visit(_ id: UUID, depth: Int, path: [String]) {
            guard let node = nodes[id], node.isLocation else { return }
            let path = path + [node.name]
            rows.append(Row(id: id, name: node.name, depth: depth, path: path))
            for child in node.childIDs { visit(child, depth: depth + 1, path: path) }
        }
        for root in rootIDs { visit(root, depth: 0, path: []) }
        return rows
    }
}

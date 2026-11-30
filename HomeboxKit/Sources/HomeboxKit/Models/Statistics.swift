import Foundation

/// `GET /v1/groups/statistics` (`repo.GroupStatistics`): totals for the
/// current collection.
public struct GroupStatistics: Codable, Hashable, Sendable {
    public var totalUsers: Int
    public var totalItems: Int
    public var totalLocations: Int
    public var totalTags: Int
    /// Sum of purchase prices, in the collection's currency.
    public var totalItemPrice: Double
    public var totalWithWarranty: Int

    public init(totalUsers: Int = 1, totalItems: Int, totalLocations: Int, totalTags: Int,
                totalItemPrice: Double, totalWithWarranty: Int = 0) {
        self.totalUsers = totalUsers
        self.totalItems = totalItems
        self.totalLocations = totalLocations
        self.totalTags = totalTags
        self.totalItemPrice = totalItemPrice
        self.totalWithWarranty = totalWithWarranty
    }
}

/// One bar of `GET /v1/groups/statistics/locations` or `/tags`
/// (`repo.TotalsByOrganizer`): purchase value per location or tag.
public struct OrganizerTotal: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var total: Double

    public init(id: UUID = UUID(), name: String, total: Double) {
        self.id = id
        self.name = name
        self.total = total
    }
}

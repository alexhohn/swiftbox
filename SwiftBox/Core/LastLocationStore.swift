import Foundation

/// Remembers the location of the last item created, to propose it next time.
struct LastLocationStore {
    var defaults: UserDefaults = .standard
    static let key = "lastUsedLocationID"

    var locationID: UUID? {
        get { defaults.string(forKey: Self.key).flatMap(UUID.init(uuidString:)) }
        nonmutating set { defaults.set(newValue?.uuidString, forKey: Self.key) }
    }
}

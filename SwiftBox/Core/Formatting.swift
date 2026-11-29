import Foundation

enum Formatting {
    /// "× 3", "× 1,5" (locale-aware).
    static func quantity(_ value: Double, locale: Locale = .current) -> String {
        "× " + value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }
}

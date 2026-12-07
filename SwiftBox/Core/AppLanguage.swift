import Foundation

/// The app's language: the iPhone's, or one chosen in Settings.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case french = "fr"

    var id: String { rawValue }

    /// The language name in that language ("Français" for everyone).
    var nativeName: String? {
        switch self {
        case .system: nil
        case .english: "English"
        case .french: "Français"
        }
    }
}

/// Saves the choice like iOS's per-app language setting does: an
/// `AppleLanguages` entry in the app's own defaults, read at launch. The
/// change therefore applies the next time the app opens.
struct AppLanguageStore {
    static let key = "AppleLanguages"
    let defaults: UserDefaults
    /// The defaults domain of the app (the suite name in tests).
    let domain: String

    init(defaults: UserDefaults = .standard, domain: String = Bundle.main.bundleIdentifier ?? "app.swiftbox.ios") {
        self.defaults = defaults
        self.domain = domain
    }

    /// Only the app's own domain: `defaults.array(forKey:)` would also
    /// return the iPhone's language list.
    var selection: AppLanguage {
        get {
            guard let code = (defaults.persistentDomain(forName: domain)?[Self.key] as? [String])?.first else { return .system }
            let language = Locale.Language(identifier: code).languageCode?.identifier
            return AppLanguage.allCases.first { $0 != .system && $0.rawValue == language } ?? .system
        }
        nonmutating set {
            if newValue == .system {
                defaults.removeObject(forKey: Self.key)
            } else {
                defaults.set([newValue.rawValue], forKey: Self.key)
            }
        }
    }

    /// The choice the running app was opened with.
    static let atLaunch = AppLanguageStore().selection
}

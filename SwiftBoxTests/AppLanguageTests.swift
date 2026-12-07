import Foundation
import Testing
@testable import SwiftBox

@Suite("App language")
struct AppLanguageTests {
    private func makeStore() -> AppLanguageStore {
        let suite = "SwiftBoxTests-language-\(UUID().uuidString)"
        return AppLanguageStore(defaults: UserDefaults(suiteName: suite)!, domain: suite)
    }

    @Test func followsTheIPhoneUntilALanguageIsChosen() {
        let store = makeStore()
        #expect(store.selection == .system)
        store.selection = .french
        #expect(store.selection == .french)
        #expect(store.defaults.persistentDomain(forName: store.domain)?[AppLanguageStore.key] as? [String] == ["fr"])
        store.selection = .system
        #expect(store.selection == .system)
        #expect(store.defaults.persistentDomain(forName: store.domain)?[AppLanguageStore.key] == nil)
    }

    @Test func readsTheChoiceMadeInIOSSettings() {
        let store = makeStore()
        // iOS's per-app language setting may save a regional code.
        store.defaults.set(["fr-CH"], forKey: AppLanguageStore.key)
        #expect(store.selection == .french)
        store.defaults.set(["en-GB"], forKey: AppLanguageStore.key)
        #expect(store.selection == .english)
        store.defaults.set(["de"], forKey: AppLanguageStore.key)
        #expect(store.selection == .system)
    }
}

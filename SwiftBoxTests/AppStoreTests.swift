import Foundation
import Testing
@testable import SwiftBox

@Suite("App Store metadata")
struct AppStoreTests {
    private func info(_ key: String) -> Any? { Bundle.main.object(forInfoDictionaryKey: key) }

    @Test func infoPlist() {
        #expect(info("CFBundleDisplayName") as? String == "SwiftBox")
        #expect(info("CFBundleShortVersionString") as? String == "1.0.0")
        #expect(info("CFBundleVersion") as? String == "1")
        #expect(info("ITSAppUsesNonExemptEncryption") as? Bool == false)
        #expect(info("LSApplicationCategoryType") as? String == "public.app-category.productivity")
        #expect((info("NSCameraUsageDescription") as? String)?.isEmpty == false)
        #expect((info("NSPhotoLibraryUsageDescription") as? String)?.isEmpty == false)
    }

    @Test func frenchUsageDescriptions() throws {
        let fr = try #require(Bundle.main.path(forResource: "InfoPlist", ofType: "strings", inDirectory: nil, forLocalization: "fr"))
        let strings = try #require(NSDictionary(contentsOfFile: fr) as? [String: String])
        #expect(strings["NSCameraUsageDescription"]?.contains("appareil photo") == true)
        #expect(strings["NSPhotoLibraryUsageDescription"]?.contains("photothèque") == true)
    }

    @Test func privacyManifest() throws {
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try #require(NSDictionary(contentsOf: url) as? [String: Any])
        #expect(plist["NSPrivacyTracking"] as? Bool == false)
        #expect((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
        let apis = try #require(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        #expect(apis.count == 1)
        #expect(apis.first?["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults")
        #expect(apis.first?["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["CA92.1"])
    }
}

import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

@Suite("App Store metadata")
struct AppStoreTests {
    private func info(_ key: String) -> Any? { Bundle.main.object(forInfoDictionaryKey: key) }

    @Test func infoPlist() {
        #expect(info("CFBundleDisplayName") as? String == "SwiftBox")
        #expect(info("CFBundleShortVersionString") as? String == "1.0.1") // 1.0 (10) is on the App Store
        #expect(info("CFBundleVersion") as? String == "11")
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

@MainActor
@Suite("Demo mode")
struct DemoModeTests {
    @Test func demoNeedsNoServer() async throws {
        let session = SessionModel(auth: AuthService(store: InMemoryTokenStore()), connectivity: ConnectivityModel(monitorNetwork: false))
        session.startDemo()
        #expect(session.state == .loggedIn)
        #expect(session.isDemo)
        #expect(session.api is MockInventoryAPI)
        #expect(session.cachingAPI == nil)                // no disk cache
        #expect(session.serverURL == nil)                 // nothing to test or reach
        #expect(session.attachmentURL(entityID: UUID(), attachmentID: UUID()) == nil)

        let store = InventoryStore()
        _ = await session.run { try await store.load(api: $0) }
        #expect(!store.locations.roots.isEmpty)

        await session.logout()
        #expect(session.state == .loggedOut)
        #expect(!session.isDemo)
        #expect(session.api == nil)
    }

    @Test func demoAPINeverUsesTheNetwork() {
        let url = MockInventoryAPI().attachmentURL(entityID: UUID(), attachmentID: UUID(), attachmentToken: "")
        #expect(url.scheme == "swiftbox-demo")
    }
}

@Suite("Devices")
struct DeviceFamilyTests {
    @Test func iPhoneAndiPad() {
        // UIDeviceFamily 1 = iPhone, 2 = iPad.
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIDeviceFamily") as? [Int] == [1, 2])
    }

    @Test func iPadSupportsEveryOrientation() {
        // Required for Split View and Slide Over on iPad. Read the file itself:
        // on an iPhone, Bundle.main hides the "~ipad" keys.
        let url = Bundle.main.bundleURL.appendingPathComponent("Info.plist")
        let plist = (try? Data(contentsOf: url))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        let orientations = plist?["UISupportedInterfaceOrientations~ipad"] as? [String] ?? []
        #expect(Set(orientations) == [
            "UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown",
            "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight",
        ])
    }
}

# Changelog

All notable changes to SwiftBox are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow [Semantic Versioning](https://semver.org/). Build numbers are the App Store Connect builds.

## [Unreleased]

## [1.1.1] (build 16) — unreleased

### Changed
- iPad in a wide window: one 3-column view (sections and rooms, list, details) instead of a tab bar that turns into a sidebar.
- App Store listing: iPad screenshots without black corners, description that covers iPad.

### Fixed
- iPad in portrait: after showing and hiding the sidebar, the titles, buttons and search field slid under the tab bar (iPadOS 27).
- iPad: a white strip at the top of the screen, and an overflow chevron in the tab bar in portrait.
- Statistics: in the value-by-location and value-by-tag charts, names could overlap the bar of the row above; each name now sits above its own bar. The last date of the purchase price chart is no longer cut off.

## [1.1.0] (build 15) — 2026-12-13

### Added
- iPad support. In a wide window the tabs become a sidebar (with Statistics and shortcuts to each top-level location), and Items and Locations show the list and the selected item or location side by side. Every orientation, Split View and Slide Over are supported; in a narrow window the app behaves as on iPhone.
- Keyboard shortcuts: ⌘N adds an item, ⇧⌘N adds a location.

### Fixed
- "Item" was not translated in French (item templates and the demo inventory's item type).

## [1.0.1] (build 11) — 2026-12-07

### Added
- Settings › Language: choose English, French or the iPhone's language. The choice is shared with iOS Settings › SwiftBox › Language and applies when the app is reopened.

### Changed
- The demo inventory is translated: it shows in English or French, like the rest of the app.

### Fixed
- The app opens straight on the cached inventory and checks the server in the background, instead of waiting up to ~37 s on a blank loading screen when the server is slow or a VPN is still connecting ([#11](https://github.com/alexhohn/swiftbox/issues/11)).

## [1.0.0] (build 10) — 2026-12-01

First App Store release. Requires Homebox 0.26 or newer and iOS 17.

- Items, locations and sub-locations, tags, custom fields, quantities, purchase and warranty details, maintenance.
- Photos, documents (receipts, manuals, warranties) and label printing.
- Scan Homebox QR labels and barcodes; product lookup by EAN; item QR codes generated on the device.
- Offline mode: cached items and locations, quantity changes queued and sent when the server is back.
- Several servers and accounts, several collections per account.
- CSV import with preview and CSV export, item templates, statistics and purchase price history, collection members and invitations, notifiers, collection backup, profile and API keys.
- Plain HTTP on the local network and over Tailscale; HTTPS everywhere else.
- Demo mode, with no server and no network request.

[Unreleased]: https://github.com/alexhohn/swiftbox/compare/v1.1.1...HEAD
[1.1.1]: https://github.com/alexhohn/swiftbox/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/alexhohn/swiftbox/compare/v1.0.1...v1.1.0
[1.0.1]: https://github.com/alexhohn/swiftbox/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/alexhohn/swiftbox/releases/tag/v1.0.0

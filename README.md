# SwiftBox

A free, native iPhone app for [Homebox](https://github.com/sysadminsmedia/homebox), the self-hosted home inventory.

[Download on the App Store](https://apps.apple.com/app/id6840762310) · [Changelog](CHANGELOG.md) · [Report a bug](https://github.com/alexhohn/swiftbox/issues/new/choose) · [Homebox discussion](https://github.com/sysadminsmedia/homebox/discussions/1878) · [En français](#en-français)

> Community project, not affiliated with the Homebox team.

<p>
  <img src="docs/screenshots/en/6.3/01-items.png" width="19%" alt="Items">
  <img src="docs/screenshots/en/6.3/02-item.png" width="19%" alt="Item">
  <img src="docs/screenshots/en/6.3/03-edit-photos.png" width="19%" alt="Editing with photos">
  <img src="docs/screenshots/en/6.3/04-locations.png" width="19%" alt="Locations">
  <img src="docs/screenshots/en/6.3/05-tags.png" width="19%" alt="Tag filter">
</p>

SwiftBox is a client only: no SwiftBox account, no cloud, no analytics. The app talks to your own Homebox server and nothing else.

## Features

- Items, locations and sub-locations, tags, custom fields, quantities, purchase and warranty details, maintenance.
- Photos from the camera or library, and documents (receipts, manuals, warranties), including scanned ones.
- Scan a Homebox QR label to open the item, or a barcode to find the item or look up the product by EAN.
- Item QR codes generated on the phone, label preview and printing.
- **Offline mode**: items, locations and the items you have opened stay cached. When the server cannot be reached you can still browse, and +/− quantity changes are queued and sent when it is back.
- Several servers and accounts, and the collections (groups) of each account.
- CSV import with a preview, CSV export, item templates, statistics and purchase price history, members and invitations, notifiers, collection backup.
- English and French, chosen in Settings › Language.
- A demo mode ("Try with Demo Data") to look around without a server.

## Requirements

- iPhone with **iOS 17** or later.
- **Homebox 0.26** or newer (the "entities" API).

## Connecting to your server

- **Local network**: plain HTTP works for `.local` names and IP addresses (`NSAllowsLocalNetworking`).
- **Tailscale**: `http://100.x.y.z:7745` and `http://<machine>.<tailnet>.ts.net:7745` both work. `project.yml` adds a single ATS exception for `ts.net`; traffic inside a tailnet is encrypted by WireGuard. Even better, `tailscale serve` publishes Homebox over HTTPS with no exception at all.
- **Anywhere else**: HTTPS is required. There is no `NSAllowsArbitraryLoads`.
- **Umbrel**: Umbrel's authentication proxy sits in front of the app's port, so a third-party app cannot reach the API without bypassing it (see the issues).

The **Test** button on the login screen and in Settings calls `/api/v1/status` and shows the server version.

## Building from source

Requirements: Xcode with the iOS 26 SDK or newer, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) if you add or remove files.

```bash
open SwiftBox.xcodeproj
```

| Folder | Contents |
|---|---|
| `HomeboxKit/` | Swift package: async/await API client, models, authentication (token in the Keychain), CSV import, statistics, maintenance |
| `SwiftBox/` | The SwiftUI app |
| `project.yml` | [XcodeGen](https://github.com/yonaskolb/XcodeGen) definition of `SwiftBox.xcodeproj`; run `xcodegen generate` after changing it |
| `docs/API-NOTES.md` | Notes on the Homebox API and its quirks |

SwiftUI only, no third-party dependencies: `URLSession`, `Codable`, Keychain, Swift Charts.

Tests:

```bash
(cd HomeboxKit && swift test)
xcodebuild test -scheme SwiftBox -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Launch the app with the `-demo` argument to use the demo inventory without a server.

## Contributing

Bug reports, feature requests and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), and [SECURITY.md](SECURITY.md) for security problems.

## En français

SwiftBox est une application iPhone native et libre pour [Homebox](https://github.com/sysadminsmedia/homebox), l'inventaire domestique auto-hébergé. C'est un projet communautaire, non affilié à l'équipe Homebox.

- Disponible gratuitement sur l'[App Store](https://apps.apple.com/app/id6840762310), en français et en anglais.
- Nécessite iOS 17 ou plus récent et Homebox 0.26 ou plus récent.
- Aucun compte SwiftBox, aucun cloud, aucune mesure d'audience : l'app ne parle qu'à votre serveur Homebox.
- Objets, emplacements, étiquettes, champs personnalisés, photos et documents, scan des étiquettes QR et des codes-barres, mode hors ligne, plusieurs serveurs, comptes et collections, import et export CSV, statistiques.
- Fonctionne en HTTP sur le réseau local et via Tailscale ; HTTPS obligatoire partout ailleurs.

Les problèmes et suggestions sont les bienvenus dans les [issues](https://github.com/alexhohn/swiftbox/issues), en français ou en anglais.

## License

GPL-3.0. See [LICENSE](LICENSE).

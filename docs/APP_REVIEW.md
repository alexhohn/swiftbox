# Notes for App Review · Notes pour la revue

## English (to paste in App Store Connect › App Review Information › Notes)

SwiftBox is a client for **Homebox**, a free, open-source home inventory server that people host themselves (on a NAS, a Raspberry Pi, a home server). The app has no backend of its own and no account with us: users connect to their own Homebox server with the account they created on it.

**How to review without a server.** On the login screen, tap **"Try with Demo Data"** (at the bottom). The app opens with a sample inventory kept in memory. Everything can be tried: browsing items and locations, search, tags, item details, editing, quantities, custom fields, warranty filter, maintenance, CSV import/export, statistics (including purchase price history and bill of materials), label printing, item templates, collection members and invitations, collection details and currency, profile and API keys, product lookup from a barcode and QR codes. In demo mode the app makes no network request at all, and a "Demo mode" pill is shown above the tab bar. To leave it: Settings › Leave Demo Mode.

If you prefer a real server, Homebox runs in one command: `docker run -p 7745:7745 ghcr.io/sysadminsmedia/homebox:latest`, then create an account in the web interface at `http://<host>:7745` and use the same address in the app.

**Testing a webhook.** Settings › Collection › Notifiers creates a server-side webhook; "Test" asks the *server* to POST to that URL. To see the request, get a free URL from `https://webhook.site` in a browser, paste it into the app (plain https links are converted to `generic+https://…`, the format Homebox expects) and tap Test — the request appears in that browser tab. The Homebox server needs outbound HTTPS. No webhook is required to use the app.

**Permissions.**
- Camera: taking photos of items, scanning Homebox QR labels and barcodes, scanning documents (receipts, manuals).
- Photo library: adding existing photos to an item (PhotosPicker, read only).
- Local network: reaching the user's server on their home network.

**App Transport Security.** Self-hosted servers usually run over plain HTTP on the home network or over Tailscale (a WireGuard VPN), because they have no public domain or certificate.
- `NSAllowsLocalNetworking = YES`: `.local` names, unqualified host names and IP addresses (including Tailscale's 100.64.0.0/10 addresses).
- `NSExceptionDomains` › `ts.net` (with subdomains) › `NSExceptionAllowsInsecureHTTPLoads = YES`: Tailscale MagicDNS names (`machine.tailnet.ts.net`). Traffic between devices of a tailnet is end-to-end encrypted by WireGuard, so HTTP inside it is not exposed.
- No `NSAllowsArbitraryLoads`: any other domain requires HTTPS.

**Encryption.** Only Apple's standard HTTPS (URLSession) is used: `ITSAppUsesNonExemptEncryption = NO`.

**Data.** The app collects nothing. Inventory data goes only between the device and the user's own server. The session token is kept in the Keychain; a read cache is kept in the app's Application Support folder (excluded from backups) and deleted on logout. No analytics, no tracking, no third-party SDK.

## Français

SwiftBox est un client pour **Homebox**, un serveur d'inventaire domestique libre que chacun héberge chez soi. L'app n'a pas de serveur à nous ni de compte chez nous : l'utilisateur se connecte à son propre serveur Homebox.

**Tester sans serveur :** sur l'écran de connexion, toucher **« Essayer avec des données de démo »**. L'app s'ouvre sur un inventaire fictif en mémoire, sans aucune requête réseau, avec une pastille « Mode démo ». Tout est essayable : objets et emplacements, recherche, étiquettes, fiche et édition d'objet, quantités, champs personnalisés, garantie, maintenance, import/export CSV, statistiques (dont l'historique du prix d'achat et la nomenclature), impression d'étiquettes, modèles d'objet, membres et invitations, détails et devise de la collection, profil et clés API, recherche de produit par code-barres et codes QR. Pour en sortir : Réglages › Quitter le mode démo.

**Tester un webhook :** Réglages › Collection › Notificateurs crée un webhook côté serveur ; « Tester » demande au *serveur* d'envoyer un POST à cette URL. Pour voir la requête, prendre une URL gratuite sur `https://webhook.site` dans un navigateur, la coller dans l'app (les liens https simples sont convertis en `generic+https://…`, le format attendu par Homebox) et toucher Tester : la requête apparaît dans l'onglet du navigateur. Le serveur Homebox doit pouvoir sortir en HTTPS. Aucun webhook n'est nécessaire pour utiliser l'app.

**Autorisations :** appareil photo (photos des objets, scan des étiquettes QR et des codes-barres, scan de documents), photothèque (ajout de photos existantes), réseau local (accès au serveur à la maison).

**ATS :** HTTP autorisé seulement sur le réseau local (`NSAllowsLocalNetworking`) et pour les noms Tailscale `*.ts.net`, dont le trafic est chiffré par WireGuard. Tout autre domaine exige HTTPS.

**Données :** aucune collecte. Les données restent entre l'iPhone et le serveur de l'utilisateur.

## URLs to enter in App Store Connect

- **Privacy Policy URL:** `https://alexhohn.github.io/swiftbox/privacy.html`
- **Support URL:** `https://github.com/alexhohn/swiftbox/issues`

The privacy page is published from `docs/privacy.html` (same text as `docs/PRIVACY.md`) via GitHub Pages, source `main` / `/docs`. Check that the URL loads before pasting it into App Store Connect.

## Checklist before submitting

- [x] Apple Developer Team ID set in `project.yml` (`DEVELOPMENT_TEAM = X5WJECYYEE`)
- [ ] Final bundle ID registered in App Store Connect (`app.swiftbox.ios`)
- [ ] App Store Connect record: name "SwiftBox", category Productivity, age rating 4+
- [ ] Privacy "nutrition label": **Data Not Collected**
- [x] Publish `docs/privacy.html` via GitHub Pages (live at the URL above)
- [ ] Set the Support URL above
- [x] Screenshots: iPhone 6.9", 6.5" and the required 6.3" Dynamic Island slot (iPhone only in 1.0, no iPad screenshots needed), taken in demo mode — see `docs/screenshots/`
- [ ] Xcode › Organizer › archive › "Generate Privacy Report" reviewed
- [x] Name check: "Homebox" is used only to describe compatibility ("for Homebox"), the app is not affiliated with the Homebox project (stated in `README.md`)

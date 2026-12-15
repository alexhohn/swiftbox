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

## App Store copy · Textes à coller

Name / Nom : **SwiftBox** (fr-FR) · **SwiftBox Inventory** (en-US, le nom « SwiftBox » est déjà pris sur l'App Store américain) · Category / Catégorie : **Productivity / Productivité** · Age rating : **4+** (already set). Version 1.0 (build 10) is live on the App Store: `https://apps.apple.com/app/id6840762310`. The “What's New” texts of each update are below.

### English

Subtitle (26/30):
```
Inventory for your Homebox
```

Promotional text (142/170):
```
Your Homebox inventory, even offline. Scan labels and barcodes, print QR tags, track warranties and photos — all in sync with your own server.
```

Description (1368/4000):
```
SwiftBox is an iPhone and iPad client for Homebox, the free, open-source home inventory server you host yourself. There is no SwiftBox account and no cloud service: your data stays between your device and your server.

BROWSE AND ORGANIZE
• Items, locations and sub-locations, tags, custom fields, quantities and purchase details
• Warranty tracking with an expiring-soon filter, maintenance history and bill of materials
• Photos, documents and label printing (PNG/PDF, Quick Look)

WORK FAST
• Scan QR codes and barcodes to open an item or look up a product
• Generate an item QR code on the device — no network needed
• CSV import with preview, CSV export, item templates and duplication

WORK OFFLINE
• View cached items and locations without a connection
• Quantity changes queued and synced automatically when the server returns
• Multiple servers, multiple collections and a cache per account

MORE
• Statistics, purchase price history, collection members and invitations
• Notifiers, backup and restore, profile and API keys
• iPad: sidebar, list and details side by side, Split View and keyboard shortcuts
• Demo mode: try everything with no server and no network request

Privacy: the app collects nothing. The session token is stored in the iOS Keychain; the offline cache is excluded from backups and deleted on logout.

Requires a Homebox server (v0.26+).
```

Keywords (87/100):
```
homebox,inventory,home,organizer,asset,barcode,qr,offline,selfhosted,label,warranty,csv
```

### Français

Sous-titre (23/30) :
```
Inventaire pour Homebox
```

Texte promotionnel (167/170) :
```
Votre inventaire Homebox, même hors ligne. Scannez étiquettes et codes-barres, imprimez des QR, suivez garanties et photos — tout reste synchronisé avec votre serveur.
```

Description (1510/4000) :
```
SwiftBox est un client iPhone et iPad pour Homebox, le serveur d'inventaire domestique libre que vous hébergez vous-même. Il n'y a ni compte SwiftBox ni service cloud : vos données circulent uniquement entre votre appareil et votre serveur.

PARCOURIR ET ORGANISER
• Objets, emplacements et sous-emplacements, étiquettes, champs personnalisés, quantités et détails d'achat
• Suivi de la garantie avec filtre « bientôt expirée », historique de maintenance et nomenclature
• Photos, documents et impression d'étiquettes (PNG/PDF, Quick Look)

ALLER VITE
• Scan des QR codes et codes-barres pour ouvrir un objet ou chercher un produit
• QR code d'un objet généré sur l'appareil, sans réseau
• Import CSV avec aperçu, export CSV, modèles d'objet et duplication

HORS LIGNE
• Consultation des objets et emplacements mis en cache sans connexion
• Changements de quantité mis en attente puis synchronisés au retour du serveur
• Plusieurs serveurs, plusieurs collections et un cache par compte

ET AUSSI
• Statistiques, historique du prix d'achat, membres et invitations de la collection
• Notificateurs, sauvegarde et restauration, profil et clés API
• iPad : barre latérale, liste et fiche côte à côte, Split View et raccourcis clavier
• Mode démo : tout essayer sans serveur et sans requête réseau

Confidentialité : l'app ne collecte aucune donnée. Le jeton de session est dans le Trousseau d'iOS ; le cache hors ligne est exclu des sauvegardes et supprimé à la déconnexion.

Nécessite un serveur Homebox (v0.26+).
```

Mots-clés (96/100) :
```
homebox,inventaire,maison,organisateur,objet,barcode,qr,horsligne,serveur,etiquette,garantie,csv
```

## What's New · Nouveautés

### 1.1.1 (16)

English:
```
• iPad: a clearer layout in three columns (sections, list, details), in portrait and landscape.
• iPad: fixed titles and buttons that could slide under the tab bar in portrait, and a white strip at the top of the screen.
```

Français :
```
• iPad : une présentation plus claire en trois colonnes (rubriques, liste, détails), en portrait comme en paysage.
• iPad : les titres et boutons ne passent plus sous la barre d'onglets en portrait, et la bande blanche en haut de l'écran a disparu.
```

### 1.1.0 (15)

English:
```
• SwiftBox now runs on iPad. In landscape, a sidebar gives you your items, locations, statistics and rooms, with the list and the item details side by side. Split View, Slide Over and every orientation are supported.
• Keyboard shortcuts on iPad: ⌘N adds an item, ⇧⌘N adds a location.
• Fixed: "Item" was not translated in French.
```

Français :
```
• SwiftBox fonctionne maintenant sur iPad. En paysage, une barre latérale donne accès aux objets, aux emplacements, aux statistiques et aux pièces, avec la liste et la fiche côte à côte. Split View, Slide Over et toutes les orientations sont pris en charge.
• Raccourcis clavier sur iPad : ⌘N ajoute un objet, ⇧⌘N ajoute un emplacement.
• Corrigé : « Item » n'était pas traduit en français.
```

### 1.0.1 (11)

English:
```
• Faster launch: SwiftBox now opens straight on your saved inventory and checks your server in the background. No more waiting on a loading screen when the server is slow or your VPN is still connecting.
• Choose the app's language in Settings › Language: English, French or the same as your iPhone.
• The demo inventory is now in English too.
```

Français :
```
• Lancement plus rapide : SwiftBox s'ouvre directement sur votre inventaire enregistré et contacte le serveur en arrière-plan. Plus d'attente sur un écran de chargement quand le serveur est lent ou que le VPN se connecte encore.
• Choisissez la langue de l'app dans Réglages › Langue : français, anglais ou comme l'iPhone.
• L'inventaire de démonstration existe maintenant aussi en anglais.
```

## URLs to enter in App Store Connect

- **Privacy Policy URL:** `https://alexhohn.github.io/swiftbox/privacy.html`
- **Support URL:** `https://github.com/alexhohn/swiftbox/issues`

The privacy page is published from `docs/privacy.html` (same text as `docs/PRIVACY.md`) via GitHub Pages, source `main` / `/docs`. Check that the URL loads before pasting it into App Store Connect.

## Checklist before submitting

- [x] Apple Developer Team ID set in `project.yml` (`DEVELOPMENT_TEAM = X5WJECYYEE`)
- [x] Final bundle ID registered in App Store Connect (`app.swiftbox.ios`) — verified with the App Store Connect API
- [x] App Store Connect record: names "SwiftBox" (fr-FR) and "SwiftBox Inventory" (en-US), age rating 4+ — verified with the API
- [x] Category Productivity and the English/French app info localizations (filled in)
- [ ] Privacy "nutrition label": **Data Not Collected**
- [x] Publish `docs/privacy.html` via GitHub Pages (live at the URL above)
- [x] Set the Support URL above (the GitHub Issues page is live)
- [x] Screenshots: iPhone 6.9", 6.5" and the required 6.3" Dynamic Island slot (iPhone only in 1.0, no iPad screenshots needed), taken in demo mode, in French and in English for the en-US listing — see `docs/screenshots/`
- [x] iPad (1.1.0): 13" iPad screenshots, 2752 × 2064 landscape, in French and in English, taken in demo mode on the iPad Pro 13-inch (M5) simulator.
- [ ] Xcode › Organizer › archive › "Generate Privacy Report" reviewed
- [x] Name check: "Homebox" is used only to describe compatibility ("for Homebox"), the app is not affiliated with the Homebox project (stated in `README.md`)

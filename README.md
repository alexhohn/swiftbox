# SwiftBox

**FR** · Application iOS native et libre pour [Homebox](https://github.com/sysadminsmedia/homebox), l'inventaire domestique auto-hébergé.
**EN** · A free, native iOS app for [Homebox](https://github.com/sysadminsmedia/homebox), the self-hosted home inventory.

> Projet communautaire, non affilié à l'équipe Homebox. · Community project, not affiliated with the Homebox team.

## Français

- SwiftUI, iOS 17 minimum, compilé avec le SDK iOS 26 (Liquid Glass automatique sur iOS 26).
- Aucune dépendance tierce : `URLSession`, `Codable`, Keychain.
- Compatible avec Homebox **0.26 ou plus récent** (API « entities »).

Structure :

| Dossier | Contenu |
|---|---|
| `HomeboxKit/` | Package Swift : client API async/await, modèles, authentification, jeton dans le Keychain |
| `SwiftBox/` | Application SwiftUI (connexion, objets, emplacements, réglages) |
| `project.yml` | Définition [XcodeGen](https://github.com/yonaskolb/XcodeGen) du projet `SwiftBox.xcodeproj` |
| `scripts/capture-fixtures.py` | Capture anonymisée des réponses de votre serveur pour les tests |

Lancer :

```bash
open SwiftBox.xcodeproj
```

Tests du package :

```bash
cd HomeboxKit && swift test
```

Tests de l'app (view models) :

```bash
xcodebuild test -project SwiftBox.xcodeproj -scheme SwiftBox -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Mode démo (build Debug) : lancer l'app avec l'argument `-demo` pour parcourir des données factices sans serveur.

Après modification de `project.yml` : `xcodegen generate`.

Serveur en HTTP sur le réseau local (`.local`, adresse IP) : autorisé par `NSAllowsLocalNetworking`. Pour un accès hors du réseau local, utilisez HTTPS ou Tailscale.

Umbrel : le proxy d'authentification d'Umbrel se place devant le port de l'app ; l'API n'est pas joignable directement par une app tierce sans le contourner (voir les issues).

### Accès à distance avec Tailscale

- Adresse du serveur : `http://<machine>.<tailnet>.ts.net:7745` (MagicDNS) ou `http://100.x.y.z:7745`.
- Les adresses IP `100.x` sont déjà couvertes par `NSAllowsLocalNetworking`. Les noms `*.ts.net` ne le sont pas : `project.yml` ajoute donc une seule exception ATS, `NSExceptionDomains` → `ts.net` (sous-domaines inclus, HTTP autorisé). Le trafic dans un tailnet est chiffré par WireGuard. Aucun `NSAllowsArbitraryLoads` : tout autre domaine reste en HTTPS obligatoire.
- Encore mieux : `tailscale serve` publie Homebox en HTTPS (`https://<machine>.<tailnet>.ts.net`), sans exception ATS.
- Le bouton **Tester** (écran de connexion et Réglages) appelle `/api/v1/status` et affiche la version du serveur.

### Hors ligne

Les objets, emplacements, étiquettes, fiches consultées et miniatures sont gardés dans `Application Support/SwiftBoxCache/<serveur>/` (exclu des sauvegardes iCloud). Au lancement, l'app affiche ce cache puis rafraîchit. Si le serveur est injoignable, un bandeau « Hors ligne — données du … » s'affiche et les modifications sont désactivées. Les changements de quantité (− / +) sont mis en file et envoyés au retour du réseau : la dernière valeur l'emporte. Le cache est effacé à la déconnexion.

## English

- SwiftUI, iOS 17+, built with the iOS 26 SDK (Liquid Glass on iOS 26).
- No third-party dependencies: `URLSession`, `Codable`, Keychain.
- Works with Homebox **0.26 or newer** (the "entities" API).

`HomeboxKit/` is the networking package (API client, models, auth, Keychain token storage), `SwiftBox/` the app. Open `SwiftBox.xcodeproj`, run package tests with `cd HomeboxKit && swift test`, regenerate the project with `xcodegen generate`.

## Licence · License

GPL-3.0 — voir / see [LICENSE](LICENSE).

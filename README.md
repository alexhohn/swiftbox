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

Serveur en HTTP sur le réseau local (`.local`, adresse IP) : autorisé. Pour un accès hors du réseau local, utilisez HTTPS.
Umbrel : le proxy d'authentification d'Umbrel se place devant le port de l'app ; l'API n'est pas joignable directement par une app tierce sans le contourner (voir les issues).

## English

- SwiftUI, iOS 17+, built with the iOS 26 SDK (Liquid Glass on iOS 26).
- No third-party dependencies: `URLSession`, `Codable`, Keychain.
- Works with Homebox **0.26 or newer** (the "entities" API).

`HomeboxKit/` is the networking package (API client, models, auth, Keychain token storage), `SwiftBox/` the app. Open `SwiftBox.xcodeproj`, run package tests with `cd HomeboxKit && swift test`, regenerate the project with `xcodegen generate`.

## Licence · License

GPL-3.0 — voir / see [LICENSE](LICENSE).

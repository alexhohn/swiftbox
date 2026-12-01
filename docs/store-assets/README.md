# Visuels App Store « Header and Search Results » (iOS 27, optionnels)

| Fichier | Taille | Usage |
|---|---|---|
| `header-3840x1646.png` | 3840 × 1646 (21:9) | Entête de la fiche App Store (fr-FR) |
| `search-3840x2560.png` | 3840 × 2560 (3:2) | Résultats de recherche (fr-FR) |
| `en/header-3840x1646.png` | 3840 × 1646 (21:9) | Entête de la fiche App Store (en-US) |
| `en/search-3840x2560.png` | 3840 × 2560 (3:2) | Résultats de recherche (en-US) |

PNG RGB sans canal alpha. Titre et captures dans une marge de 8 % sur chaque
bord (l'image peut être recadrée). Pas de prix, d'URL, de © ni de logo
d'autre plateforme.

- Version française : nom `SwiftBox`, capture `01-objets.png` et
  `04-emplacements.png` de `docs/screenshots` (6,9").
- Version anglaise : nom `SwiftBox Inventory` (nom de la fiche en-US), captures
  `01-items.png` et `04-locations.png` de `docs/screenshots/en/6.3`.

Ces visuels ne se téléversent pas par l'API App Store Connect : ils se déposent
dans la fiche, section des visuels de la version.

Regénérer les deux langues depuis la racine du dépôt :

    swift scripts/make-store-assets.swift

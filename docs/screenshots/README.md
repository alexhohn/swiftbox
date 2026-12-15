# Captures App Store

Mode démo (`-demo -screenshots`), barre d'état propre (`xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3`). Les captures 6,9" et 6,3" combinent deux prises du même écran : une sans masque et une avec `xcrun simctl io booted screenshot --mask=black`. `swift scripts/island-only.swift sans-masque.png masque.png sortie.png` ne recopie de la seconde que la bande de la Dynamic Island (tiers central, 6 % du haut) : l'île reste noire et les coins restent carrés, App Store Connect les arrondit lui-même. PNG sans canal alpha (App Store Connect refuse la transparence).

| Fichier | Taille | Appareil |
|---|---|---|
| `01-objets.png` … `05-etiquettes.png` | 1320 × 2868 | iPhone 6,9" (iPhone 17 Pro Max) : case « iPhone avec Dynamic Island (grand écran) » |
| `6.3/01-objets.png` … `6.3/05-etiquettes.png` | 1206 × 2622 | iPhone 6,3" (iPhone 17 Pro) : case obligatoire « iPhone avec Dynamic Island (écran moyen) » |
| `6.5/01-objets.png` … `6.5/05-etiquettes.png` | 1284 × 2778 | iPhone 6,5" (iPhone 14 Plus) |
| `en/6.3/01-items.png` … `05-tags.png` | 1206 × 2622 | iPhone 6,3", fiche en-US (noms de fichiers en anglais) |

1. Liste des objets · 2. Fiche d'un objet · 3. Édition avec photos · 4. Emplacements · 5. Filtre par étiquette.

## Regénérer les captures 6,3"

`SwiftBoxUITests/StoreScreenshotsUITests` parcourt ces cinq écrans dans la démo et laisse un marqueur à chacun ; `scripts/capture-store-screenshots.py` attend chaque marqueur, prend les deux captures et assemble l'île :

```bash
scripts/capture-store-screenshots.py fr --udid <UDID de l'iPhone 17 Pro>
scripts/capture-store-screenshots.py en --udid <UDID de l'iPhone 17 Pro>
```

Le test et le script partagent la langue (`en`/`fr`), les libellés attendus et les noms de fichiers. La barre d'état et le mode démo sont posés par le script ; `xcrun simctl list devices` donne l'UDID. Les fichiers arrivent dans `docs/screenshots/6.3/` en français et dans `docs/screenshots/en/6.3/` en anglais.

Pas de capture du scan : la caméra n'existe pas sur le simulateur ; à faire sur un iPhone réel.

## iPad 13"

`2752 × 2064` (paysage), iPad Pro 13 pouces (M5), mode démo, barre d'état 9:41. Comme pour l'iPhone : `simctl io screenshot` **sans** `--mask` (coins carrés, App Store Connect les arrondit ; le masque laisse des coins noirs). Simulateur en français pour les captures françaises, en anglais pour les anglaises, pour que la date de la barre d'état soit dans la bonne langue. 1. Objets avec fiche · 2. Achat et garantie · 3. Modification · 4. Emplacements · 5. Statistiques.

Test : `testCaptureiPadStoreScreens` (`TEST_RUNNER_STORE_SCREENSHOTS=1`, `TEST_RUNNER_STORE_SCREENSHOT_LANGUAGE=fr|en`), sur iOS 27.2 (sur 26.3 l'app s'ouvre en petite fenêtre). Pendant la capture, garder l'écran du simulateur affiché en direct : un simulateur qui tourne sans affichage rend la ligne sélectionnée turquoise, et elle se reflète dans la barre latérale vitrée.

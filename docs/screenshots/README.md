# Captures App Store

Mode démo (`-demo -screenshots`), français, barre d'état propre (`xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3`). Les captures 6,9" et 6,3" combinent deux prises du même écran : une sans masque et une avec `xcrun simctl io booted screenshot --mask=black`. `swift scripts/island-only.swift sans-masque.png masque.png sortie.png` ne recopie de la seconde que la bande de la Dynamic Island (tiers central, 6 % du haut) : l'île reste noire et les coins restent carrés, App Store Connect les arrondit lui-même. PNG sans canal alpha (App Store Connect refuse la transparence).

| Fichier | Taille | Appareil |
|---|---|---|
| `01-objets.png` … `05-etiquettes.png` | 1320 × 2868 | iPhone 6,9" (iPhone 17 Pro Max) : case « iPhone avec Dynamic Island (grand écran) » |
| `6.3/01-objets.png` … `6.3/05-etiquettes.png` | 1206 × 2622 | iPhone 6,3" (iPhone 17 Pro) : case obligatoire « iPhone avec Dynamic Island (écran moyen) » |
| `6.5/01-objets.png` … `6.5/05-etiquettes.png` | 1284 × 2778 | iPhone 6,5" (iPhone 14 Plus) |

1. Liste des objets · 2. Fiche d'un objet · 3. Édition avec photos · 4. Emplacements · 5. Filtre par étiquette.

Pas de capture du scan : la caméra n'existe pas sur le simulateur ; à faire sur un iPhone réel.

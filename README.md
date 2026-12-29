# NutriLens iOS

Coquille iPhone native ultra-légère pour **NutriLens** (`https://nutrilens-umber.vercel.app`), conçue pour être installée gratuitement via **SideStore** avec renouvellement automatique en Wi-Fi.

## Comment ça fonctionne ?

- **Aucune clé secrète ici** : ce dépôt contient uniquement la coquille iPhone et l'adresse publique de ton app NutriLens.
- **Fabrication automatique** : à chaque envoi sur GitHub, l'onglet **Actions** fabrique automatiquement le fichier `NutriLens.ipa`, le publie dans **Releases** et met à jour `source.json` pour SideStore.
- **Mises à jour instantanées** : toute modification sur ton site NutriLens (Vercel) apparaît immédiatement dans l'app iPhone sans rien réinstaller.

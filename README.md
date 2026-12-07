# SuperDock

Utilitaire natif macOS (100 % Swift / AppKit + SwiftUI) réunissant un **Multi-Dock par écran**, des **aperçus de fenêtres en direct au survol**, le **redimensionnement couplé façon Split-View**, un **Mini-Rectangle** respectant les Docks, la **téléportation du curseur**, et un **organiseur visuel d'écrans**.

Basé sur l'excellent [MultiScreenDock](https://github.com/fgomsan/MultiScreenDock) (Licence MIT).

## Fonctionnalités principales

* **Multi-Dock indépendant par écran** : position (*Gauche / Bas / Droite*), visibilité (*Fixe*, *Intelligent*, *Auto-hide*), taille des icônes, piles de dossiers et barre de menus secondaire.
* **Aperçus de fenêtres au survol sur tous les écrans** (`ScreenCaptureKit`) : miniatures en direct (y compris fenêtres réduites via cache), boutons *Envoyer sur l'autre écran*, *Réduire*, *Fermer* et **Tout fermer**.
* **Ouverture sur l'écran du Dock cliqué** : cliquer une icône dans le Dock d'un écran amène directement sa fenêtre principale sur cet écran.
* **Redimensionnement couplé (Split-View)** : glisser la zone centrale du bord partagé entre deux fenêtres collées les redimensionne ensemble avec une poignée native discrète ; les 20 % haut/bas ne redimensionnent qu'une seule fenêtre.
* **Mini-Rectangle intégré** : moitiés, tiers (idéal écran panoramique), quarts, maximiser **sans jamais passer sous le Dock**, alternance `1/2 → 2/3 → 1/3`, raccourcis personnalisables.
* **Portail & Écrans** : téléportation du curseur (`⌥ Espace`), transfert de fenêtre active (`⌥ ⇧ Espace`), portail sur les coins bloqués des écrans empilés, organiseur magnétique d'écrans (`CGConfigureDisplayOrigin`) et sélecteur de résolutions HiDPI.
* **Icône 100 % paramétrique en code** : générée par [scripts/generate_icon.swift](scripts/generate_icon.swift) (variantes `amber` et `cyan`).
* **Interface Bento SwiftUI en français** + rechargement live via `DistributedNotificationCenter` (`com.romainsamson.SuperDock.reloadSettings`).

## Compilation (macOS 14+ Apple Silicon)

```bash
./build.sh
# Ou avec la variante d'icône cyan :
ICON_THEME=cyan ./build.sh
```

L'application est compilée, signée (automatiquement avec votre certificat *Apple Development* s'il est présent dans le trousseau) et installée directement dans `/Applications/SuperDock.app`.

## Soutenir le projet

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-bonemaster-FFDD00?style=flat&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/bonemaster)

## Licence

MIT — voir [LICENSE](LICENSE). Merci à [Fernando Gómez Sancha](https://github.com/fgomsan/MultiScreenDock) pour la base MultiScreenDock.

# Leonida Patrol FR

<p align="center">
  <img src=".github/banner-skyline.jpg" alt="Bannière de Leonida Patrol" width="100%">
</p>

Leonida Patrol FR est un mod de patrouille policière pour GTA VI sur PC. Prenez votre service, répondez aux appels du central, contrôlez les conducteurs et poursuivez les suspects. Les contrôles et les interventions font progresser votre carrière et donnent accès à de nouveaux véhicules.

Cette version communautaire est basée sur [Leonida Patrol v1.1.2 de Zockernext](https://github.com/Zockernext/leonida-patrol/tree/v1.1.2). Elle ajoute une interface et des voix radio en français, de nouvelles interventions et des véhicules de patrouille.

## Installer le mod

**Configuration de référence** — GTA VI PC, build `1.0.2.1`, avec VODKA et [VISE `0.6.2`](https://github.com/letilav0/VISE/releases/tag/v0.6.2).

1. Fermez le jeu.
2. Téléchargez `LeonidaPatrolLauncher-1.1.2-FR.3.4.exe` depuis la [release v1.1.2-fr.3.4](https://github.com/Fritix8477/leonida-patrol-fr/releases/tag/v1.1.2-fr.3.4).
3. Lancez l’installateur. Si le jeu n’est pas détecté, choisissez le dossier qui contient `vodka.exe`.
4. Cliquez sur **INSTALL** ou **UPDATE**, puis lancez GTA VI via VODKA.
5. Rejoignez le commissariat de **Key Lento** et prenez votre service. Revenez au même point en service pour ouvrir le vestiaire, qui donne aussi accès au garage.

## Les ajouts de la version FR

- **Textes et voix.** Menus du mod, appels, objectifs, contrôles d’identité et notifications en français. Le central, votre agent et les autres unités utilisent des voix radio synthétisées en français. Les codes radio et les noms de lieux sont conservés.
- **Nouvelles interventions.** Véhicule de fuite, carambolage au carrefour, vol à l’arraché, fusillade entre bandes, embuscade au parking et règlement de comptes.
- **Poursuites et vols à l’étalage.** Le mod cherche un point sur la route pour les véhicules suspects et peut utiliser un conducteur déjà dans la circulation. Le vol à l’étalage se déroule près d’un commerce.
- **Garage.** Variantes de police de la Bravado Buffalo, de la Buffalo Classic et de la Gauntlet. Les véhicules se débloquent selon le grade et le budget.
- **Discipline.** Une sanction pour usage de la force peut entraîner un avertissement et une pénalité sans mettre automatiquement fin au service.

## Commandes Xbox

Les raccourcis et les icônes de manette du mod d’origine sont conservés. Suivez les boutons affichés à l’écran pour les interactions avec les conducteurs et les autres agents.

| Action | Bouton |
| --- | --- |
| Prendre ou quitter le service à un commissariat | `LB` + croix bas |
| Accepter un appel proposé par le central | Croix droite ou `LB` + croix droite |
| Faire ranger un véhicule ou ouvrir le dialogue près du conducteur arrêté | Croix gauche ou `LB` + croix haut |
| Quitter une intervention en cours | `LB` + croix gauche |
| Demander un transport de détenu | `RB` + croix droite |
| Activer ou couper les gyrophares | `RB` + croix haut |
| Activer ou couper la sirène | `RB` + croix bas |
| Donner un ordre en visant | `X` |
| Naviguer dans le vestiaire, valider, revenir | Croix directionnelle, `A`, `B` |
| Changer de modèle au garage, acheter ou ouvrir l’équipement, prendre le véhicule, revenir | `LB` / `RB`, `A`, `X`, `B` |

Les raccourcis clavier sont réglables dans l’onglet **Controls** de l’installateur.

## Tester une mission ou patrouiller à Vice City

- **Rejouer une intervention à la demande.** Prenez votre service et terminez l’intervention en cours. Ouvrez **F4 → Extensions & Custom Menus → Leonida Patrol : Tester une mission**, choisissez un appel, puis fermez le menu F4.
- **Ajouter un commissariat.** Placez-vous devant l’entrée du commissariat voulu à Vice City. Ouvrez **F4 → Extensions & Custom Menus → Leonida Patrol : Lieux → Ajouter un commissariat de police ici** et sélectionnez l’action deux fois pour confirmer. Pour le garage, utilisez **Placer le garage ici** depuis un espace dégagé, en regardant dans la direction où les véhicules doivent apparaître.

## Compatibilité et problèmes connus

- Le jeu remplace certains caractères accentués par des `?`. Les textes du mod concernés utilisent donc des caractères sans accent. L’installateur et certains libellés secondaires restent en anglais.
- La version française a été jouée avec VODKA et VISE `0.6.2`. Les ajouts de la révision `1.1.2-fr.3.4` ont aussi été vérifiés avec le banc de test VISE. Les trois fusillades restent à confirmer en jeu avec une manette physique.
- Si le mod ne se charge pas, ouvrez **SHOW vise.log** dans l’installateur et cherchez `leonida_patrol: loaded`. Pour signaler un problème dans **Issues**, indiquez votre version de VISE, le nom de la mission ou du menu concerné, votre type de manette et les lignes pertinentes du journal.

## Code source

| Emplacement | Contenu |
| --- | --- |
| [`scripts/leonida_patrol.luau`](scripts/leonida_patrol.luau) | Entrée chargée par VISE |
| [`scripts/lib/`](scripts/lib) | Appels, interactions, menus, garage, progression et autres modules Luau |
| [`scripts/leonida_patrol/voice/`](scripts/leonida_patrol/voice) | Voix radio au format Opus |
| [`plugin-src/`](plugin-src) | Sources du plugin natif |
| [`installer/`](installer) | Lanceur Windows et script de compilation |

Pour compiler l’installateur sous Windows, placez l’archive **VISE Runner Bundle** dans `installer/vise-bundle.zip`, puis exécutez cette commande depuis la racine du dépôt avec Windows PowerShell. Le script utilise le compilateur .NET Framework et produit `LeonidaPatrolLauncher.exe` à la racine.

```powershell
.\installer\build-installer.ps1
```

## Crédits et licences

- **Zockernext et les contributeurs de Leonida Patrol** pour le mod d’origine, les visuels et les données de patrouille. Le code distribué sous GPL est couvert par la [licence GPL-3.0](LICENSE). Voir les [crédits du projet d’origine](https://github.com/Zockernext/leonida-patrol/blob/v1.1.2/README.md#credits) pour les sources et licences de ses ressources.
- **Les auteurs de VISE** pour le moteur de scripts, son interface et les portions de `vise-menu` reprises dans le plugin natif. [Projet VISE](https://github.com/letilav0/VISE).
- **Voix françaises** générées avec [Piper](https://github.com/rhasspy/piper), d’après les modèles [SIWIS](https://huggingface.co/rhasspy/piper-voices/tree/main/fr/fr_FR/siwis/medium) pour le central et [UPMC](https://huggingface.co/rhasspy/piper-voices/tree/main/fr/fr_FR/upmc/medium) pour le terrain.

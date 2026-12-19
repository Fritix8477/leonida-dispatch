# Leonida Patrol FR — Mod police GTA VI sur PC en français

<p align="center">
  <img src=".github/banner-skyline.jpg" alt="Bannière de Leonida Patrol" width="100%">
</p>

**Leonida Patrol FR** est un mod police gratuit pour **GTA 6 (GTA VI) sur PC**, développé par **Fritix** à partir de [Leonida Patrol de Zockernext](https://github.com/Zockernext/leonida-patrol). Devenez agent de patrouille dans l'État de Leonida, répondez aux appels radio en français, contrôlez les conducteurs, poursuivez les suspects et rejoignez les unités SWAT du NOOSE.

[![Dernière version du mod](https://img.shields.io/github/v/release/Fritix8477/leonida-patrol-fr?label=Version&color=3675be)](https://github.com/Fritix8477/leonida-patrol-fr/releases/latest)
[![Téléchargements des releases](https://img.shields.io/github/downloads/Fritix8477/leonida-patrol-fr/total?label=T%C3%A9l%C3%A9chargements&color=147b88)](https://github.com/Fritix8477/leonida-patrol-fr/releases)
[![Étoiles GitHub](https://img.shields.io/github/stars/Fritix8477/leonida-patrol-fr?label=%C3%89toiles&color=ba8a32)](https://github.com/Fritix8477/leonida-patrol-fr/stargazers)
[![Licence GPL-3.0](https://img.shields.io/github/license/Fritix8477/leonida-patrol-fr?label=Licence&color=3675be)](LICENSE)

### [⬇ Télécharger Leonida Patrol FR pour Windows (.exe)](https://github.com/Fritix8477/leonida-patrol-fr/releases/latest)

[Site du projet](https://fritix8477.github.io/leonida-patrol-fr/) · [English overview](https://fritix8477.github.io/leonida-patrol-fr/en/) · [Discussions](https://github.com/Fritix8477/leonida-patrol-fr/discussions) · [Signaler un bug](https://github.com/Fritix8477/leonida-patrol-fr/issues/new/choose)

## Fonctionnalités

- **Simulation de police** avec prise de service, missions du central, contrôle routier, arrestations et progression de carrière.
- **Radio et interface en français**, avec les voix du central et des agents, les objectifs et les menus traduits.
- **Patrouille SWAT / NOOSE**, uniformes tactiques, carabine Duke 556, véhicules blindés et missions à haut risque.
- **Poursuites et interventions variées**, dont douze appels supplémentaires avec fusillades, embuscades et alertes armées.
- **Garage de police et armurerie**, catalogue de véhicules, livrées, équipements et accessoires avec aperçu sur sélection.
- **Launcher Windows**, installation, configuration, commandes et recherche de mises à jour.

| | |
| --- | --- |
| **Jeu** | GTA VI sur PC, build `1.0.2.1` |
| **Dépendance** | [VISE](https://github.com/letilav0/VISE) `0.8.0` ou plus récent |
| **Version FR** | [v1.1.6-fr.3.21](https://github.com/Fritix8477/leonida-patrol-fr/releases/tag/v1.1.6-fr.3.21) |
| **Licence du code** | [GPL-3.0](LICENSE) |

## Installation

1. Fermez le jeu et téléchargez le dernier installateur `.exe` depuis la [dernière release](https://github.com/Fritix8477/leonida-patrol-fr/releases/latest).
2. Lancez l’installateur. Si votre dossier n’est pas proposé, sélectionnez celui qui contient l’exécutable de votre runner ou celui où VISE est déjà installé (`vise_core.dll`).
3. Cliquez sur **Installer le mod** ou **Mettre à jour le mod**, puis sur **Lancer le jeu**.

L’installateur reconnaît notamment les exécutables dont le nom commence par `larp`, `vodka`, `minixs`, `jaxe`, `dilih`, `sousa` ou `aura`. Il recherche la dernière version de VISE (0.8.0 ou plus récente), vérifie son empreinte et utilise VISE 0.8.0 hors ligne si nécessaire. Le mod est copié dans `scripts/` et ses trois plugins `leonida_native.asi`, `leonida_rs.asi` et `leonida_fr_swat.asi` dans `plugins/`.

Le lanceur ajuste `vise.ini` pour activer l’interface et sauvegarde le fichier d’origine dans `vise.ini.leonida-backup`. Les onglets **Paramètres** et **Commandes** permettent de régler les options du mod et les raccourcis clavier.

Le nouveau launcher Fritix regroupe l’installation, le lancement, les paramètres, les commandes, les mises à jour et les outils de diagnostic dans une interface repensée. L’onglet **Mises à jour** compare automatiquement la version du lanceur à la dernière release GitHub de Fritix et affiche ses notes de version. Lorsqu’une nouvelle version est disponible, vous pouvez télécharger son installateur depuis cet onglet, puis l’ouvrir une fois le téléchargement vérifié.

<details>
<summary>Aperçu du launcher Windows</summary>

![Interface de Leonida Patrol Launcher FR avec installation, paramètres, commandes et mises à jour](docs/assets/launcher-demo.png)

</details>

<details>
<summary>Installation manuelle</summary>

1. Installez VISE pour votre runner avec `Install-VISE.cmd` du [VISE Runner Bundle](https://github.com/letilav0/VISE/releases).
2. Copiez le contenu du dossier [`scripts/`](scripts) dans le dossier `scripts/` de VISE. Copiez également [`leonida_native.asi`](plugins/leonida_native.asi), [`leonida_rs.asi`](plugins/leonida_rs.asi) et [`leonida_fr_swat.asi`](plugins/leonida_fr_swat.asi) dans `plugins/` pour les fonctionnalités natives, l’armurerie, la radio, les renforts et les accessoires SWAT.
3. Dans la section `[vise]` de `vise.ini`, activez `enable_overlay = true` et utilisez au moins `max_source_bytes = 262144` et `tick_hz = 144`.
4. Lancez le jeu. La ligne `leonida_patrol: loaded` dans `vise.log` confirme le chargement du mod.

</details>

## Premiers pas en patrouille

1. **Prenez votre service.** Rejoignez le commissariat de **Key Lento**, utilisez l’invite de prise de service et sélectionnez la patrouille classique ou le service SWAT.
2. **Passez au vestiaire et au garage.** Le vestiaire donne accès à l’équipement, aux soins et au **Garage de police**. Choisissez un véhicule de patrouille et équipez-le selon votre budget et votre grade.
3. **Répondez au central.** Acceptez une intervention et suivez le repère sur la carte. Vous pouvez aussi faire ranger de votre propre initiative le véhicule devant vous.
4. **Faites le contrôle.** À la fenêtre du conducteur, demandez son permis, vérifiez sa plaque ou faites un alcootest. Selon le résultat, vous pouvez le laisser repartir, le verbaliser ou l’arrêter.
5. **Terminez l’intervention.** Emmenez un suspect arrêté au commissariat ou demandez un transport. Les interventions et les contrôles justifiés font progresser votre carrière.

Pour ajouter un poste à Vice City ou ailleurs, placez-vous devant l’entrée et ouvrez **F4 → Extensions & Custom Menus → Leonida Patrol : Lieux**. Sélectionnez **Ajouter un commissariat de police ici** ou **Ajouter le service du sherif ici** deux fois de suite pour confirmer. Pour le garage, utilisez **Placer le garage ici** depuis un espace dégagé, face à la direction dans laquelle les véhicules doivent apparaître.

## Commandes

Les raccourcis clavier ci-dessous sont ceux par défaut. Vous pouvez les modifier dans l’onglet **Commandes** de l’installateur.

| Action | Manette | Clavier |
| --- | --- | --- |
| Prendre ou quitter le service à un commissariat | `LB` + croix bas | `Alt` + `P` |
| Accepter un appel | Croix droite ou `LB` + croix droite | `Alt` + `Y` |
| Faire ranger un véhicule ou parler au conducteur arrêté à proximité | Croix gauche ou `LB` + croix haut | `Alt` + `R` |
| Demander des renforts | `LB` + croix bas en patrouille, hors du commissariat ou en véhicule | `Alt` + `B` |
| Quitter une intervention en cours | `LB` + croix gauche | `Alt` + `X` |
| Demander un transport de détenu | `RB` + croix droite | `Alt` + `T` |
| Activer ou couper les gyrophares | `RB` + croix haut | `Q` |
| Activer ou couper la sirène | `RB` + croix bas | `G` |
| Donner un ordre en visant | `X` | `Alt` + `G` |

Au vestiaire, utilisez la croix directionnelle pour naviguer, `A` pour valider et `B` pour revenir. Le garage ouvre un catalogue de 17 modèles terrestres de police issus de VISE, complété par les véhicules de patrouille découverts en jeu. Les catégories et les livrées sont disponibles sans chargement préalable.

- `LB` / `RB` ou gauche / droite sur la croix directionnelle changent de catégorie.
- Haut / bas permet de sélectionner un modèle et `X` de choisir sa livrée.
- `A` affiche le véhicule sélectionné. Une seconde validation permet de l'acheter, de l'équiper ou de le récupérer selon le modèle. Pour une voiture déjà achetée, `X` permet de la récupérer directement.
- `B` revient du véhicule au catalogue, puis ferme le garage.

## Service SWAT

À la prise de service, choisissez **Patrouille SWAT** pour équiper la tenue NOOSE et recevoir uniquement des interventions à haut risque. Cette restriction s’applique également aux missions sélectionnées depuis F4.

- Le Duke 556 tactique et le pistolet de service sont distribués gratuitement au début du service SWAT. La carte **Kit SWAT NOOSE** est sélectionnée à l'ouverture de l'armurerie SWAT, et `A` permet de récupérer l'équipement. Le plugin monte les accessoires disponibles et vérifie leur présence dans l'inventaire.
- Le garage fournit le Brute Police Riot, le Hauners Brigade Police et le Hauners APC Police lors du service SWAT. Les livrées sont choisies dans le catalogue et mémorisées.

- Le magasin d'uniformes SWAT permet de choisir une tenue NOOSE lourde ou légère et de la rééquiper. Les achats de protection, de soins et de munitions évitent de recharger l'apparence du personnage.

## Nouveautés de la base 1.1.6

- Plugin natif supplémentaire pour les renforts, la circulation, la téléportation, les voix radio, le vestiaire et les pièces de véhicules.
- Renforts plus réactifs, meilleur placement sur route et départ des unités de poursuite après arrestation.
- Interactions et menottes améliorées, gyrophares conservés à la sortie du véhicule.
- Chargement accéléré du garage et réduction des ralentissements lors des contrôles.
- Les mesures de performances sont accessibles dans vise.log.

## Correctifs 1.1.4 et 1.1.5

- Capital de départ de 750 $ pour les nouvelles carrières.
- Correction des blocages du HUD et des interactions après une demande de transport, de dépannage ou d’ambulance.
- Arrêt des tentatives de création des menottes quand le jeu refuse l’objet, pour éviter les ralentissements répétés après une arrestation.
- Conservation de la sélection du menu de contrôle après une action.
- Journal de performances détaillé disponible dans les paramètres du lanceur pour les sessions de diagnostic.

## Nouveautés de la base 1.1.3

- Armurerie illustrée, achat permanent des armes, choix de l'équipement de service et modification des accessoires.
- Vestiaire avec choix de l'uniforme et de ses pièces, protection et objets de soin, nouvelles icônes de carte.
- Renforts multiples pour les poursuites, unités proches mobilisables et transport de détenus. Maintenez la croix directionnelle vers le haut ou utilisez `LB` + bas pour ouvrir le menu de renforts.
- Personnalités de conducteurs, poursuites à pied et en véhicule plus variées, trois formulations des appels du central et voix françaises distinctes pour Jason et Lucia.
- Les fusillades peuvent comporter une seconde vague de suspects armés. Après le combat, suivez le repère GPS et utilisez la croix gauche (ou `Alt` + `R`) pour saisir les armes et, selon la scène, vérifier le périmètre. Une intervention réussie rapporte 130 XP.

## Nouveautés de l’édition FR

- **Traduction et doublage radio.** Menus, objectifs, contrôles d’identité, notifications et échanges radio en français. Le central, votre agent et les autres unités ont des voix synthétisées en français. Vous entendrez toujours les codes radio et les noms de lieux du mod.
- **Douze interventions supplémentaires.** Véhicule de fuite, carambolage, vol à l’arraché, fusillade entre bandes, embuscade au parking, règlement de comptes, échange de tirs à la station-service, tirs devant un commerce, affrontement près d’un atelier, coups de feu à la sortie d’un bar, alerte armée à la banque et fusillade dans le quartier.
- **Missions à la demande.** Une fois en service et libre de toute intervention, ouvrez **F4 → Extensions & Custom Menus → Leonida Patrol : Tester une mission**. Choisissez un appel puis fermez le menu.
- **Nouveaux véhicules de patrouille.** Versions police des Bravado Buffalo, Buffalo Classic et Gauntlet.
- **Placement des suspects.** Recherche de points sur la route pour les véhicules et vérification du niveau de la rue pour les piétons. Les suspects sont préparés progressivement à l’approche du secteur.
- **Interventions armées.** Équipement et armes variés, engagement des suspects à l’arrivée de l’agent et prise en compte des suspects gravement blessés pour la fin de la mission.
- **Garage et renforts.** Chargement progressif des véhicules, réutilisation des aperçus et apparition des renforts avec leur conducteur.
- **Discipline.** Une sanction pour usage de la force peut entraîner un avertissement et une pénalité sans mettre automatiquement fin au service. Le menu F4 permet de lever une suspension.

## Problèmes connus

- Le jeu remplace certains caractères accentués par des `?`. Les textes du mod concernés s’affichent sans accents. Certains libellés secondaires en jeu restent en anglais.
- Le rendu des véhicules, des armes et les commandes avec une manette physique restent à vérifier en jeu.
- En cas de problème, ouvrez **Ouvrir vise.log** dans l’installateur. Si vous ouvrez un ticket, indiquez votre runner, votre version de VISE, la mission ou l’action concernée et les lignes pertinentes du journal. [Signaler un problème](https://github.com/Fritix8477/leonida-patrol-fr/issues).

## Communauté

Aidez Leonida Patrol FR à évoluer en partageant vos retours de jeu, vos idées de missions et vos suggestions pour la simulation de police. Vous pouvez nous retrouver dans les [discussions GitHub](https://github.com/Fritix8477/leonida-patrol-fr/discussions), [signaler un problème](https://github.com/Fritix8477/leonida-patrol-fr/issues/new/choose), contribuer au [code](CONTRIBUTING.md) ou soutenir le projet avec une étoile sur GitHub.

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

- **Zockernext et les contributeurs de Leonida Patrol** pour le mod d’origine, les visuels et les données de patrouille. [README et crédits du projet d’origine](https://github.com/Zockernext/leonida-patrol/blob/v1.1.6/README.md#credits).
- **Les auteurs de VISE** pour le moteur de scripts, son interface et les portions de `vise-menu` reprises dans le plugin natif. [Projet VISE](https://github.com/letilav0/VISE).
- **Kerosene et GTA VI Explorer** pour leurs catalogues de véhicules et de livrées. [Kerosene](https://github.com/ACDevkit/Kerosene), [GTA VI Explorer](https://six.mics.dev/vehicle-mods).
- **Kerosene (ACDevkit et Maxello1)** pour la documentation des accessoires et l'ajout d'objets à l'inventaire. Les licences MIT de Kerosene et VISE figurent dans [les mentions de tiers](scripts/leonida_patrol/third_party_notices.txt).
- **Voix françaises** générées avec Piper, d’après les modèles SIWIS pour le central et UPMC pour le terrain. [Piper](https://github.com/rhasspy/piper), [SIWIS](https://huggingface.co/rhasspy/piper-voices/tree/main/fr/fr_FR/siwis/medium), [UPMC](https://huggingface.co/rhasspy/piper-voices/tree/main/fr/fr_FR/upmc/medium).

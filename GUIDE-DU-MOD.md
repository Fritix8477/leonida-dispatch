# Comprendre le mod

Ce guide indique où se trouve chaque partie de Leonida Dispatch et quel fichier ouvrir pour changer quelque chose.

## Les dossiers du projet

| Dossier | Ce qu'il contient |
| --- | --- |
| `scripts/` | Le mod lui-même : c'est ce qui est copié dans le jeu |
| `plugins/` | Les quatre plugins `.asi` prêts à l'emploi, copiés aussi dans le jeu |
| `plugins-source/` | Le code des plugins. Chaque dossier porte le nom du plugin qu'il produit |
| `locales/` | Les textes du mod et du launcher, une langue par fichier |
| `installer/` | Le launcher Windows |
| `docs/` | Le site internet |
| `tests/` | Les tests automatiques, lancés hors du jeu |
| `tools/` | Les outils : contrôle complet, traductions, voix, compilation des plugins |
| `build/` | Fichiers fabriqués sur le PC, absents de GitHub |

## Dans `scripts/`

| Emplacement | Rôle |
| --- | --- |
| `leonida_dispatch.luau` | Le chef d'orchestre. VISE lance ce fichier, qui charge tous les autres |
| `lib/leonida_dispatch/` | Tous les systèmes du mod, rangés par thème (détail plus bas) |
| `leonida_dispatch/` | Les voix, les images et les icônes |

## Les systèmes, thème par thème

Tous ces dossiers sont dans `scripts/lib/leonida_dispatch/`.

### `commandes/` : manette et clavier

| Fichier | Rôle |
| --- | --- |
| `controls` | Raccourcis clavier par défaut et personnalisés |
| `device` | Détecte si vous jouez à la manette ou au clavier, pour afficher les bons boutons |
| `partage` | Rend au jeu ses touches (voiture, coffre) quand le mod n'en a pas besoin |

### `radio/` : la radio et les voix

| Fichier | Rôle |
| --- | --- |
| `radio` | Le menu de la radio et ses actions |
| `central` | Services du central : fichier des plaques, avis de recherche, consignes, détresse, GPS |
| `voice` | Lecture des voix du central, du personnage et des unités |
| `voice_packs` | Durée de chaque voix (fichier généré) |

### `affichage/` : tout ce qui s'affiche

| Fichier | Rôle |
| --- | --- |
| `hud` | Messages du central, boutons et affichage de secours |
| `hud_unit` | Le HUD de patrouille, en haut à droite |
| `notifications` | Le dessin des notifications (lame, icône, couleur selon le message) |
| `hud_atlas` | Position des dessins et des lettres du HUD (fichier généré) |
| `menu` | Menu F4 |
| `screens` | Grands panneaux : vestiaire, armurerie, rapport de service |
| `stop_page` | Page du contrôle routier et fiche du conducteur |
| `markers` | Repères des commissariats, des suspects et des appels |
| `reperes` | Montre un poste ou un garage sur la mini-carte à moins de 500 m, et tous sur la grande carte |
| `intro` | Petites missions d'apprentissage des nouveaux joueurs |
| `ownui` | Lien avec le plugin qui dessine les menus |

### `missions/` : les appels du central

| Fichier | Rôle |
| --- | --- |
| `calls` | La liste des 39 types d'appels : titre, texte, fréquence, danger |
| `dispatch_rotation` | Choix du prochain appel, pour éviter les répétitions |
| `places` | Les lieux : commerces, banques, bars, stations-service |
| `shootout` | Missions à plusieurs suspects armés |
| `scene` | Accidents, dépanneuse et ambulance |
| `radar` | Radar de patrouille et événements au hasard sur la route |

### `rue/` : les appels ouverts et la vie de la rue

| Fichier | Rôle |
| --- | --- |
| `incidents` | Les 25 interventions avec du monde sur place : le fichier à ouvrir pour en ajouter ou en régler une |
| `incident`, `stage`, `life` | Installent une scène, choisissent son déroulement et font vivre les gens |
| `board` | Le tableau : jusqu'à quatre appels ouverts, priorité, autres patrouilles, aggravation |
| `dispatch` | Un appel, de la proposition à l'arrivée sur place |
| `world` | Ce qui arrive en patrouille sans appel, et à quel rythme |
| `happenings`, `trafficevents`, `copscenes`, `attackers` | Les événements eux-mêmes : passants, conducteurs, collègues, agresseurs |
| `brain` | Relie les suspects à leur « cerveau » (plugin Rust) : mensonge, fuite, reddition |
| `runner`, `carshots`, `mates`, `evidence` | Fuite à pied, tirs depuis une voiture, passagers, armes et preuves |
| `people`, `ask`, `dialog`, `parked` | Parler aux gens, questions selon la situation, voitures garées |
| `medic` | Soins de l'ambulance |
| `create`, `spot`, `zones`, `guard`, `core` | Création des voitures et des gens, places libres, police de chaque secteur, protection contre les erreurs |
| `liens` | Le lien entre ce dossier et le reste du mod |

### `controles/` : parler, contrôler, arrêter

| Fichier | Rôle |
| --- | --- |
| `talk` | Caractère et réponses des citoyens |
| `checks` | Identité, plaque, questions, alcootest, fouille |
| `bord_de_route` | Où un conducteur contrôlé se gare : bord réel de la route, puis accotement libre |
| `interactions` | Déplacer ou libérer une personne, fouiller un véhicule, le faire remorquer |
| `command` | Viser quelqu'un et lui donner des ordres |

### `suspects/` : leur comportement

| Fichier | Rôle |
| --- | --- |
| `suspect` | Création du suspect d'un appel |
| `pool` | Véhicules et personnages possibles pour les suspects |
| `traffic` | Recherche d'un suspect dans la circulation et fiche du conducteur |
| `types` | Façons de fuir et de se rendre en voiture |
| `foot` | Appels à pied et fuites à pied |
| `mind` | Stress et signes avant une fuite |
| `armed` | Conducteurs armés ou violents après un contrôle |
| `imprevus` | Événements au hasard : nouvelle fuite, tirs, bagarre, délit de fuite |

### `renforts/` : les autres unités

| Fichier | Rôle |
| --- | --- |
| `backup` | Arrivée, conduite et départ des renforts |
| `backup_crew` | Voitures, livrées et uniformes des renforts, équipage SWAT |
| `backupmenu` | Menu rapide des renforts |
| `parked_support` | Unités et blindés garés sur les scènes |
| `roadblock` | Barrages et herses |
| `air_support` | Hélicoptère |
| `partner` | Coéquipier |
| `group` | Fait suivre un agent à pied ou en voiture |

### `militaire/` : le service militaire

Un service à part, avec sa propre boucle : une erreur ici n'arrête pas la police.

| Fichier | Rôle |
| --- | --- |
| `catalogue` | Base, points de service et de garage, appareils, grades, lieux et liste des 18 missions : le premier fichier à ouvrir pour régler quelque chose |
| `service` | Prise et fin de service, hangar, ailier, propositions, touches, pages de la radio, HUD |
| `missions` | Déroulement de chaque mission |
| `dialogues` | Négociations par radio : caractères des pirates, réponses, score |
| `acteurs` | Création, vol et nettoyage des avions, bateaux et véhicules |
| `armement` | Cadre sur la cible, détection des tirs du jeu qui portent, leurres, missiles adverses |
| `affichage` | Repères de cibles, instruments, panneau de réponses |

### `garage/` : les véhicules

| Fichier | Rôle |
| --- | --- |
| `showroom` | Le garage : liste, prix, aperçu, achat |
| `shop` | L'écran de personnalisation d'un véhicule |
| `perso` | Ce qui se change sur chaque voiture : rampes, projecteurs, pare-chocs, livrées |
| `shopdata` | Couleurs et pièces proposées |
| `kits` | Équipement police de deux voitures |
| `vehicle_names` | Noms des véhicules |

### `gyrophares/` : feux et circulation

| Fichier | Rôle |
| --- | --- |
| `lights` | Gyrophares et sirène |
| `yield` | La circulation s'écarte devant vous |

### `carriere/` : votre personnage

| Fichier | Rôle |
| --- | --- |
| `career` | Réputation, tribunal et rapport de service |
| `uniform` | Tenues de service et relation avec la police |
| `locker` | Vestiaire : armes, protections, soins, réparation |
| `modify` | Accessoires des armes |
| `officer` | Jouer un agent du commissariat (expérimental) |

### `langues/` : les traductions

| Fichier | Rôle |
| --- | --- |
| `locale` | Traduit les textes au moment de les afficher |
| `locale_font` | Affiche les accents, le chinois, le cyrillique et le turc |
| `languages`, `lang_fr`, `lang_en`, `lang_es`, `lang_de`, `lang_zh_cn`, `lang_ru`, `lang_uk`, `lang_tr`, `locale_glyphs` | Fichiers générés : **ne pas les modifier à la main** |

### `technique/` : la mécanique interne

| Fichier | Rôle |
| --- | --- |
| `native` | Lien avec les plugins : armes, tenues et livrées |
| `resume` | Reprend l'intervention en cours si le script est rechargé |
| `store` | Enregistre la carrière et les réglages petit à petit, sans figer le jeu |
| `spawn` | Empêche les animaux d'apparaître pendant le service |
| `teleport` | Positions enregistrées et téléportation |
| `measure` | Mesure des ralentissements, notée dans `vise.log` |

## Je veux changer…

| Quoi | Où |
| --- | --- |
| La fréquence ou le texte d'un appel | `missions/calls.luau` et `rue/incidents.luau` : `weight` règle la fréquence |
| Les voitures et uniformes des renforts | `renforts/backup_crew.luau` : `C.BACKUP_FLEET` |
| Le prix ou l'expérience demandée pour une voiture | `garage/showroom.luau` |
| Le prix du gilet, des soins ou des munitions | `carriere/locker.luau` |
| Les grades | `scripts/leonida_dispatch.luau` : `C.RANKS` |
| Les raccourcis clavier par défaut | `commandes/controls.luau` : `C.KEYBIND_DEFAULTS` |
| Un texte ou une traduction | `locales/*.json`, puis `python tools/build-locales.py` |
| Le dessin ou les lettres du HUD | `tools/build-hud.mjs`, puis `node tools/build-hud.mjs` |
| L'extérieur de la radio | `tools/build-radio.py` (Blender) ; l'écran est dans `radio/radio.luau` : `render` |
| L'apparence du vestiaire | `affichage/screens.luau` : `list_paint` ; images : `tools/build-vestiaire.py` |
| Les consignes de patrouille et leurs primes | `radio/central.luau` : `ORDERS` |
| L'apparence du launcher | `installer/Installer.cs` |

Après un changement, lancez `.\tools\verifier.ps1` : il contrôle tout le mod en moins d'une minute.

## Le nom `leonida_dispatch`

Le script, son dossier, ses modules et la sauvegarde (`scripts/.data/leonida_dispatch.json`) portent le même nom, et deux plugins lisent cette sauvegarde. Si vous changez ce nom, changez-le partout : dans `scripts/`, dans `plugins-source/leonida_fr_swat/src/main.cpp`, dans `plugins-source/leonida_native/src/` et dans `installer/`.

Jusqu'à la FR.3.36, tout s'appelait `leonida_patrol`. Le launcher renomme la sauvegarde d'un joueur pendant la mise à jour et garde une copie de l'originale à côté.

## Origine

Leonida Dispatch est une version modifiée de Leonida Patrol, de Zockernext et ses contributeurs, sous licence [GPL-3.0](LICENSE). Jusqu'à la FR.3.36, les modules étaient tous dans `scripts/lib/` et s'appelaient `leonida_patrol_<nom>.luau`. Ils ont gardé leur `<nom>`, ce qui permet de les comparer avec le projet d'origine. Voir les [crédits](https://fritix8477.github.io/leonida-dispatch/credits/).

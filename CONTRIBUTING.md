# Contribuer à Leonida Patrol FR

Les retours de joueurs, les idées de missions et les contributions au code sont les bienvenus. Leonida Patrol FR est maintenu par Fritix. Les contributions et ressources utilisées sont présentées sur la [page des crédits](https://fritix8477.github.io/leonida-patrol-fr/credits/).

## Participer à la communauté

- [Discussions](https://github.com/Fritix8477/leonida-patrol-fr/discussions) pour les questions, échanges entre joueurs et idées générales.
- [Issues](https://github.com/Fritix8477/leonida-patrol-fr/issues) pour signaler un bug reproductible ou proposer une amélioration précise.
- [Releases](https://github.com/Fritix8477/leonida-patrol-fr/releases/latest) pour télécharger la dernière version.

## Signaler un problème

Indiquez les versions de Leonida Patrol FR et de VISE, le runner utilisé, le mode de service, les commandes utilisées et les étapes pour reproduire le problème. Le fichier `vise.log`, accessible depuis le launcher, permet d'ajouter les messages utiles au diagnostic. Retirez les informations personnelles et les chemins privés de vos extraits.

## Contribuer au code

1. Créez un fork et une branche de travail.
2. Présentez les changements et le comportement attendu dans votre pull request.
3. Vérifiez le chargement du mod et les fonctionnalités concernées au clavier et à la manette lorsque vous avez accès au jeu.

Les scripts sont écrits en Luau et les plugins comportent du code natif. Préservez les identifiants de commandes, les variables dynamiques des traductions et les licences des composants repris du projet d'origine.

## Installation manuelle

1. Installez VISE pour votre runner avec `Install-VISE.cmd` du [VISE Runner Bundle](https://github.com/letilav0/VISE/releases).
2. Copiez le contenu du dossier [scripts/](scripts) dans le dossier `scripts/` de VISE. Copiez également [leonida_native.asi](plugins/leonida_native.asi), [leonida_rs.asi](plugins/leonida_rs.asi) et [leonida_fr_swat.asi](plugins/leonida_fr_swat.asi) dans `plugins/`.
3. Dans la section `[vise]` de `vise.ini`, activez `enable_overlay = true` et utilisez au moins `max_source_bytes = 262144` et `tick_hz = 144`.
4. Lancez le jeu. La ligne `leonida_patrol: loaded` dans `vise.log` confirme le chargement du mod.

## Code source

| Emplacement | Contenu |
| --- | --- |
| [scripts/leonida_patrol.luau](scripts/leonida_patrol.luau) | Entrée chargée par VISE |
| [scripts/lib/](scripts/lib) | Appels, interactions, menus, garage, progression et autres modules Luau |
| [scripts/leonida_patrol/voice/](scripts/leonida_patrol/voice) | Voix radio au format Opus |
| [plugin-src/](plugin-src) | Sources du plugin natif |
| [installer/](installer) | Lanceur Windows et script de compilation |

Pour compiler l'installateur sous Windows, placez l'archive VISE Runner Bundle dans `installer/vise-bundle.zip`, puis exécutez la commande suivante depuis la racine du dépôt avec Windows PowerShell. Le script utilise le compilateur .NET Framework et produit `LeonidaPatrolLauncher.exe` à la racine.

```powershell
.\installer\build-installer.ps1
```

Le code est sous licence [GPL-3.0](LICENSE).

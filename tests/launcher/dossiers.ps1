# Which folder the launcher installs into, for the layouts players really have. Run: powershell -File tests\launcher\dossiers.ps1
$ErrorActionPreference = "Stop"
$source = Get-Content (Join-Path $PSScriptRoot "..\..\installer\GameFolder.cs") -Raw -Encoding UTF8
$source = $source.Replace("static class GameFolder", "public static class GameFolder") + "`npublic static class LauncherLocale { public static string T(string s) { return s; } }"
Add-Type -TypeDefinition $source -ReferencedAssemblies System.Core
$base = Join-Path ([IO.Path]::GetTempPath()) ("ld-dossiers-" + [Guid]::NewGuid().ToString("N"))
$script:bad = 0
function Tree([string]$name, [string[]]$files) {
    foreach ($f in $files) { $p = Join-Path $base "$name\$f"; New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; [IO.File]::WriteAllText($p, "") }
}
function Is($what, $got, $want) {
    if ("$got" -ne "$want") { $script:bad++; "ECHEC  $what : '$got' au lieu de '$want'" } else { "ok     $what" }
}
function At($rel) { Join-Path $base $rel }
function Resolves($what, $picked, $want) { Is $what ([GameFolder]::Resolve((At $picked))) (At $want) }
try {
    Tree "larp08" "larp-launcher.exe", "bin\larp.exe"
    Resolves "LARP 0.8, racine choisie" "larp08" "larp08\bin"
    Resolves "LARP 0.8, bin choisi" "larp08\bin" "larp08\bin"
    Resolves "LARP 0.8, larp-launcher.exe choisi" "larp08\larp-launcher.exe" "larp08\bin"
    Is "LARP 0.8, jeu lance par son launcher" ([GameFolder]::Starter((At "larp08\bin"))) (At "larp08\larp-launcher.exe")
    Tree "larp09" "larp-launcher.exe", "larp.exe", "bin\fsr\x.dll"
    Resolves "LARP 0.9, racine choisie" "larp09" "larp09"
    Resolves "LARP 0.9, bin choisi par erreur" "larp09\bin" "larp09"
    Tree "maj" "larp-launcher.exe", "larp.exe", "bin\larp.exe", "bin\vise_core.dll"
    Resolves "LARP 0.8 mis a jour en 0.9, ancien bin" "maj\bin" "maj"
    Tree "neuf" "larp-launcher.exe", "bin\fsr\x.dll"
    Resolves "LARP 0.9 pas prepare" "neuf" "neuf"
    Is "LARP pas prepare : aucun runner" ([GameFolder]::Runtime((At "neuf"))) ""
    Is "LARP pas prepare : message" ([GameFolder]::Problem((At "neuf")) -like "*Prepare to Play*") $true
    Tree "vodka" "vodka.exe", "vodka-launcher.exe", "Uninstall.exe"
    Resolves "VODKA" "vodka" "vodka"
    Is "VODKA, jeu lance par son launcher" ([GameFolder]::Starter((At "vodka"))) (At "vodka\vodka-launcher.exe")
    Is "VODKA, executable du jeu" ([GameFolder]::Runtime((At "vodka"))) (At "vodka\vodka.exe")
    Tree "zip" "LarpMoreBetter-0.8.1\larp-launcher.exe", "LarpMoreBetter-0.8.1\bin\larp.exe"
    Resolves "dossier du zip, un cran trop haut" "zip" "zip\LarpMoreBetter-0.8.1\bin"
    Tree "deux" "a\vodka.exe", "b\larp.exe"
    Resolves "deux jeux dedans : aucun choix au hasard" "deux" "deux"
    Tree "city" "launch.ps1", "bin\larp-city.exe"
    Resolves "LarpCity" "city" "city\bin"
    Is "LarpCity, launch.ps1 retrouve" ([GameFolder]::LaunchScript((At "city\bin"))) (At "city\launch.ps1")
    Tree "autre" "tequila.exe"
    Is "runner moins courant accepte" ([GameFolder]::Runtime((At "autre"))) (At "autre\tequila.exe")
    Is "runner moins courant ignore par la recherche des disques" ([GameFolder]::Runtime((At "autre"), $true)) ""
    Tree "jeu" "game_scarlett_master.exe", "common.rpf"
    Is "fichiers du jeu : message" ([GameFolder]::Problem((At "jeu")) -like "C'est le dossier du jeu GTA VI*") $true
    Tree "gta" "GTA VI\game_scarlett_master.exe", "GTA VI\common.rpf"
    Is "dossier au-dessus du jeu : message" ([GameFolder]::Problem((At "gta")) -like "C'est le dossier du jeu GTA VI*") $true
    Tree "vise" "vise_core.dll", "inconnu.exe"
    Resolves "VISE deja la, runner inconnu" "vise" "vise"
    Is "VISE sans son chargeur : pas pris pour ViceHook" ([GameFolder]::ViseReplaced((At "vise"))) $false
    Is "chargeur absent : pas pret" ([GameFolder]::ViseReady((At "vise"))) $false
    Is "chargeur absent : message" ([GameFolder]::ViseProblem((At "vise")) -like "Il manque xinput1_4.dll*") $true
    Tree "coroq" "Coroq.exe", "vise_core.dll", "vise_kelvaroq_hook.dll"
    Is "Coroq : VISE sans xinput1_4.dll est complet" ([GameFolder]::ViseReady((At "coroq"))) $true
    Is "Coroq : aucun probleme signale" ([GameFolder]::ViseProblem((At "coroq"))) ""
    Tree "coupe" "vise_core.dll", "xinput1_4.dll.off"
    Is "VISE desactive par le joueur : message" ([GameFolder]::ViseProblem((At "coupe")) -like "VISE est *vise-luau.asi*ici.") $true
    Is "sans ViceMenu" ([GameFolder]::HasViceMenu((At "vise"))) $false
    Tree "menu" "larp-launcher.exe", "bin\larp.exe", "mods\ViceMenu.asi"
    Is "ViceMenu a cote de LARP" ([GameFolder]::HasViceMenu((At "menu\bin"))) $true
    [IO.File]::WriteAllText((At "vise\xinput1_4.dll"), "chargeur de ViceHook")
    Is "VISE remplace par ViceHook" ([GameFolder]::ViseReplaced((At "vise"))) $true
    [IO.File]::WriteAllText((At "vise\xinput1_4.dll"), "MZ vise_xinput_get_raw_state")
    Tree "vise" "plugins\.disabled\vise-luau.asi", "plugins\vise-menu.asi", "plugins\vise-vfs.asi", "plugins\.disabled\vise-vfs.asi", "plugins\.disabled\vise-mnk.asi"
    Is "moteur de scripts eteint : pas pret" ([GameFolder]::ViseReady((At "vise"))) $false
    Is "moteur de scripts eteint : message" ([GameFolder]::ViseProblem((At "vise")) -like "VISE est *vise-luau.asi*ici.") $true
    Is "rallume seulement ce qu'il faut" ([GameFolder]::Wake((At "vise")) -join ",") "vise-luau.asi"
    Is "VISE en place" ([GameFolder]::ViseReady((At "vise"))) $true
    Is "copie en double mise de cote" ((Test-Path (At "vise\plugins\.disabled\vise-vfs.asi")), (Test-Path (At "vise\plugins\.disabled\vise-vfs.asi.bak"))) "False True"
    Is "plugin eteint par le joueur : laisse" (Test-Path (At "vise\plugins\.disabled\vise-mnk.asi")) $true
    [GameFolder]::Wake((At "coupe")) | Out-Null
    Is "chargeur d'un autre mod : jamais rallume" (Test-Path (At "coupe\xinput1_4.dll.off")) $true
    Tree "darner" "darner.exe", "native\darner.exe", "xinput1_4.dll", "vise_core.dll"
    Resolves "Darner, VISE a la racine" "darner" "darner"
    Tree "darner" "native\xinput1_4.dll", "native\vise_core.dll"
    Resolves "Darner, VISE aux deux endroits : le jeu lit native" "darner" "darner\native"
    Resolves "Darner, native choisi" "darner\native" "darner\native"
    Is "Darner, jeu lance par l'exe de la racine" ([GameFolder]::Starter((At "darner\native"))) (At "darner\darner.exe")
    Tree "amer" "a\darner.exe", "b\target\release\foxhound.exe", "c\lisezmoi.txt"
    $json = '{ "Lang": "fr", "RunnerInstallFolders": { "darner": "' + (At "amer\a").Replace("\", "\\") + '", "fox": "' + (At "amer\b").Replace("\", "\\") + '\\", "vide": "' + (At "amer\c").Replace("\", "\\") + '" }, "Autre": "x" }'
    [IO.File]::WriteAllText((At "amer\config.json"), $json)
    Is "Americas Launcher : ses runners sont trouves" ([GameFolder]::Americas((At "amer\config.json")) -join "|") ((At "amer\a") + "|" + (At "amer\b\target\release"))
    Is "Americas Launcher absent" ([GameFolder]::Americas((At "amer\rien.json"))).Count 0
    Tree "Suspect" "versions\v3.1.0\suspect-classic.exe", "versions\v2.4.0\victory-suspect.exe", "native\suspect-native.exe", "native\native\suspect-native-maker.exe", "native\native\suspect-native.exe"
    foreach ($m in @("versions\v3.1.0", "suspect-classic"), @("versions\v2.4.0", "victory-suspect"), @("native", "suspect-native"), @("native\native", "suspect-native")) {
        $d = "Suspect\" + $m[0]
        Resolves "Suspect, $($m[0]) choisi" $d $d
        Is "Suspect, $($m[0]) : trouve par la recherche" ([GameFolder]::Runtime((At $d), $true)) (At "$d\$($m[1]).exe")
        Is "Suspect, $($m[0]) : jamais ouvert sans son launcher" ([GameFolder]::Starter((At $d))) ""
    }
    Tree "slauncher" "Suspect-Launcher.exe"
    Is "Suspect-Launcher.exe seul : pas un build" ([GameFolder]::Runtime((At "slauncher"))) ""
    Tree "vide" "notes.txt"
    Is "dossier vide : message" ([GameFolder]::Problem((At "vide")) -like "Aucun build ici*") $true
    Is "dossier absent" ([GameFolder]::Problem((At "rien"))) "Ce dossier n'existe pas."
    Is "guillemets et chemin vide" ([GameFolder]::Resolve('  ""  ')) ""
    Is "caracteres interdits" ([GameFolder]::Resolve('C:\a|b<>')) 'C:\a|b<>'
}
finally { if (Test-Path $base) { Remove-Item -LiteralPath $base -Recurse -Force } }
if ($script:bad) { "$script:bad echec(s)"; exit 1 }
"tous les dossiers sont bien reconnus"

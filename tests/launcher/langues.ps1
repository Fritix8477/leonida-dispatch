# La fenetre des langues : textes et voix separes, demandee de nouveau apres une mise a jour, carriere intacte.
# Utilise LeonidaDispatchLauncher.exe deja compile et une configuration temporaire.
#   powershell -STA -ExecutionPolicy Bypass -File tests\launcher\langues.ps1
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$exe = Join-Path (Split-Path (Split-Path $PSScriptRoot)) "LeonidaDispatchLauncher.exe"
$asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))
$any = [Reflection.BindingFlags]"Public,NonPublic,Static,Instance"
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("ld-langues-" + [Guid]::NewGuid().ToString("N"))
[string]$data = Join-Path $tmp "jeu\scripts\.data\leonida_dispatch.json"
[void](New-Item -ItemType Directory -Force (Split-Path $data))
$config = $asm.GetType("LauncherConfig"); $prefs = $asm.GetType("GamePreferences"); $setup = $asm.GetType("SetupForm"); $locale = $asm.GetType("LauncherLocale")
$config.GetField("WritePath", $any).SetValue($null, (Join-Path $tmp "config.txt"))
$config.GetField("Former", $any).SetValue($null, (Join-Path $tmp "absent.txt"))
if ($config.GetField("WritePath", $any).GetValue($null) -notlike "$tmp*") { throw "configuration temporaire refusee" }
function Get-Choice([string]$key) { $config.GetMethod("Get", $any).Invoke($null, @($key, "")) }
function Set-Choice([string]$key, [string]$value) { [void]$config.GetMethod("Set", $any).Invoke($null, @($key, $value)) }
function Assert-Equal($got, $want, [string]$what) { if ($got -ne $want) { throw "$what : attendu '$want', recu '$got'" }; "ok     $what" }
function New-Setup { [Activator]::CreateInstance($setup, $true) }
function Get-Value($form, [string]$name) { $setup.GetField($name, $any).GetValue($form) }
function Invoke-Click($form, [string]$row, [int]$index) { [void][Windows.Forms.Control].GetMethod("OnClick", $any).Invoke((Get-Value $form $row)[$index], @([EventArgs]::Empty)) }
function Close-Setup($form) { [void]$setup.GetMethod("Finish", $any).Invoke($form, @()); $form.Dispose() }
$codes = $locale.GetField("Codes", $any).GetValue($null)
$version = $asm.GetType("MainForm").GetField("Version", $any).GetValue($null)
try {
    $form = New-Setup
    Assert-Equal (Get-Value $form "update") $false "premier lancement : bienvenue"
    Invoke-Click $form "languages" ([Array]::IndexOf($codes, "ru"))
    Assert-Equal (Get-Value $form "voice") "en" "textes russes : voix anglaises proposees"
    Invoke-Click $form "voices" 3
    Invoke-Click $form "languages" ([Array]::IndexOf($codes, "uk"))
    Assert-Equal (Get-Value $form "voice") "de" "voix choisie : gardee quand les textes changent"
    Close-Setup $form
    Assert-Equal "$(Get-Choice language)/$(Get-Choice voice_language)" "uk/de" "choix enregistres"
    Assert-Equal (Get-Choice setup_done) $version "choix lie a la version"

    [IO.File]::WriteAllText($data, '{"xp":1240,"career":{"rank":3,"note":"a,b"},"language":"fr","dispatch_voice":false}')
    $apply = $prefs.GetMethod("Apply", $any)
    Assert-Equal $apply.Invoke($null, [object[]]([string]$data, "uk", "de", $false)) $true "ecriture dans les donnees du jeu"
    $game = [IO.File]::ReadAllText($data) | ConvertFrom-Json
    Assert-Equal "$($game.language)/$($game.voice_language)" "uk/de" "langues lues par le jeu"
    Assert-Equal "$($game.xp)/$($game.career.rank)/$($game.career.note)/$($game.dispatch_voice)" "1240/3/a,b/False" "carriere intacte"

    # mise a jour : la fenetre revient, avec les choix en cours
    Set-Choice "setup_done" "1"; Set-Choice "setup_pending" "0"; Set-Choice "game_folder" (Join-Path $tmp "jeu")
    $form = New-Setup
    Assert-Equal (Get-Value $form "update") $true "mise a jour : fenetre de nouvelle version"
    Assert-Equal "$($locale.GetField('Current', $any).GetValue($null))/$(Get-Value $form voice)" "uk/de" "choix en cours deja selectionnes"
    Invoke-Click $form "voices" 1
    Close-Setup $form
    Assert-Equal (Get-Choice voice_language) "auto" "voix habituelle : suit les textes"
    $form = New-Setup
    Assert-Equal (Get-Value $form "update") $false "deja repondu pour cette version"
    $form.Dispose()
    "fenetre des langues : tout est bon"
}
finally { Remove-Item -LiteralPath $tmp -Recurse -Force }

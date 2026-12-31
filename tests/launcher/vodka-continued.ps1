# Vodka Continued range un mod eteint dans plugins\.disabled ou scripts\.disabled (page Mods, nouveau profil) et installe un VISE
# sans moteur de scripts pour son option Quit Game : le mod ne demarrait pas, et le reinstaller n'y changeait rien.
# Run: powershell -File tests\launcher\vodka-continued.ps1 [dossier du vrai build, copie puis laisse intact]
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$exe = Join-Path $root "LeonidaDispatchLauncher.exe"
if (-not (Test-Path $exe)) { throw "Compilez d'abord le launcher : installer\build-installer.ps1" }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$base = Join-Path ([IO.Path]::GetTempPath()) ("ld-vodka-" + [Guid]::NewGuid().ToString("N"))
$script:bad = 0
function Is($what, $got, $want) { if ("$got" -ne "$want") { $script:bad++; "ECHEC  $what : '$got' au lieu de '$want'" } else { "ok     $what" } }
function Put($file, $text) { New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null; [IO.File]::WriteAllText($file, $text) }
function Park($dir, $sub, $names) { New-Item -ItemType Directory -Force "$dir\$sub\.disabled" | Out-Null; foreach ($n in $names) { Move-Item "$dir\$sub\$n" "$dir\$sub\.disabled\$n" -Force } }
function Launch($name) {
    $tmp = Join-Path $base "tmp-$name"; New-Item -ItemType Directory $tmp | Out-Null
    $i = New-Object Diagnostics.ProcessStartInfo $exe, "-Target `"$base\$name`""
    $i.UseShellExecute = $false
    $i.EnvironmentVariables["TEMP"] = $tmp; $i.EnvironmentVariables["TMP"] = $tmp
    $i.EnvironmentVariables["PSExecutionPolicyPreference"] = "Restricted" # Windows par defaut
    [pscustomobject]@{ Name = $name; Log = "$tmp\leonida-installer.log"; Process = [Diagnostics.Process]::Start($i) }
}
$ours = "leonida_native.asi", "leonida_rs.asi", "leonida_fr_swat.asi", "leonida_ui.asi"
$needed = @("xinput1_4.dll", "vise_core.dll", "plugins\vise-luau.asi", "scripts\leonida_dispatch.luau", "scripts\lib\ui_kit.luau", "scripts\lib\game_ui.luau") + ($ours | ForEach-Object { "plugins\$_" })
# une meme chose presente deux fois : Vodka Continued la declare en conflit et bloque son bouton et les profils
function Twice($dir) {
    foreach ($sub in "plugins", "scripts") {
        Get-ChildItem "$dir\$sub", "$dir\$sub\.disabled" -File -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.Name -replace '\.(off|disabled)$', '' } |
            Where-Object { $_ -match '\.(asi|luau)$' } | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name }
    }
}
try {
    # le build tel qu'il est livre
    $neuf = "$base\neuf"
    if ($args[0]) { Copy-Item $args[0] $neuf -Recurse } else { foreach ($f in "vodka-continued.exe", "vodka-continued-launcher.exe", "native\vodka-native.exe") { Put "$neuf\$f" "MZ" } }
    [IO.Compression.ZipFile]::ExtractToDirectory("$root\installer\vise-bundle.zip", "$base\zip")
    $vise = (Get-ChildItem "$base\zip" -Directory)[0].FullName

    # Quit Game : le coeur de VISE seul, scripts eteints dans vise.ini
    $quit = "$base\quit"
    Put "$quit\vodka-continued.exe" "MZ"; Put "$quit\plugins\NativeQuit.asi" "MZ"; Put "$quit\.vodka-quit-game" "VISE 0.9.10"
    Put "$quit\vise.ini" "[vise]`r`ntick_hz = 60`r`nenable_luau_watch = false`r`nframe_gen_compat = safe`r`n"
    foreach ($f in "vise_core.dll", "xinput1_4.dll", "profiles") { Copy-Item "$vise\$f" $quit -Recurse }

    # installe une premiere fois, puis eteint de trois facons
    $a = Launch "neuf"; $b = Launch "quit"
    foreach ($r in $a, $b) { if (-not $r.Process.WaitForExit(240000)) { $r.Process.Kill(); throw "toujours ouvert : $($r.Name)" }; Is "$($r.Name) : installe" $r.Process.ExitCode 0 }
    foreach ($n in "profil", "suffixe", "double") { Copy-Item $neuf "$base\$n" -Recurse }
    # nouveau profil : tout est eteint, VISE compris
    Rename-Item "$base\profil\xinput1_4.dll" "xinput1_4.dll.off"
    Park "$base\profil" "plugins" (Get-ChildItem "$base\profil\plugins\*.asi" | ForEach-Object Name)
    Park "$base\profil" "scripts" "leonida_dispatch.luau"
    Rename-Item "$base\suffixe\plugins\vise-luau.asi" "vise-luau.asi.disabled"
    Rename-Item "$base\suffixe\scripts\leonida_dispatch.luau" "leonida_dispatch.luau.off"
    New-Item -ItemType Directory -Force "$base\double\plugins\.disabled" | Out-Null
    foreach ($n in @("vise-luau.asi") + $ours) { Copy-Item "$base\double\plugins\$n" "$base\double\plugins\.disabled\$n" }
    Remove-Item "$base\double\scripts\lib\game_ui.luau" # VISE a jour mais incomplet : le mod ne demarrait pas
    $runs = @("profil", "suffixe", "double" | ForEach-Object { Launch $_ })
    foreach ($r in $runs) { if (-not $r.Process.WaitForExit(240000)) { $r.Process.Kill(); throw "toujours ouvert : $($r.Name)" }; Is "$($r.Name) : installe" $r.Process.ExitCode 0 }

    foreach ($r in @($a, $b) + $runs) {
        $d = "$base\$($r.Name)"
        Is "$($r.Name) : tout est en place et allume" (@($needed | Where-Object { -not (Test-Path "$d\$_") }) -join ", ") ""
        Is "$($r.Name) : scripts actives" ([IO.File]::ReadAllText("$d\vise.ini") -match "(?m)^enable_luau_watch = true") $true
        Is "$($r.Name) : rien en double" (@(Twice $d) -join ", ") ""
        Is "$($r.Name) : un seul chargeur" (@("off", "disabled" | Where-Object { Test-Path "$d\xinput1_4.dll.$_" }).Count) 0
    }
    Is "Quit Game garde" (Test-Path "$quit\plugins\NativeQuit.asi") $true
    Is "Quit Game : reglage d'image garde" ([IO.File]::ReadAllText("$quit\vise.ini") -match "frame_gen_compat = safe") $true
    Is "profil : les autres plugins restent eteints" (Test-Path "$base\profil\plugins\.disabled\vise-textures.asi") $true
    if ($script:bad) { foreach ($r in @($a, $b) + $runs) { "--- $($r.Name)"; Get-Content $r.Log -Encoding UTF8 -ErrorAction SilentlyContinue | Select-Object -Last 15 } }
}
finally { if (Test-Path $base) { Remove-Item -LiteralPath $base -Recurse -Force } }
if ($script:bad) { "$script:bad echec(s)"; exit 1 }
"Vodka Continued bien verifie"

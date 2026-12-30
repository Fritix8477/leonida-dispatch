# Vraies installations de VISE et du mod pour chaque sorte de build, dans des dossiers jetables. Compiler le launcher avant.
# Run: powershell -File tests\launcher\runners.ps1
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$exe = Join-Path $root "LeonidaDispatchLauncher.exe"
if (-not (Test-Path $exe)) { throw "Compilez d'abord le launcher : installer\build-installer.ps1" }
$only = $args[0] # un seul cas, par son nom
$base = Join-Path ([IO.Path]::GetTempPath()) ("ld-runners-" + [Guid]::NewGuid().ToString("N"))
$version = (Get-Content (Join-Path $root "mods.json") -Raw | ConvertFrom-Json).version
$script:bad = 0
function Is($what, $got, $want) { if ("$got" -ne "$want") { $script:bad++; "ECHEC  $what : '$got' au lieu de '$want'" } else { "ok     $what" } }
function Launch($case) {
    foreach ($f in $case.Files) { $p = Join-Path $base "$($case.Name)\$f"; New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; [IO.File]::WriteAllText($p, "MZ") }
    $tmp = Join-Path $base ("tmp-" + $case.Name); New-Item -ItemType Directory $tmp | Out-Null
    $i = New-Object Diagnostics.ProcessStartInfo $exe, "-Target `"$(Join-Path $base "$($case.Name)\$($case.Pick)")`""
    $i.UseShellExecute = $false
    $i.EnvironmentVariables["TEMP"] = $tmp; $i.EnvironmentVariables["TMP"] = $tmp
    $i.EnvironmentVariables["PSExecutionPolicyPreference"] = "Restricted" # Windows par defaut
    $case.Log = Join-Path $tmp "leonida-installer.log"
    $case.Process = [Diagnostics.Process]::Start($i)
}
function Wait-Done($case) {
    # l'antivirus qui retire le script PowerShell de VISE des qu'il est ecrit
    while ($case.Blocked -and -not $case.Process.WaitForExit(5)) {
        foreach ($d in [IO.Directory]::GetDirectories((Split-Path $case.Log), "lp-vise-*")) { foreach ($s in "a", "b") { try { [IO.File]::Delete("$d\$s\Install-VISE.ps1") } catch { } } }
    }
    if (-not $case.Process.WaitForExit(240000)) { $case.Process.Kill(); throw "toujours ouvert : $($case.Name)" }
    $case.Process.ExitCode
}
$cases = @(
    @{ Name = "LARP 0.8"; Files = "larp-launcher.exe", "bin\larp.exe"; Pick = ""; To = "bin" },
    @{ Name = "LARP 0.9"; Files = "larp-launcher.exe", "larp.exe"; Pick = ""; To = "" },
    @{ Name = "LarpCity"; Files = "launch.ps1", "bin\larp-city.exe"; Pick = ""; To = "bin" },
    @{ Name = "Suspect Classic"; Files = , "versions\v3.1.0\suspect-classic.exe"; Pick = "versions\v3.1.0"; To = "versions\v3.1.0" },
    @{ Name = "Suspect Native"; Files = , "native\suspect-native.exe"; Pick = "native"; To = "native" },
    @{ Name = "Tequila"; Files = "tequila.exe", "tequila-launcher.exe"; Pick = ""; To = "" },
    @{ Name = "Victory"; Files = , "victory.exe"; Pick = ""; To = "" },
    @{ Name = "Vodka avec ViceHook"; Files = "vodka.exe", "xinput1_4.dll", "mods\ViceMenu.asi"; Pick = ""; To = ""; Kept = "xinput1_4_orig.dll" },
    @{ Name = "Vodka, script de VISE bloque"; Files = "vodka.exe", "xinput1_4.dll"; Pick = ""; To = ""; Kept = "xinput1_4_orig.dll"; Blocked = $true; Says = "copie directe" }
)
if ($only) { $cases = @($cases | Where-Object { $_.Name -like $only }) }
try {
    for ($n = 0; $n -lt $cases.Count; $n += 3) {
        $group = $cases[$n..([Math]::Min($n + 2, $cases.Count - 1))]
        foreach ($c in $group) { Launch $c }
        foreach ($c in $group | Sort-Object { -not $_.Blocked }) { # celui-la d'abord : il faut le surveiller des son depart
            $before = $script:bad
            $d = (Join-Path $base "$($c.Name)\$($c.To)").TrimEnd("\")
            Is "$($c.Name) : installe" (Wait-Done $c) 0
            Is "$($c.Name) : VISE" ((Test-Path "$d\vise_core.dll") -and (Test-Path "$d\plugins\vise-luau.asi") -and (Test-Path "$d\profiles\1.0.2.1.json") -and (Test-Path "$d\scripts\lib\ui_kit.luau")) $true
            Is "$($c.Name) : chargeur de VISE" ([Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes("$d\xinput1_4.dll")).Contains("vise_xinput_")) $true
            Is "$($c.Name) : version" (Get-Content "$d\scripts\leonida_dispatch\fritix-version.txt" -ErrorAction SilentlyContinue) $version
            Is "$($c.Name) : mod et plugins" ((Test-Path "$d\scripts\leonida_dispatch.luau") -and (Test-Path "$d\scripts\lib\leonida_dispatch\technique\store.luau") -and (Test-Path "$d\plugins\leonida_ui.asi")) $true
            Is "$($c.Name) : aucun reste de copie" (Test-Path "$d\scripts\.leonida-dispatch") $false
            if ($c.Kept) { Is "$($c.Name) : autre chargeur garde" ([IO.File]::ReadAllText("$d\$($c.Kept)")) "MZ" }
            if ($c.Says) { Is "$($c.Name) : message" ((Get-Content $c.Log -Raw -Encoding UTF8) -match $c.Says) $true }
            if ($script:bad -gt $before) { Get-Content $c.Log -Encoding UTF8 -ErrorAction SilentlyContinue | Select-Object -Last 15 }
        }
    }

    if ($only) { return }
    # le launcher ferme en pleine copie : l'ancienne version reste entiere, et la suivante termine
    $c = $cases[1]; $d = Join-Path $base $c.Name; $c.Files = @(); $c.Name = "LARP 0.9"
    [IO.File]::WriteAllText("$d\scripts\leonida_dispatch\ancien.txt", "ancienne version")
    $all = (Get-ChildItem "$d\scripts" -Recurse -File).Count
    Remove-Item (Join-Path $base "tmp-LARP 0.9") -Recurse -Force
    Launch $c
    $fresh = "$d\scripts\.leonida-dispatch"; $t = [Diagnostics.Stopwatch]::StartNew()
    while (-not (Test-Path "$fresh\leonida_dispatch\locale") -and $t.Elapsed.TotalSeconds -lt 60) { Start-Sleep -Milliseconds 20 }
    $c.Process.Kill(); $c.Process.WaitForExit()
    Is "copie coupee : interrompue en route" ((Test-Path $fresh) -and -not (Test-Path "$fresh\leonida_dispatch\weapons")) $true
    Is "copie coupee : ancienne version entiere" ((Get-ChildItem "$d\scripts" -Recurse -File | Where-Object { $_.FullName -notlike "$fresh*" }).Count) $all
    Is "copie coupee : version encore ecrite" (Get-Content "$d\scripts\leonida_dispatch\fritix-version.txt") $version
    Remove-Item (Join-Path $base "tmp-LARP 0.9") -Recurse -Force
    Launch $c
    Is "relance : installe" (Wait-Done $c) 0
    Is "relance : nouveaux fichiers seulement" ((Test-Path "$d\scripts\leonida_dispatch\ancien.txt") -or (Test-Path $fresh)) $false
    Is "relance : version" (Get-Content "$d\scripts\leonida_dispatch\fritix-version.txt") $version
}
finally {
    foreach ($c in $cases) { if ($c.Process -and -not $c.Process.HasExited) { $c.Process.Kill(); $c.Process.WaitForExit() } }
    if (Test-Path $base) { Remove-Item -LiteralPath $base -Recurse -Force }
}
if ($script:bad) { "$script:bad echec(s)"; exit 1 }
"tous les builds sont bien installes"

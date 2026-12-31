# Vraies installations dans des dossiers jetables, avec le launcher compile (installer\build-installer.ps1).
# Run: powershell -File tests\launcher\installation.ps1
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$exe = Join-Path $root "LeonidaDispatchLauncher.exe"
if (-not (Test-Path $exe)) { throw "Compilez d'abord le launcher : installer\build-installer.ps1" }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$base = Join-Path ([IO.Path]::GetTempPath()) ("ld-install-" + [Guid]::NewGuid().ToString("N"))
$version = (Get-Content (Join-Path $root "mods.json") -Raw | ConvertFrom-Json).version
$script:bad = 0
function Is($what, $got, $want) { if ("$got" -ne "$want") { $script:bad++; "ECHEC  $what : '$got' au lieu de '$want'" } else { "ok     $what" } }
function Launch([string]$target, [string]$package) {
    $tmp = Join-Path $base ([Guid]::NewGuid().ToString("N")); New-Item -ItemType Directory $tmp | Out-Null
    $i = New-Object Diagnostics.ProcessStartInfo $exe, ("-Target `"$target`"" + $(if ($package) { " -Package `"$package`"" }))
    $i.UseShellExecute = $false
    $i.EnvironmentVariables["TEMP"] = $tmp; $i.EnvironmentVariables["TMP"] = $tmp
    $i.EnvironmentVariables["PSExecutionPolicyPreference"] = "Restricted" # Windows par defaut
    [pscustomobject]@{ Target = $target; Log = (Join-Path $tmp "leonida-installer.log"); Process = [Diagnostics.Process]::Start($i) }
}
function Done($run) { if (-not $run.Process.WaitForExit(240000)) { $run.Process.Kill(); throw "toujours ouvert : $($run.Target)" }; $run.Process.ExitCode }
$lock = $null; $acl = $null
try {
    # 1. aucun VISE, chemin avec accents et espaces
    $neuf = Join-Path $base "Jeux $([char]0xE9)t$([char]0xE9) (GTA) 6"; New-Item -ItemType Directory $neuf | Out-Null
    [IO.File]::WriteAllText("$neuf\vodka.exe", "MZ")

    # 2. VISE deja la, pose a la main (sans fichier de version), et sa mise a jour impossible : une DLL verrouillee
    $deja = Join-Path $base "deja"
    [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $root "installer\vise-bundle.zip"), (Join-Path $base "zip"))
    Move-Item (Get-ChildItem (Join-Path $base "zip") -Directory)[0].FullName $deja
    [IO.File]::WriteAllText("$deja\vodka.exe", "MZ")
    Remove-Item "$deja\vise-bundle.json", "$deja\Install-VISE.*"
    $accent = "; clavier de L$([char]0xE9)o"
    [IO.File]::WriteAllText("$deja\vise.ini", "[vise]`r`n$accent`r`n", (New-Object Text.UTF8Encoding $false))
    New-Item -ItemType Directory "$deja\scripts\.data" | Out-Null
    [IO.File]::WriteAllText("$deja\scripts\.data\leonida_dispatch.json", '{"xp":1234,"keyboard_layout":"qwerty"}')
    $lock = [IO.File]::Open("$deja\vise_core.dll", "Open", "Read", "Read")

    # 3. la copie du mod s'arrete en route : lib refuse les nouveaux dossiers
    $coupe = Join-Path $base "coupe"; Copy-Item $deja $coupe -Recurse
    [IO.Compression.ZipFile]::OpenRead((Join-Path $root "installer\vise-bundle.zip")) | ForEach-Object {
        $e = $_.Entries | Where-Object { $_.Name -eq "vise-bundle.json" } | Select-Object -First 1
        [IO.Compression.ZipFileExtensions]::ExtractToFile($e, "$coupe\vise-bundle.json"); $_.Dispose() }
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $rule = New-Object Security.AccessControl.FileSystemAccessRule($me, "CreateDirectories", "None", "None", "Deny")
    $acl = Get-Acl "$coupe\scripts\lib"; $acl.AddAccessRule($rule); Set-Acl "$coupe\scripts\lib" $acl

    # 4. mod pris dans un ZIP (tout dans un dossier, version ancienne : jamais gardee sur ce PC), puis un ZIP qui n'est pas le mod
    $mod = Join-Path $root "build\LeonidaDispatch-Mod-$version.zip"
    $zip = Join-Path $base "mod.zip"; $plus = Join-Path $base "plus.zip"
    foreach ($made in @($zip, "1.1.12-fr.3.1"), @($plus, "1.1.12-fr.99.1")) {
        Copy-Item $mod $made[0]
        $z = [IO.Compression.ZipFile]::Open($made[0], "Update")
        $z.GetEntry("scripts/leonida_dispatch/fritix-version.txt").Delete()
        $w = New-Object IO.StreamWriter ($z.CreateEntry("scripts/leonida_dispatch/fritix-version.txt").Open()); $w.Write($made[1]); $w.Dispose()
        $z.Dispose()
    }
    $depuis = Join-Path $base "depuis"; $refus = Join-Path $base "refus"
    foreach ($d in $depuis, $refus) { Copy-Item $deja $d -Recurse; [IO.File]::WriteAllText("$d\vise.ini", "[vise]`r`nenable_luau_watch = false`r`n") }

    # 5. retour a une version plus ancienne (le meme ZIP) depuis une version plus recente
    $retour = Join-Path $base "retour"; Copy-Item $deja $retour -Recurse
    New-Item -ItemType Directory "$retour\scripts\leonida_dispatch" | Out-Null
    [IO.File]::WriteAllText("$retour\scripts\leonida_dispatch\fritix-version.txt", "1.1.12-fr.3.50")

    $f = Launch $retour $zip
    $a = Launch $neuf; $b = Launch $deja; $c = Launch $coupe; $d = Launch $depuis $zip; $e = Launch $refus (Join-Path $root "installer\vise-bundle.zip")
    Is "sans VISE, Windows par defaut : installe" (Done $a) 0
    Is "sans VISE : chargeur en place" (Test-Path "$neuf\xinput1_4.dll") $true
    Is "sans VISE : version ecrite" (Get-Content "$neuf\scripts\leonida_dispatch\fritix-version.txt" -ErrorAction SilentlyContinue) $version
    Is "sans VISE : modules" (Test-Path "$neuf\scripts\lib\leonida_dispatch\technique\store.luau") $true
    Is "VISE deja la, mise a jour impossible : mod installe quand meme" (Done $b) 0
    Is "VISE deja la : version ecrite" (Get-Content "$deja\scripts\leonida_dispatch\fritix-version.txt" -ErrorAction SilentlyContinue) $version
    Is "vise.ini : accents gardes" ([IO.File]::ReadAllText("$deja\vise.ini").Contains($accent)) $true
    Is "carriere gardee" ([IO.File]::ReadAllText("$deja\scripts\.data\leonida_dispatch.json") -match '"xp":\s*1234') $true
    Is "installation coupee : echec annonce" (Done $c) 1
    Is "installation coupee : pas de version" (Test-Path "$coupe\scripts\leonida_dispatch\fritix-version.txt") $false
    Is "ZIP du mod : installe" (Done $d) 0
    Is "ZIP du mod : sa version" (Get-Content "$depuis\scripts\leonida_dispatch\fritix-version.txt" -ErrorAction SilentlyContinue) "1.1.12-fr.3.1"
    Is "ZIP du mod : modules" (Test-Path "$depuis\scripts\lib\leonida_dispatch\rue\incident.luau") $true
    Is "ZIP du mod : plugins" ((Get-FileHash "$depuis\plugins\leonida_native.asi").Hash) ((Get-FileHash "$root\plugins\leonida_native.asi").Hash)
    Is "VISE : scripts actives" ([IO.File]::ReadAllText("$depuis\vise.ini") -match "enable_luau_watch = true") $true
    Is "VISE : memoire du mod" ([IO.File]::ReadAllText("$depuis\vise.ini") -match "max_memory_bytes = 33554432") $true
    Is "mauvais ZIP : refuse" (Done $e) 1
    Is "mauvais ZIP : rien d'installe" (Test-Path "$refus\scripts\leonida_dispatch.luau") $false

    Is "ancienne version : installee" (Done $f) 0
    Is "ancienne version : la bonne" (Get-Content "$retour\scripts\leonida_dispatch\fritix-version.txt" -ErrorAction SilentlyContinue) "1.1.12-fr.3.1"
    Is "ancienne version : carriere gardee" ([IO.File]::ReadAllText("$retour\scripts\.data\leonida_dispatch.json") -match '"xp":\s*1234') $true
    Is "ancienne version : copie de la carriere" (Test-Path "$retour\scripts\.data\leonida_dispatch.json.1.1.12-fr.3.50") $true

    # les versions proposees au retour en arriere : vraie liste de GitHub, seulement si elle repond
    $rel = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe)).GetType("LauncherRelease")
    $old = try { @($rel.GetMethod("FetchOlder").Invoke($null, @("1.1.12-fr.3.50"))) } catch { "(GitHub ne repond pas : liste non verifiee)" }
    if ($old -and $old[0].tag_name) { Is "versions proposees : de la plus recente a la premiere possible" "$($old[0].tag_name) $($old[-1].tag_name)" "v1.1.12-fr.3.45 v1.1.12-fr.3.37" } else { $old }

    # la plus recente des versions connues : celle du launcher ou celle deja telechargee
    $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe)); $any = [Reflection.BindingFlags]"Public,NonPublic,Static,Instance"
    $pkg = $asm.GetType("ModPackage")
    foreach ($case in @($zip, $version, "ancien ZIP garde : ignore"), @($plus, "1.1.12-fr.99.1", "ZIP plus recent garde : utilise")) {
        $pkg.GetField("Cache", $any).SetValue($null, [string]$case[0]); $pkg.GetMethod("Reset", $any).Invoke($null, @())
        Is $case[2] $pkg.GetProperty("Version", $any).GetValue($null) $case[1]
    }
    if ($script:bad) { foreach ($r in $a, $b, $c, $d, $e, $f) { "--- $($r.Target)"; Get-Content $r.Log -Encoding UTF8 -ErrorAction SilentlyContinue | Select-Object -Last 15 } }
}
finally {
    if ($lock) { $lock.Dispose() }
    if ($acl) { [void]$acl.RemoveAccessRule($rule); Set-Acl "$coupe\scripts\lib" $acl }
    if (Test-Path $base) { Remove-Item -LiteralPath $base -Recurse -Force }
}
if ($script:bad) { "$script:bad echec(s)"; exit 1 }
"installations bien verifiees"

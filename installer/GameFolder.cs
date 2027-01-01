using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

// Where the mod goes. The folder a player picks is often one level off: LARP MORE BETTER runs from bin up to 0.8 and
// from its root since 0.9. This picks the same folder as VISE's Install-VISE.cmd (its $RUNNER_PATTERNS).
static class GameFolder
{
    static readonly string[] Common = { "larp", "vodka", "minixs", "jaxe", "dilih", "sousa", "aura",
        "suspect-classic", "suspect-native", "victory-suspect" }; // enough for the disk search
    static readonly string[] Others = { "cointosser", "lmb", "cnf", "inevitable", "fidelity-hustler", "scarlett", "thanos",
        "kittygasm", "tequila", "gimzzy", "gimmzy", "minivi", "darner", "victory", "oceandrive", "revictory", "nvictory",
        "flint-vi", "pengvin", "vesper", "hustler", "vibox", "yotikz", "dagorhir", "vcrr", "legend", "leonida" };
    static readonly string[] Exact = { "bandaid", "clancy", "ctavi", "darlinglucia", "fatality", "justcity", "kestrel-next",
        "kovak", "leila", "palmline", "port", "ravana", "revive-runtime", "sixmoon", "vivid", "xcl", "whiskey", "vice-tay",
        "foxhound", "ditto", "xmem", "xmem-win", "vice", "off-record", "ghostx-engine", "shadder-v10-engine", "jhx",
        "viking-engine", "sludgemu", "jbox" };
    static readonly string[] NotRunner = { "setup", "install", "unins", "crash", "updat", "launcher", "helper", "trainer",
        "-test", "_test", "-debug", "_debug", "-bench", "_bench", "larp-convert", "larp-baker", "larp-shader-baker",
        "larp-pack", "larpgpufixer", "tequila-native", "darner-native", "native-maker", "leonidadispatch", "leonidapatrol" };
    static readonly string[] Inside = { "bin", @"Larp\bin", @"runtime\bin", "native", "amd", "vesper", "LARPSLOP", "engine", "runtime", "release", "dist" };

    static bool Has(string dir, string file) { return File.Exists(Path.Combine(dir, file)); }
    static string[] Files(string dir, string pattern) { try { return Directory.GetFiles(dir, pattern); } catch { return new string[0]; } }

    static string[] Folders(string dir) { try { return Directory.GetDirectories(dir); } catch { return new string[0]; } }
    // GTA VI itself: what most new players pick
    static bool IsGame(string dir) { return Has(dir, "game_scarlett_master.exe") || Files(dir, "*.rpf").Length > 0; }

    // the program that runs the game, or null; a launcher next to it does not count
    public static string Runtime(string dir, bool search = false)
    {
        if (dir.Length == 0 || !Directory.Exists(dir)) return null;
        return Files(dir, "*.exe").FirstOrDefault(f =>
        {
            string n = Path.GetFileNameWithoutExtension(f).ToLowerInvariant();
            if (NotRunner.Any(n.Contains)) return false;
            return Common.Any(n.StartsWith) || (!search && (Others.Any(n.StartsWith) || Exact.Contains(n)));
        });
    }

    // Americas Launcher writes down where it installed each runner; one built from source has its exe in target\release
    public static List<string> Americas(string config)
    {
        var found = new List<string>();
        try
        {
            var all = Regex.Match(File.ReadAllText(config), "\"RunnerInstallFolders\"\\s*:\\s*\\{([^}]*)\\}");
            foreach (Match m in Regex.Matches(all.Groups[1].Value, ":\\s*\"((?:[^\"\\\\]|\\\\.)*)\""))
            {
                string d = Regex.Unescape(m.Groups[1].Value).TrimEnd('\\');
                string dir = new[] { Resolve(d), Path.Combine(d, @"target\release") }.FirstOrDefault(p => Runtime(p) != null);
                if (dir != null) found.Add(dir);
            }
        }
        catch { } // not installed, or a file we cannot read: the disks are searched anyway
        return found;
    }

    public static bool HasVise(string dir) { return dir.Length > 0 && Directory.Exists(dir) && (Has(dir, "vise_core.dll") || Has(dir, "vise.ini")); }
    // both VISE and ViceHook load through xinput1_4.dll: the one installed last wins, and the mod needs VISE's
    public static bool ViseReplaced(string dir)
    {
        try { return Has(dir, "vise_core.dll") && Has(dir, "xinput1_4.dll") && !IsViseLoader(Path.Combine(dir, "xinput1_4.dll")); }
        catch { return false; }
    }
    public static bool IsViseLoader(string file) { return System.Text.Encoding.ASCII.GetString(File.ReadAllBytes(file)).IndexOf("vise_xinput_", StringComparison.Ordinal) >= 0; }
    // Coroq and Kelvaroq ignore xinput1_4.dll: VISE has a hook of its own there
    public static bool ViseReady(string dir) { return Has(dir, "vise_core.dll") && (Has(dir, "vise_kelvaroq_hook.dll") || (Has(dir, "xinput1_4.dll") && !ViseReplaced(dir) && Engine.All(f => Has(dir, f)))); }
    // The mod is a script: vise-luau runs it, and vise-menu draws its screens once a frame generation module is loaded (VODKA).
    // shortcut: the default plugins folder only; read plugins_dir in vise.ini if a player ever changes it
    static readonly string[] Engine = { @"plugins\vise-luau.asi", @"plugins\vise-menu.asi" };
    // VISE's own scripts the mod loads, directly or not: one missing and the mod does not start ("missing module (game_ui)").
    // Only a reason to install VISE again, never to refuse: a later VISE may do without one of them.
    static readonly string[] Lib = { "body_prop", "game_ui", "game_ui_native", "list_menu_helpers", "menu_bridge", "prompt_helpers", "spawn_hooks",
        "ui_kit", "ui_kit_alert", "ui_kit_cards", "ui_kit_draw", "ui_kit_extras", "ui_kit_font", "ui_kit_game", "ui_kit_input", "ui_kit_look",
        "ui_kit_page", "ui_kit_parts", "ui_kit_pause", "ui_kit_pieces", "ui_kit_world" };
    public static string[] MissingLib(string dir) { return Lib.Select(n => n + ".luau").Where(n => !Has(dir, @"scripts\lib\" + n)).ToArray(); }
    // the ways a mod manager (Vodka Continued's Mods page, VISE Manager) or a player turns a file off
    public static IEnumerable<string> Parked(string file)
    {
        return new[] { file + ".off", file + ".disabled", Path.Combine(Path.GetDirectoryName(file), ".disabled", Path.GetFileName(file)) }.Where(File.Exists);
    }
    // Turns on what the mod needs and returns those names. Beside a file already on, the copy that is off becomes a .bak:
    // Vodka Continued sees a conflict there and refuses to switch either of them.
    public static List<string> Wake(string dir)
    {
        var on = new List<string>();
        var twice = Files(Path.Combine(dir, @"plugins\.disabled"), "vise-*.asi").Select(f => @"plugins\" + Path.GetFileName(f)).Where(f => Has(dir, f));
        foreach (string name in new[] { "xinput1_4.dll" }.Concat(Engine).Union(twice, StringComparer.OrdinalIgnoreCase))
        {
            string file = Path.Combine(dir, name);
            foreach (string off in Parked(file).ToArray())
            {
                if (File.Exists(file)) { File.Delete(off + ".bak"); File.Move(off, off + ".bak"); }
                else if (name != "xinput1_4.dll" || IsViseLoader(off)) { File.Move(off, file); on.Add(Path.GetFileName(file)); }
            }
        }
        return on;
    }
    // VISE is there but does not start, so the mod does not either: why, or null
    public static string ViseProblem(string dir)
    {
        if (!Has(dir, "vise_core.dll") || ViseReady(dir)) return null;
        if (ViseReplaced(dir)) return LauncherLocale.T("VISE a été remplacé par un autre gestionnaire (ViceHook). Le mod ne se charge plus : réinstallez-le ici.");
        if (Has(dir, "xinput1_4.dll") || Parked(Path.Combine(dir, "xinput1_4.dll")).Any())
            return LauncherLocale.T("VISE est éteint, ou son plugin vise-luau.asi ou vise-menu.asi : le mod ne peut pas démarrer. Réinstallez-le ici.");
        return LauncherLocale.T("Il manque xinput1_4.dll, que l'antivirus a pu retirer. Sans lui VISE et le mod ne démarrent pas : réinstallez-le ici.");
    }
    // ViceHook puts its menu beside the runner, or under the runner's name in the user's local data
    public static bool HasViceMenu(string dir)
    {
        string exe = Path.GetFileNameWithoutExtension(Runtime(dir) ?? ""), local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        var places = Package(dir).SelectMany(d => new[] { "", "mods", "plugins", "bin", @"bin\mods" }.Select(sub => Path.Combine(d, sub)));
        return (exe.Length > 0 ? places.Concat(new[] { Path.Combine(local, exe, "mods") }) : places).Any(d => Has(d, "ViceMenu.asi"));
    }
    public static bool IsLarp(string dir) { return Has(dir, "larp-launcher.exe") || Has(dir, "larp-manifest.json"); }
    static bool Direct(string dir) { return Runtime(dir) != null || HasVise(dir); }

    static string Within(string dir)
    {
        // an upgraded LARP keeps its old bin: the program at the root is the one that runs
        if (IsLarp(dir) && !Has(dir, "larp.exe") && Has(dir, @"bin\larp.exe")) return Path.Combine(dir, "bin");
        // Darner starts the game from native: a VISE there is the one that loads, whatever lies at the root
        if (Has(dir, "darner.exe") && Has(dir, @"native\xinput1_4.dll") && Has(dir, @"native\vise_core.dll")) return Path.Combine(dir, "native");
        if (Direct(dir)) return dir;
        return Inside.Select(sub => Path.Combine(dir, sub)).FirstOrDefault(d => Runtime(d) != null);
    }

    public static string Resolve(string picked)
    {
        string dir = picked.Trim().Trim('"');
        try
        {
            if (File.Exists(dir)) dir = Path.GetDirectoryName(Path.GetFullPath(dir)); // the player gave the .exe itself
            if (dir.Length == 0 || !Directory.Exists(dir)) return dir;
            string up = Path.GetDirectoryName(dir.TrimEnd('\\'));
            if (up != null && Path.GetFileName(dir.TrimEnd('\\')).Equals("bin", StringComparison.OrdinalIgnoreCase) && IsLarp(up)) dir = up;
            string found = Within(dir);
            if (found != null) return found;
            if (IsLarp(dir) || up == null) return dir;
            // one folder too high, usual after unpacking a zip: only when there is no doubt
            var below = Directory.GetDirectories(dir).Select(Within).Where(d => d != null).Take(2).ToArray();
            return below.Length == 1 ? below[0] : dir;
        }
        catch { return dir; }
    }

    // why nothing can be installed here, in words a player can act on
    public static string Problem(string dir)
    {
        if (dir.Length == 0) return LauncherLocale.T("Celui de LARP, Vodka… et non celui du jeu GTA VI.");
        if (!Directory.Exists(dir)) return LauncherLocale.T("Ce dossier n'existe pas.");
        if (Files(dir, "*.exe").Concat(Files(Path.Combine(dir, "bin"), "*.exe")).Select(f => Path.GetFileName(f).ToLowerInvariant()).Any(n => n.StartsWith("coroq") || n.StartsWith("kelvaroq")))
            return LauncherLocale.T("Coroq et Kelvaroq demandent VISE-Hook : installez-le avec VISE Manager, puis choisissez ici le dossier de vise_kelvaroq_hook.dll.");
        if (IsLarp(dir)) return LauncherLocale.T("LARP MORE BETTER n'est pas prêt : ouvrez larp-launcher.exe, terminez « Prepare to Play », puis revenez.");
        if (IsGame(dir) || Folders(dir).Any(IsGame))
            return LauncherLocale.T("C'est le dossier du jeu GTA VI. Choisissez celui de votre build (LARP, Vodka…).");
        return LauncherLocale.T("Aucun build ici. Choisissez le dossier qui contient larp.exe, vodka.exe ou l'exe de votre build.");
    }

    // a file of the package, beside the runtime or one level above it (LARP: bin\larp.exe, launcher at the root)
    static IEnumerable<string> Package(string dir)
    {
        yield return dir;
        string up = Path.GetDirectoryName(dir.TrimEnd('\\'));
        if (up != null && Inside.Contains(Path.GetFileName(dir.TrimEnd('\\')), StringComparer.OrdinalIgnoreCase)) yield return up;
    }
    public static string LaunchScript(string dir) { return dir.Length == 0 ? null : Package(dir).Select(d => Path.Combine(d, "launch.ps1")).FirstOrDefault(File.Exists); }

    // Suspect's engines do nothing when opened alone: Suspect-Launcher.exe, which can be anywhere, tells them where the game is
    public static bool NeedsSuspect(string dir) { return Path.GetFileName(Runtime(dir) ?? "").IndexOf("suspect", StringComparison.OrdinalIgnoreCase) >= 0; }

    // what the player starts: the runner's own launcher when there is one
    public static string Starter(string dir)
    {
        if (dir.Length == 0 || NeedsSuspect(dir)) return null;
        return Package(dir).SelectMany(d => Files(d, "*.exe")).FirstOrDefault(f =>
        {
            string n = Path.GetFileNameWithoutExtension(f).ToLowerInvariant();
            return n.Contains("launcher") && !n.Contains("setup") && !n.Contains("install") && !n.Contains("updat") && Common.Concat(Others).Any(n.StartsWith) && !n.StartsWith("leonida");
        }) ?? Package(dir).Select(d => Path.Combine(d, "darner.exe")).LastOrDefault(File.Exists) ?? Runtime(dir); // Darner: the one at the root, not native's
    }
}

"""Build the VISE catalogs and the licensed glyph assets from locales/*.json.

Usage: python tools/build-locales.py --font path/to/NotoSansCJKsc-Regular.otf --license path/to/OFL.txt
Python dependencies for the glyph generation: Pillow.
The game only loads the selected language. Catalog JSON files are the translation source of truth.
"""
import argparse
import collections
import functools
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = json.loads((ROOT / "locales/languages.json").read_text(encoding="utf-8"))
LANGUAGES = {item["id"]: item["suffix"] for item in REGISTRY}
SLOT = re.compile(r"\{(\d+)\}")
MAGIC = re.compile(r"([%^$().\[\]*+?\-])")
FILE_LIMIT = 250000  # VISE refuses a script of 262144 bytes; Cyrillic takes two bytes per letter


def lua(value):
    # JSON's quotes and escapes for these strings are also valid in Luau.
    return json.dumps(value, ensure_ascii=False)


def ascii_lower(value):
    return value.translate(str.maketrans("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz"))


def rule(source, target):
    pieces = SLOT.split(source)
    numbers = [int(x) for x in pieces[1::2]]
    if numbers != list(range(1, len(numbers) + 1)):
        raise ValueError(f"Unordered source placeholders: {source}")
    if sorted(SLOT.findall(source)) != sorted(SLOT.findall(target)):
        raise ValueError(f"Changed placeholders: {source} => {target}")
    fixed = pieces[::2]
    anchor = max(fixed, key=len)
    if len(re.sub(r"[^A-Za-zÀ-ÿ]", "", anchor)) < 3:
        return None
    pattern = "^" + "(.-)".join(MAGIC.sub(r"%\1", part) for part in fixed) + "$"
    return pattern, anchor, target


def pack(values, path):
    """Write the catalog and return how many files it takes: lang_ru.luau, then lang_ru_2.luau for the rest."""
    exact, prefixes, suffixes, other, fragments = {}, collections.defaultdict(list), collections.defaultdict(list), [], []
    for source, target in values.items():
        if SLOT.search(source):
            entry = rule(source, target)
            if entry is None:
                continue
            if not source.startswith("{"):
                prefixes[source[0]].append(entry)
            elif not source.endswith("}"):
                suffixes[source[-1]].append(entry)
            else:
                other.append(entry)
        else:
            exact[ascii_lower(source)] = target
            if len(source.strip()) >= 5 and source.endswith(" ") and source != target:
                fragments.append((source, target, True))
            elif len(source.strip()) >= 5 and re.match(r"[:,]? ", source) and source != target:
                fragments.append((source, target, False))
    header = "-- Generated from locales/*.json. Edit the JSON and rebuild."
    lines = []
    def write_rules(name, buckets):
        lines.append(f"    {name} = {{")
        for key, rules in sorted(buckets.items()):
            lines.append(f"        [{lua(key)}] = {{")
            for pattern, anchor, text in sorted(rules, key=lambda x: -len(x[1])):
                lines.append(f"            {{ {lua(pattern)}, {lua(anchor)}, {lua(text)} }},")
            lines.append("        },")
        lines.append("    },")
    write_rules("prefixes", prefixes)
    write_rules("suffixes", suffixes)
    lines.append("    other = {")
    for pattern, anchor, text in sorted(other, key=lambda x: -len(x[1])):
        lines.append(f"        {{ {lua(pattern)}, {lua(anchor)}, {lua(text)} }},")
    lines.append("    },")
    lines.append("    fragments = {")
    for source, target, prefix in sorted(fragments, key=lambda x: -len(x[0])):
        lines.append(f"        {{ {lua(source)}, {lua(target)}, {str(prefix).lower()} }},")
    lines.extend(["    },", "}", ""])
    size = lambda items: sum(len(item.encode("utf-8")) + 1 for item in items)
    parts, room = [[]], FILE_LIMIT - size(lines)
    for key, value in sorted(exact.items()):
        entry = f"        [{lua(key)}] = {lua(value)},"
        room -= size([entry])
        if room < 0:
            parts.append([])
            room = FILE_LIMIT - size([entry])
        parts[-1].append(entry)
    for old in path.parent.glob(f"{path.stem}_[2-9].luau"):
        old.unlink()
    path.write_text("\n".join([header, "return {", "    exact = {", *parts[0], "    },", *lines]), encoding="utf-8", newline="\n")
    for number, part in enumerate(parts[1:], 2):
        path.with_name(f"{path.stem}_{number}.luau").write_text("\n".join([header, "return {", *part, "}", ""]), encoding="utf-8", newline="\n")
    return len(parts)


def font_assets(catalogs, font_path, license_path, second_path, second_license):
    from PIL import Image, ImageDraw, ImageFont
    size, height_max = 40, 2048
    # Page 1: Latin and Cyrillic, small, the only one most languages load. Chinese has its own.
    chinese, widths = 0x2E80, {1: 1024}
    first = ImageFont.truetype(str(font_path), size)
    # The second font fills the holes of the first one (Ukrainian and Turkish letters), at the same letter height.
    height = lambda path: -ImageFont.truetype(str(path), 1000).getbbox("x", anchor="ls")[1]
    second = ImageFont.truetype(str(second_path), size * height(font_path) / height(second_path))
    drawing = lambda font, c: (font.getbbox(c), bytes(font.getmask(c)))
    empty = {font: drawing(font, "\uffff") for font in (first, second)}
    has = lambda font, c: drawing(font, c) != empty[font]
    extended = set(range(32, 127)) | set(range(160, 384)) | set(range(0x2000, 0x2070)) | {0xFFFD}
    # Source keys can also be displayed as a fallback; include them alongside translations.
    for values in catalogs.values():
        for source, target in values.items():
            extended.update(ord(c) for c in source + target if ord(c) >= 32)
    missing = {c for values in catalogs.values() for text in values.values() for c in text
               if ord(c) >= 32 and not has(first, c) and not has(second, c)}
    if missing:
        raise ValueError(f"No font draws these letters: {sorted(missing)}")
    folder = ROOT / "scripts" / "leonida_dispatch" / "locale"
    glyph_folder = folder / "glyphs"
    glyph_folder.mkdir(parents=True, exist_ok=True)
    licenses = [path.read_text(encoding="utf-8").strip() for path in (license_path, second_license)]
    (folder / "OFL.txt").write_text("\n\n\n".join(licenses) + "\n", encoding="utf-8", newline="\n")
    page, x, y, row_height = 1, 2, 2, 0
    atlas_width = widths[page]
    atlas = Image.new("RGBA", (atlas_width, height_max))
    metrics, pages = {}, []

    def finish_page():
        bottom = (y + row_height + 2 + 3) // 4 * 4
        atlas.crop((0, 0, atlas_width, bottom)).save(folder / f"atlas_{page}.png", optimize=True)
        pages.append(f"{{ {atlas_width}, {bottom} }}")

    for code in sorted(extended):
        c = chr(code)
        font = second if not has(first, c) and has(second, c) else first
        left, top, right, bottom = font.getbbox(c, anchor="ls")
        advance = round(font.getlength(c), 2)
        w, h = max(0, right - left), max(0, bottom - top)
        if w == 0 or h == 0 or c.isspace():
            metrics[code] = [1, 0, 0, 0, 0, left, top, advance]
            continue
        glyph = Image.new("RGBA", (w, h))
        ImageDraw.Draw(glyph).text((-left, -top), c, font=font, anchor="ls", fill=(255, 255, 255, 255))
        if x + w + 2 > atlas_width:
            x, y, row_height = 2, y + row_height + 2, 0
        if y + h + 2 > height_max or (page == 1 and code >= chinese):
            finish_page()
            page, x, y, row_height = page + 1, 2, 2, 0
            atlas_width = widths.get(page, 2048)
            atlas = Image.new("RGBA", (atlas_width, height_max))
        atlas.paste(glyph, (x, y))
        glyph.save(glyph_folder / f"{code}.png")
        metrics[code] = [page, x, y, w, h, left, top, advance]
        x += w + 2
        row_height = max(row_height, h)
    finish_page()
    lines = ["-- Noto Sans CJK SC and Source Sans 3 (SIL Open Font License 1.1). Generated; do not edit.",
             f"return {{ size = {size}, pages = {{ {', '.join(pages)} }}, glyphs = {{"]
    for code, values in sorted(metrics.items()):
        lines.append(f"    [{code}] = {{ {', '.join(map(str, values))} }},")
    lines.extend(["} }", ""])
    (ROOT / "scripts/lib/leonida_dispatch/langues/locale_glyphs.luau").write_text("\n".join(lines), encoding="utf-8", newline="\n")
    print(f"{len(metrics)} glyphs, {page} atlas page(s)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--font", type=Path)
    parser.add_argument("--license", type=Path)
    parser.add_argument("--second-font", type=Path)
    parser.add_argument("--second-license", type=Path)
    args = parser.parse_args()
    catalogs, files = {}, {}
    for code, suffix in LANGUAGES.items():
        values = json.loads((ROOT / "locales" / f"{code}.json").read_text(encoding="utf-8"))
        catalogs[code] = values
        path = ROOT / "scripts/lib/leonida_dispatch/langues" / f"lang_{suffix}.luau"
        count = pack(values, path)
        files[code] = [f"lang_{suffix}"] + [f"lang_{suffix}_{number}" for number in range(2, count + 1)]
        print(f"{code}: {len(values)} messages, {[path.with_name(name + '.luau').stat().st_size for name in files[code]]} bytes")
    registry_lines = ["-- Generated from locales/languages.json.",
                      "-- A catalog too long for one script continues in lang_<code>_2.",
                      "local function join(catalog: any, rest: any): any", "    for key, value in rest do catalog.exact[key] = value end",
                      "    return catalog", "end", "return {"]
    for item in REGISTRY:
        first, *rest = ['require("leonida_dispatch/langues/' + name + '")' for name in files[item["id"]]]
        call = functools.reduce(lambda done, part: f"join({done}, {part})", rest, first)
        registry_lines.append("    { id = " + lua(item["id"]) + ", name = " + lua(item["name"]) +
                              ", load = function() return " + call + " end },")
    registry_lines.extend(["}", ""])
    (ROOT / "scripts/lib/leonida_dispatch/langues/languages.luau").write_text("\n".join(registry_lines), encoding="utf-8", newline="\n")
    launcher_catalogs = {}
    for item in REGISTRY:
        code = item["id"]
        launcher_catalogs[code] = json.loads((ROOT / "locales/launcher" / f"{code}.json").read_text(encoding="utf-8"))
    launcher_baseline = set(launcher_catalogs["fr"])
    if any(set(values) != launcher_baseline for values in launcher_catalogs.values()):
        raise ValueError("Launcher translation keys do not match")
    (ROOT / "installer/launcher-locales.json").write_text(json.dumps(launcher_catalogs, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    # Keep launcher language choices generated from the same registry as the game.
    keys = ", ".join(lua(item["id"]) for item in REGISTRY)
    names = ", ".join(lua(item["name"]) for item in REGISTRY)
    spoken = json.loads((ROOT / "locales/voice-lines.json").read_text(encoding="utf-8"))
    voices = ", ".join(lua(item["id"]) for item in REGISTRY if item["id"] in spoken)
    (ROOT / "installer/LauncherLanguages.cs").write_text(
        "// Generated from locales/languages.json.\nstatic class LauncherLanguages\n{\n"
        "    public static readonly string[] Codes = { " + keys + " };\n"
        "    public static readonly string[] Names = { " + names + " };\n"
        "    public static readonly string[] Voices = { " + voices + " }; // languages with recordings\n}\n", encoding="utf-8-sig")
    manifest = ROOT / "mods.json"
    values = json.loads(manifest.read_text(encoding="utf-8"))
    values["files"] = [name for name in values["files"] if not name.startswith("scripts/lib/leonida_dispatch/langues/lang_")]
    required = ["scripts/lib/leonida_dispatch/langues/languages.luau", "scripts/lib/leonida_dispatch/langues/locale.luau",
                "scripts/lib/leonida_dispatch/langues/locale_font.luau", "scripts/lib/leonida_dispatch/langues/locale_glyphs.luau",
                "scripts/leonida_dispatch/locale/"]
    required.extend("scripts/lib/leonida_dispatch/langues/" + name + ".luau" for names in files.values() for name in names)
    for name in required:
        if name not in values["files"]: values["files"].append(name)
    manifest.write_text(json.dumps(values, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    baseline = set(catalogs["fr"])
    for code, values in catalogs.items():
        if set(values) != baseline:
            raise ValueError(f"Missing or extra message keys in {code}")
    fonts = [args.font, args.license, args.second_font, args.second_license]
    if all(fonts):
        font_assets(catalogs, *fonts)
    elif any(fonts):
        parser.error("--font, --license, --second-font and --second-license must be used together")
    # a character without its picture shows as "?" in the game
    known = {int(code) for code in re.findall(r"^    \[(\d+)\] =", (ROOT / "scripts/lib/leonida_dispatch/langues/locale_glyphs.luau").read_text(encoding="utf-8"), re.M)}
    missing = sorted({c for values in catalogs.values() for text in values.values() for c in text if ord(c) >= 32 and ord(c) not in known})
    if missing:
        raise SystemExit("Glyphs missing, rebuild with the fonts (locales/README.md): " + " ".join(missing))


if __name__ == "__main__":
    main()

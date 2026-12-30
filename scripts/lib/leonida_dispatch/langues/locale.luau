-- Player-facing localization. Game records, dispatch IDs, logs and controls retain
-- their canonical values; translation happens when text is presented to the player.
local L = {}
L.languages = require("leonida_dispatch/langues/languages")

local catalog: any = { exact = {}, prefixes = {}, suffixes = {}, fragments = {} }
local cache: { [string]: string } = {}
local count = 0
local active = "fr"
local font, kit_draw = nil, nil
local character_cache, character_count = {}, 0

local function load_language(id: string): boolean
    for _, language in L.languages do
        if id == language.id then
            local ok, data = pcall(language.load)
            if ok and type(data) == "table" then
                catalog, active = data, id
                cache, count = {}, 0
                return true
            end
            vise.log("Leonida Dispatch: language pack unavailable: " .. id .. " " .. tostring(data))
            return false
        end
    end
    return false
end

local saved = vise.storage.get("language")
if type(saved) ~= "string" or not load_language(saved) then load_language("fr") end

function L.current(): string return active end

-- VISE's overlay font stops at Latin-1. These languages need the glyph images or the game's own renderer.
local IMAGES = { ["zh-CN"] = true, ru = true, uk = true, tr = true }
function L.needs_images(): boolean return IMAGES[active] == true end

function L.select(id: string): boolean
    if not load_language(id) then return false end
    vise.storage.set("language", id)
    return true
end

local upper_accents = {
    ["à"] = "À", ["â"] = "Â", ["ä"] = "Ä", ["é"] = "É", ["è"] = "È", ["ê"] = "Ê",
    ["ë"] = "Ë", ["î"] = "Î", ["ï"] = "Ï", ["ô"] = "Ô", ["ö"] = "Ö", ["ù"] = "Ù",
    ["û"] = "Û", ["ü"] = "Ü", ["ç"] = "Ç", ["œ"] = "Œ", ["á"] = "Á", ["í"] = "Í",
    ["ó"] = "Ó", ["ú"] = "Ú", ["ñ"] = "Ñ", ["ß"] = "SS",
    ["ı"] = "I", ["ğ"] = "Ğ", ["ş"] = "Ş",
    ["а"] = "А", ["б"] = "Б", ["в"] = "В", ["г"] = "Г", ["ґ"] = "Ґ", ["д"] = "Д", ["е"] = "Е", ["ё"] = "Ё",
    ["є"] = "Є", ["ж"] = "Ж", ["з"] = "З", ["и"] = "И", ["і"] = "І", ["ї"] = "Ї", ["й"] = "Й", ["к"] = "К",
    ["л"] = "Л", ["м"] = "М", ["н"] = "Н", ["о"] = "О", ["п"] = "П", ["р"] = "Р", ["с"] = "С", ["т"] = "Т",
    ["у"] = "У", ["ф"] = "Ф", ["х"] = "Х", ["ц"] = "Ц", ["ч"] = "Ч", ["ш"] = "Ш", ["щ"] = "Щ", ["ъ"] = "Ъ",
    ["ы"] = "Ы", ["ь"] = "Ь", ["э"] = "Э", ["ю"] = "Ю", ["я"] = "Я",
}
local function upper(text: string): string
    if active == "tr" then text = string.gsub(text, "i", "İ") end
    return (string.gsub(string.upper(text), "[\195-\210][\128-\191]", upper_accents))
end

local function exact(text: string): string?
    local value = catalog.exact[string.lower(text)]
    if value ~= nil and text == string.upper(text) and text ~= string.lower(text) then
        return upper(value)
    end
    return value
end

-- a message is built from pieces inside pieces ("-50 XP · -$50 : <reason>, <detail>")
local DEEP = 5
local translate: (string, number) -> string

local function match_templates(text: string, rules: any, depth: number): string?
    if rules == nil then return nil end
    for _, rule in rules do
        if string.find(text, rule[2], 1, true) ~= nil then
            local captures = { string.match(text, rule[1]) }
            if #captures > 0 then
                return (string.gsub(rule[3], "{(%d+)}", function(index)
                    local value = captures[tonumber(index)] or ""
                    -- The capture may itself contain a mission title or a status; keep
                    -- actual names, plate numbers and other unknown data verbatim.
                    return if depth < DEEP then translate(value, depth + 1) else value
                end))
            end
        end
    end
    return nil
end

-- One catalog entry for the whole text, or nil. Joined messages lose the space or the full stop of their entry
-- (" Aucun antecedent." after "Permis : VALIDE."), so those are tried as well.
local function whole(text: string, depth: number): string?
    local value = exact(text)
        or match_templates(text, catalog.prefixes[string.sub(text, 1, 1)], depth)
        or match_templates(text, catalog.suffixes[string.sub(text, -1)], depth)
        or match_templates(text, catalog.other, depth)
    if value ~= nil then return value end
    local stop = string.sub(text, -1)
    if stop == "." and #text > 1 then
        value = exact(string.sub(text, 1, -2))
        if value ~= nil then return value .. "." end
    end
    value = exact(" " .. text)
    if value == nil and string.find(stop, "[.!?]") == nil then
        value = exact(text .. ".") or exact(" " .. text .. ".")
        if value ~= nil then value = string.gsub(string.gsub(value, "%.$", ""), "。$", "") end
    end
    return if value ~= nil then (string.gsub(value, "^ ", "")) else nil
end

translate = function(text: string, depth: number): string
    if text == "" then return text end
    local value = whole(text, depth)
    if value ~= nil then return value end
    if depth < DEEP then
        -- a row with its price: "Exces de vitesse ($180)"
        local label, price = string.match(text, "^(.+)(%s%(%$%d+%))$")
        if label ~= nil then return translate(label, depth + 1) .. price end
        -- spaces, brackets or quotes around a known text (whatever somebody says is quoted)
        local open, inner, close = string.match(text, '^([%s("]*)(.-)([%s)"]*)$')
        if inner ~= "" and inner ~= text
            and (string.find(open, "(", 1, true) ~= nil) == (string.find(close, ")", 1, true) ~= nil) then
            return open .. translate(inner, depth + 1) .. close
        end
        -- Some dialogue replies add a visible attitude or a second sentence.
        for _, piece in catalog.fragments do
            local source, target = piece[1], piece[2]
            if #text > #source then
                if piece[3] and string.sub(text, 1, #source) == source then
                    return target .. translate(string.sub(text, #source + 1), depth + 1)
                elseif not piece[3] and string.sub(text, -#source) == source then
                    return translate(string.sub(text, 1, #text - #source), depth + 1) .. target
                end
            end
        end
    end
    -- Labels set side by side ("MONTAGNE  /  ACHETE", "NOLAN  ·  WAITING"): each one on its own.
    local gap, resume = string.find(text, "%s%s+")
    if gap ~= nil and gap > 1 and resume < #text then
        return translate(string.sub(text, 1, gap - 1), depth) .. string.sub(text, gap, resume)
            .. translate(string.sub(text, resume + 1), depth)
    end
    if depth < DEEP then
        local parts, spaces, last = {}, {}, 1
        for ending in string.gmatch(text, "[.!?]%s+()") do
            local sentence, space = string.match(string.sub(text, last, ending - 1), "^(.-)(%s+)$")
            table.insert(parts, sentence)
            table.insert(spaces, space)
            last = ending
        end
        table.insert(parts, string.sub(text, last))
        table.insert(spaces, "")
        -- "Kayla: Je le tiens ! Il est a pied.": the name stays, the words are translated
        local who, colon = string.match(parts[1], "^([^:.!?]+)(%s?:%s)")
        if who ~= nil and (#parts == 1 or whole(parts[1], depth + 1) == nil) then
            return translate(who, depth + 1) .. colon .. translate(string.sub(text, #who + #colon + 1), depth + 1)
        end
        if #parts > 1 then
            -- an entry may hold several sentences: the longest known run first, then sentence by sentence
            local out, i = {}, 1
            while i <= #parts do
                local result, to = nil, i
                for j = math.min(#parts, i + 3), i + 1, -1 do
                    if j - i + 1 < #parts then
                        local run = parts[i]
                        for k = i + 1, j do run ..= spaces[k - 1] .. parts[k] end
                        result = whole(run, depth + 1)
                        if result ~= nil then
                            to = j
                            break
                        end
                    end
                end
                table.insert(out, (result or translate(parts[i], depth + 1)) .. spaces[to])
                i = to + 1
            end
            return table.concat(out)
        end
    end
    return text
end

function L.text(value: any): any
    if type(value) ~= "string" then return value end
    local existing = cache[value]
    if existing ~= nil then return existing end
    local translated = translate(value, 0)
    if count >= 1024 then cache, count = {}, 0 end
    cache[value], count = translated, count + 1
    return translated
end

-- Luau in VISE does not guarantee the utf8 library. Keep character boundaries
-- intact for Chinese and for accented Latin text when wrapping or truncating.
function L.characters(text: string): { any }
    local existing = character_cache[text]
    if existing ~= nil then return existing end
    local out, i = {}, 1
    while i <= #text do
        local b = string.byte(text, i)
        local n = if b < 0x80 then 1 elseif b < 0xE0 then 2 elseif b < 0xF0 then 3 else 4
        local code = if n == 1 then b elseif n == 2 then b - 0xC0 elseif n == 3 then b - 0xE0 else b - 0xF0
        for j = 1, n - 1 do code = code * 64 + (string.byte(text, i + j) or 0x80) - 0x80 end
        table.insert(out, { string.sub(text, i, i + n - 1), code, if code >= 0x2E80 then 2 else 1 })
        i += n
    end
    if character_count >= 512 then character_cache, character_count = {}, 0 end
    character_cache[text], character_count = out, character_count + 1
    return out
end

function L.wrap(text: string, width: number): { string }
    local lines, line, word = {}, "", ""
    local used, word_width = 0, 0
    local function flush()
        if word == "" then return end
        local space = if line == "" then 0 else 1
        if used > 0 and used + word_width + space > width then
            table.insert(lines, line)
            line, used, space = "", 0, 0
        end
        line ..= (if space == 1 then " " else "") .. word
        used += word_width + space
        word, word_width = "", 0
    end
    for _, ch in L.characters(text) do
        if ch[1] == " " or ch[1] == "\n" or ch[1] == "\t" then
            flush()
            if ch[1] == "\n" and line ~= "" then table.insert(lines, line); line, used = "", 0 end
        elseif ch[3] == 2 then
            flush()
            if used + 2 > width and line ~= "" then table.insert(lines, line); line, used = "", 0 end
            line ..= ch[1]
            used += 2
        else
            word ..= ch[1]
            word_width += 1
        end
    end
    flush()
    if line ~= "" then table.insert(lines, line) end
    return lines
end

function L.game_ui(base: any): any
    local proxy = table.clone(base)
    proxy.hint = function(title, body, seconds) return base.hint(L.text(title), L.text(body), seconds) end
    proxy.prompt_at = function(x, y, z, text, cb) return base.prompt_at(x, y, z, L.text(text), cb) end
    proxy.prompt_on = function(entity, text, offset, cb) return base.prompt_on(entity, L.text(text), offset, cb) end
    proxy.menu = function(rows, opts)
        if type(rows) ~= "table" or type(opts) ~= "table" then return base.menu(rows, opts) end
        local translated = {}
        for i, row in rows do
            if type(row) == "table" then
                local copy = table.clone(row)
                copy.text = L.text(copy.text)
                translated[i] = copy
            else
                translated[i] = L.text(row)
            end
        end
        local copy = table.clone(opts)
        if copy.title ~= nil then copy.title = L.text(copy.title) end
        if copy.on_select ~= nil then
            local callback = copy.on_select
            copy.on_select = function(i, _)
                local row = rows[i]
                callback(i, if type(row) == "table" then row.text else row)
            end
        end
        return base.menu(translated, copy)
    end
    return proxy
end

local function native_font()
    if font == nil then
        local ok, mod = pcall(require, "leonida_dispatch/langues/locale_font")
        font = if ok then mod(L) else false
    end
    return font
end

local function extended(text: string): boolean
    return string.find(text, "[\128-\255]") ~= nil
end

function L.install_kit(kit: any)
    if kit == nil or kit.draw == nil then return end
    local draw = kit.draw
    kit_draw = draw
    local custom = native_font()
    if custom then
        local begin = draw.begin_frame
        draw.begin_frame = function(dt)
            custom.begin_frame()
            return begin(dt)
        end
    end
    local original_text, original_measure = draw.text, draw.measure
    draw.text = function(text, x, y, opts)
        local translated = L.text(text)
        if extended(translated) then
            local custom = native_font()
            if custom then
                local w, h = custom.draw(draw, translated, x, y, opts or {})
                if w ~= nil then return w, h end
            end
        end
        return original_text(translated, x, y, opts)
    end
    draw.measure = function(text, size, face, tracking)
        local translated = L.text(text)
        if extended(translated) then
            local custom = native_font()
            if custom then return custom.measure(translated, size or 24, tracking or 0) end
        end
        return original_measure(translated, size, face, tracking)
    end
end

function L.flush_overlay()
    if font and kit_draw ~= nil then font.flush(kit_draw) end
end

L.overlay = {}
L.overlay.draw_rect = vise.ui.draw_rect
function L.overlay.draw_text(x, y, text, r, g, b, a)
    local translated = L.text(text)
    -- Latin-1 text is supported by the normal overlay font, which submits one
    -- text run. Reserve glyph images for the other alphabets; the native atlas
    -- still renders accented Latin correctly inside the game's UI.
    if IMAGES[active] and extended(translated) then
        local custom = native_font()
        if custom then
            custom.overlay(translated, x, y, r, g, b, a)
            return
        end
    end
    vise.ui.draw_text(x, y, translated, r, g, b, a)
end

return L

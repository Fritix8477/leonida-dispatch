-- Leonida Dispatch: the patrol HUD, top right. Slanted blades under a light bar, drawn by the game itself from one picture
-- (scripts/leonida_dispatch/hud/atlas.png, made by tools/build-hud.mjs): no overlay window, so nothing to pay in fluidity.
--   light bar  flashes with your lights, counts an offered call down, fills with your XP
--   plate      the ten-code of the situation
--   blade      the call, what to do next, the distance and an arrow that points there, the steps of the call
--   footer     unit, area, units with you, clock
-- On a quiet patrol only the light bar and the footer stay (V.hud_discreet). When the picture cannot be loaded the plain
-- card of hud.luau is drawn instead.
-- Part of leonida_dispatch.luau; the main script calls the returned function once with the helpers it needs.
local A = require("leonida_dispatch/affichage/hud_atlas")
local store = require("leonida_dispatch/technique/store")

return function(M: any)
    local C: any, V: any = M.C, M.V
    local plain_card = V.draw_unit
    local K, BW, LEDS, U = A.slope, A.column, A.leds, A.unit
    local PATH = "leonida_dispatch/hud/atlas.png"

    local BLUE, RED, AMBER, GREY = { 14, 104, 255, 1 }, { 226, 34, 46, 1 }, { 255, 174, 44, 1 }, { 74, 90, 112, 1 }
    local WHITE, SOFT, DIM, INK = { 255, 255, 255, 1 }, { 214, 221, 232, 1 }, { 150, 163, 182, 1 }, { 18, 20, 26, 1 }
    local TONES: { [string]: any } = { blue = BLUE, red = RED, amber = AMBER, grey = GREY }
    -- military service: olive camouflage blades (m_*) and olive instead of police blue
    local OLIVE = { 122, 150, 56, 1 }
    local prime, skin = BLUE, ""
    C.HUD_QUIET_S = 12 -- nothing new for this long on patrol: the blade slides away
    C.HUD_XP_S = 6
    C.HUD_FLASH_HZ = 2.4 -- one LED never flashes faster (photosensitivity: 3 a second is the limit)

    V.hud_discreet = store.get("hud_discreet") ~= false

    -- ---------------------------------------------------------------------------
    -- Pieces and letters of the picture
    -- ---------------------------------------------------------------------------
    local picture: any = nil
    local uv: { [string]: any } = {}
    for name, s in A.sprites do
        uv[name] = { s[1] / A.width, s[2] / A.height, (s[1] + s[3]) / A.width, (s[2] + s[4]) / A.height }
    end

    -- x, y = corner of the shape itself, not of its soft edge
    local function piece(name: string, x: number, y: number, col: any?, w: number?, h: number?)
        local s = A.sprites[name]
        local pad = s[5]
        V.UI.draw.image(picture, x - pad, y - pad, (w or (s[3] / U - pad * 2)) + pad * 2, (h or (s[4] / U - pad * 2)) + pad * 2,
            col or WHITE, uv[name])
    end

    -- a blade of any width: both slanted ends keep their shape, only the middle is stretched
    local function stretch(name: string, x: number, y: number, w: number, cut: number, cut_right: number)
        local s = A.sprites[name]
        local pad, h = s[5], s[4] / U
        local full = s[3] / U
        local function part(px: number, pw: number, from: number, to: number)
            V.UI.draw.image(picture, px, y - pad, pw, h, WHITE, { (s[1] + from * U) / A.width, s[2] / A.height,
                (s[1] + to * U) / A.width, (s[2] + s[4]) / A.height })
        end
        part(x - pad, cut, 0, cut)
        part(x - pad + cut, w + pad * 2 - cut - cut_right, cut, full - cut_right)
        part(x + w + pad - cut_right, cut_right, full - cut_right, full)
    end
    local function tag(x: number, y: number, w: number)
        stretch(skin .. "tag", x, y, w, 24, 24)
    end

    local function upper(code: number): number
        if (code >= 97 and code <= 122) or (code >= 224 and code <= 254 and code ~= 247) then
            return code - 32
        end
        return if code == 339 then 338 elseif code == 255 then 89 elseif code == 305 then 73
            elseif code == 287 or code == 351 then code - 1 else code
    end

    type Line = { glyphs: { any }, width: number }
    local lines: { [string]: Line | false } = {}
    local line_count = 0

    -- the letters of a translated text; false = a letter is missing (Chinese): the kit writes it
    -- ready = the text is translated already: looking a whole message up again costs thousands of steps
    local function letters(text: string, font: string, ready: boolean?): Line | false
        local words = if ready then text else V.locale.text(text)
        local key = font .. words
        local known = lines[key]
        if known ~= nil then
            return known
        end
        if line_count > 240 then -- distances and clocks change all the time
            lines, line_count = {}, 0
        end
        local set = A.fonts[font].glyphs
        local turkish = V.locale.current ~= nil and V.locale.current() == "tr" -- "i" keeps its dot as a capital
        local out: Line | false = { glyphs = {}, width = 0 }
        for _, ch in V.locale.characters(words) do
            local code = if font == "body" then ch[2] elseif turkish and ch[2] == 105 then 304 else upper(ch[2])
            local g = set[if code == 0xA0 or code == 0x202F then 32 else code]
            if g == nil then
                out = false
                break
            end
            local l = out :: Line
            table.insert(l.glyphs, g)
            l.width += g[7]
        end
        lines[key], line_count = out, line_count + 1
        return out
    end

    local function measure(text: string, cap: number, font: string): number
        local l = letters(text, font)
        if l == false then
            return V.UI.draw.measure(text, V.cap(cap, "condensed"), "condensed")
        end
        return (l :: Line).width * cap / A.fonts[font].cap
    end

    -- a translated text in lines no wider than `room`, in one pass over its letters, and the widest of them.
    -- nil: a letter is missing, or it takes more than `most` lines
    local function break_lines(words: string, cap: number, font: string, room: number, most: number): ({ string }?, number)
        local set, scale = A.fonts[font].glyphs, cap / A.fonts[font].cap
        local out, widest = {}, 0
        local line, line_w, word, word_w = "", 0, "", 0
        local space = set[32][7] * scale
        local function flush()
            if word == "" then
                return
            end
            if line ~= "" and line_w + space + word_w > room then
                table.insert(out, line)
                widest = math.max(widest, line_w)
                line, line_w = word, word_w
            elseif line ~= "" then
                line, line_w = line .. " " .. word, line_w + space + word_w
            else
                line, line_w = word, word_w
            end
            word, word_w = "", 0
        end
        for _, ch in V.locale.characters(words) do
            if ch[1] == " " or ch[1] == "\n" or ch[1] == "\t" then
                flush()
                if #out >= most then
                    return nil, 0
                end
            else
                local g = set[if ch[2] == 0xA0 or ch[2] == 0x202F then 32 else ch[2]]
                if g == nil then
                    return nil, 0
                end
                word, word_w = word .. ch[1], word_w + g[7] * scale
            end
        end
        flush()
        if line ~= "" then
            table.insert(out, line)
            widest = math.max(widest, line_w)
        end
        return out, widest
    end

    -- y = top of the capitals. Too long: a bit smaller first (down to 78 %), then cut with "..."
    local function write(text: string, x: number, y: number, cap: number, font: string, col: any?, align: string?, room: number?, ready: boolean?): number
        local l = letters(text, font, ready)
        if l == false then
            V.put(text, x, y, cap, "condensed", col or WHITE, align, room)
            return if room ~= nil then math.min(room, measure(text, cap, font)) else measure(text, cap, font)
        end
        local line = l :: Line
        local scale = cap / A.fonts[font].cap
        local width, limit = line.width * scale, math.huge
        if room ~= nil and width > room then
            local small = math.max(0.78, room / width)
            y += cap * (1 - small) / 2
            scale, cap, width = scale * small, cap * small, width * small
            if width > room + 0.5 then
                limit = room - A.fonts[font].glyphs[8230][7] * scale
                width = room
            end
        end
        local pen = x - (if align == "right" then width elseif align == "center" then width / 2 else 0)
        local base, from = y + cap, pen
        local Draw = V.UI.draw
        local function put(g: any)
            if g[3] > 0 then
                if g.uv == nil then -- once per letter: this runs for every letter of every frame
                    g.uv = { g[1] / A.width, g[2] / A.height, (g[1] + g[3]) / A.width, (g[2] + g[4]) / A.height }
                end
                Draw.image(picture, pen + g[5] * scale, base + g[6] * scale, g[3] * scale, g[4] * scale, col or WHITE, g.uv)
            end
            pen += g[7] * scale
        end
        for _, g in line.glyphs do
            if pen - from + g[7] * scale > limit then
                put(A.fonts[font].glyphs[8230])
                break
            end
            put(g)
        end
        return width
    end
    V.hud_write, V.hud_measure = write, measure

    -- a text in at most two lines, broken between words once per text
    local wraps: { [string]: { string } } = {}
    local wrap_count = 0
    local function wrap(text: string, cap: number, room: number): { string }
        local words = V.locale.text(text)
        local key = words .. room
        local known = wraps[key]
        if known ~= nil then
            return known
        end
        if wrap_count > 60 then
            wraps, wrap_count = {}, 0
        end
        local out = { words }
        if measure(words, cap, "body") > room then
            local first, rest = "", ""
            for word in string.gmatch(words, "%S+") do
                local longer = if first == "" then word else first .. " " .. word
                if rest == "" and (first == "" or measure(longer, cap, "body") <= room) then
                    first = longer
                else
                    rest = if rest == "" then word else rest .. " " .. word
                end
            end
            out = if rest == "" then { first } else { first, rest }
        end
        wraps[key], wrap_count = out, wrap_count + 1
        return out
    end

    -- ---------------------------------------------------------------------------
    -- What the plate says. Called with the HUD text four times a second (update_hud)
    -- ---------------------------------------------------------------------------
    function V.hud_state(h: any, me: string)
        local s = M.stop()
        local code, name, tone, step = "10-8", "DISPONIBLE", "blue", 0
        local function set(c: string, n: string, t: string, at: number)
            code, name, tone, step = c, n, t, at
        end
        local function aim(e: string?)
            if e ~= nil and M.valid(e) then
                local x, y = M.pos(e)
                if x ~= nil then
                    h.tx, h.ty = x, y
                end
            end
        end
        if s ~= nil then
            if s.stage == "pursuit" or s.stage == "foot_chase" then
                set("10-80", "POURSUITE", "red", 4)
            elseif s.stage == "armed_fight" or s.stage == "armed_run" then
                set("10-32", "SUSPECT ARME", "red", 4)
            elseif s.cuffed then
                set("10-15", "INTERPELLE", "blue", 5)
            else
                set("10-50", "CONTROLE", "blue", if s.stage == "stopped" then 4 else 3)
            end
            aim(s.vehicle)
        elseif V.shootout ~= nil then
            local f = V.shootout
            if f.phase == "search" then
                set("10-97", "SUR PLACE", "blue", 5)
                h.tx, h.ty = f.search_point.x, f.search_point.y
            else
                set("10-32", if f.phase == "fight" then "COUPS DE FEU" else "ARMES A FEU", "red", if f.phase == "fight" then 4 else 3)
                h.tx, h.ty = f.place.x, f.place.y
            end
        elseif V.scene ~= nil then
            set("10-97", "SUR PLACE", "blue", 4)
            h.tx, h.ty = V.scene.x, V.scene.y
        elseif V.respond ~= nil then
            set("10-51", "EN ROUTE", "blue", 2)
            h.tx, h.ty = V.respond.place.x, V.respond.place.y
        elseif M.offer() ~= nil then
            local left = math.max(0, M.offer_timer())
            set(tostring(math.ceil(left)), "APPEL", "amber", 1)
            h.countdown = left / C.CALLOUT_ACCEPT_S
            if V.offer_place ~= nil then
                h.tx, h.ty = V.offer_place.x, V.offer_place.y
            end
        elseif V.bolo ~= nil then
            set("10-29", "RECHERCHE", "amber", 0)
            h.head = "VEHICULE RECHERCHE"
            h.status, h.sub = V.bolo.clue, "Plaque " .. V.bolo.plate
            h.tx, h.ty = V.bolo.x, V.bolo.y
            h.dist = V.fmt_dist(V.place_dist(me, V.bolo))
        elseif h.prisoners > 0 then
            set("10-15", "DETENU", "blue", 0)
            h.head = "DETENU A BORD"
            h.status = "Rejoignez un commissariat ou demandez un transport"
        elseif V.radio_hold_dispatch then
            set("10-6", "OCCUPE", "grey", 0)
        end
        if (V.distress_t or 0) > 0 then
            code, name, tone = "10-78", "DETRESSE", "red"
        end
        h.code, h.code_name, h.tone, h.step = code, name, tone, step
        -- who is with you: icon and number
        local units = {}
        local function add(icon: string, n: number)
            if n > 0 then
                table.insert(units, { icon = icon, n = n })
            end
        end
        local cars = 0
        for _ in V.backups or {} do
            cars += 1
        end
        add("car", cars)
        add("heli", if V.air_support ~= nil then 1 else 0)
        local roles = { ems = 0, tow = 0, van = 0 }
        for _, sv in V.services or {} do
            for role in sv.units do
                roles[role] = (roles[role] or 0) + 1
            end
        end
        if V.scene ~= nil then
            for role in V.scene.units do
                roles[role] = (roles[role] or 0) + 1
            end
        end
        add("medic", roles.ems)
        add("tow", roles.tow)
        add("barrier", if V.roadblock ~= nil then 1 else 0)
        add("partner", if V.partner ~= nil then 1 else 0)
        add("cuffs", h.prisoners)
        h.units = units
        local ok_h, hour = pcall(vise.native.call, "CLOCK::GET_CLOCK_HOURS", "->i32")
        local ok_m, minute = pcall(vise.native.call, "CLOCK::GET_CLOCK_MINUTES", "->i32")
        h.clock = if ok_h and ok_m and type(hour) == "number" and type(minute) == "number"
            then string.format("%02d:%02d", hour, minute) else nil
    end

    -- which of the 24 arrows points from the officer to the target, seen from the camera
    local arrow = { t = -1.0, at = nil :: number? }
    local function arrow_index(h: any, now: number): number?
        if h.tx == nil or V.tick_me == nil then
            return nil
        end
        if now - arrow.t >= 0.05 or arrow.t > now then
            arrow.t, arrow.at = now, nil
            local x, y = M.pos(V.tick_me)
            local ok, _rx, _ry, yaw = pcall(vise.native.call, "CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2) -- radians
            if x ~= nil and ok and type(yaw) == "number" then
                local dx, dy = h.tx - x, h.ty - y
                local right = dx * math.cos(yaw) + dy * math.sin(yaw)
                local ahead = dy * math.cos(yaw) - dx * math.sin(yaw)
                arrow.at = math.floor(math.deg(math.atan2(right, ahead)) / 15 + 0.5) % 24
            end
        end
        return arrow.at
    end

    -- ---------------------------------------------------------------------------
    -- Drawing
    -- ---------------------------------------------------------------------------
    local look = { t = nil :: number?, open = 1.0, key = "", key_t = -math.huge, tile = "", tile_t = -math.huge,
        sum = nil :: string?, sum_t = -math.huge, xp = 0, gain = 0 }

    local function fade(col: any, a: number): any
        return { col[1], col[2], col[3], (col[4] or 1) * a }
    end

    -- LED i (1..LEDS): colour, or nil = dark
    local function led(h: any, i: number, now: number, xp_t: number): any
        local left = i <= LEDS / 2
        if h.countdown ~= nil then
            local lit = h.countdown * LEDS
            if i <= math.floor(lit) then
                return AMBER
            end
            return if i == math.floor(lit) + 1 and now % 0.8 < 0.45 then AMBER else nil
        end
        if h.tone ~= "red" and xp_t < C.HUD_XP_S then
            local full = if h.next_xp ~= nil and h.next_xp > 0 then math.clamp(h.xp / h.next_xp, 0, 1) else 1
            return if (i - 0.5) / LEDS <= full * math.clamp(xp_t / 0.7, 0, 1) then WHITE else nil
        end
        local beat = math.floor(now * C.HUD_FLASH_HZ * 2)
        if h.tone == "red" then -- both ends to the middle, crossing over
            local out = if left then i - 1 else LEDS - i
            return if (out // 2 + beat) % 2 == 0 then (if h.mil then (if (out // 2) % 2 == 0 then AMBER else RED) elseif left then BLUE else RED) else nil
        elseif V.lights_veh ~= nil and not h.mil then
            return if (beat % 2 == 0) == left then (if left then BLUE else RED) else nil
        end
        -- quiet: two LEDs breathe in the middle, one light runs across every few seconds
        local run = (now % 7) / 1.1 * (LEDS + 2)
        if math.abs(i - run) < 1.1 then
            return fade(prime, 0.95)
        end
        return if i == LEDS / 2 or i == LEDS / 2 + 1 then fade(prime, 0.55 + 0.25 * math.sin(now * 1.6)) else nil
    end

    local function draw_bar(h: any, x: number, y: number, now: number, xp_t: number, room: number)
        local cell = (BW - 12) / LEDS
        if room > 40 and (h.tone == "red" or (V.lights_veh ~= nil and not h.mil)) and h.countdown == nil then -- halo behind the bar
            for side = 1, 2 do
                local at = if side == 1 then 2 else LEDS - 1
                if h.tone == "red" or led(h, at, now, xp_t) ~= nil then
                    piece("glow", x + (if side == 1 then 10 else BW / 2 + 6), y - 24, fade(if side == 1 then (if h.mil then AMBER else BLUE) else RED, 0.75),
                        BW / 2 - 16, 64)
                end
            end
        end
        piece(skin .. "bar", x, y)
        for i = 1, LEDS do
            local col = led(h, i, now, xp_t)
            if col ~= nil and (room > 40 or i % 2 == 0) then
                piece("led", x + 6 + (i - 1) * cell + K * 4, y + 4, col)
            end
        end
    end

    local function draw_main(h: any, x: number, y: number, now: number, room: number, quiet_room: boolean)
        local tone = if h.tone == "blue" then prime else TONES[h.tone] or prime
        local ink = if h.tone == "amber" then INK else WHITE
        local edge = function(at: number): number -- left edge of the blade at this height
            return x + K * (88 - at)
        end
        piece(skin .. "main", x, y)
        local since = now - look.tile_t
        if since < 0.7 then
            piece("sweep", x + 110 + (BW - 200) * math.clamp(since / 0.7, 0, 1), y, fade(WHITE, 1 - since / 0.7))
        end
        piece("tile", x, y, if h.tone == "red" and now % 0.84 < 0.42 then { 168, 20, 32, 1 } else tone)
        piece("gloss", x, y)
        write(h.code, edge(30) + 53, y + 19, 23, "big", ink, "center", 92)
        write(h.code_name, edge(62) + 53, y + 56, 10.5, "small", ink, "center", 94)

        local left, width = 106 + 14, BW - 106 - 30
        local dist = if h.dist ~= nil then measure(h.dist, 14, "small") else 0
        local index = arrow_index(h, now)
        local side = if h.dist ~= nil or index ~= nil then math.max(dist, 24) + 12 else 0
        write(h.head or "EN PATROUILLE", edge(24) + left, y + 14, 19, "big", WHITE, nil, width)
        if h.dist ~= nil then
            write(h.dist, edge(64) + left + width, y + 57, 14, "small", WHITE, "right")
        end
        if index ~= nil then
            piece("arrow" .. index, edge(46) + left + width - 21, y + 33.5, tone)
        end
        if room >= 60 then
            local text = wrap(h.status, 11.5, width - side)
            local sub = h.sub
            if #text > 1 and sub ~= nil and (now - look.key_t) % 12 > 6 then
                text, sub = { sub }, nil -- a long instruction and the place take turns
            end
            write(text[1], edge(47) + left, y + 41, 11.5, "body", SOFT, nil, width - side)
            if text[2] ~= nil then
                write(text[2], edge(64) + left, y + 57, 11.5, "body", SOFT, nil, width - side)
            elseif sub ~= nil then
                write(sub, edge(64) + left, y + 57, 11.5, "body", DIM, nil, width - side)
            end
        end
        if h.step > 0 then -- the steps of a call: offered, on the way, there, at work, closing
            for i = 1, 5 do
                local col = if i < h.step then tone elseif i == h.step then fade(tone, 0.6 + 0.4 * math.abs(math.sin(now * 2.2)))
                    else { 255, 255, 255, 0.14 }
                piece("seg", edge(79) + left - 2 + (i - 1) * 63.6, y + 76, col)
            end
        elseif quiet_room and h.order ~= nil then
            local o = h.order
            write(o.text, edge(76) + left, y + 73, 9, "small", AMBER, nil, width - 40)
            write(string.format("%d / %d", o.done, o.goal), edge(76) + left + width, y + 73, 9, "small", WHITE, "right")
        end
    end

    local function draw_foot(h: any, x: number, y: number, xp_t: number)
        piece(skin .. "foot", x, y)
        local from, to = x + K * 15 + 16, x + BW + K * 15 - 16
        if xp_t < C.HUD_XP_S then
            local gain = if look.gain ~= 0 then string.format("%s%d XP", if look.gain > 0 then "+" else "", look.gain) else h.rank
            write(gain, from, y + 9.5, 11, "small", if look.gain < 0 then AMBER else WHITE)
            write((if h.next_xp ~= nil then string.format("%d / %d XP", h.xp, h.next_xp) else string.format("%d XP", h.xp))
                .. (if h.mil then "" else "  ·  " .. V.money(h.pay or 0) .. "  ·  REP " .. tostring(h.rep or 50)), to, y + 9.5, 10, "small", SOFT, "right")
            return
        end
        if h.clock ~= nil then
            to -= write(h.clock, to, y + 9.5, 10.5, "small", WHITE, "right") + 12
        end
        for i = #h.units, 1, -1 do
            local u = h.units[i]
            if u.n > 1 then
                to -= write(tostring(u.n), to, y + 9.5, 10.5, "small", WHITE, "right") + 3
            end
            piece("i_" .. u.icon, to - 17, y + 6.5, SOFT, 17, 17)
            to -= 17 + 9
        end
        piece(if h.mil then "i_jet" else "i_shield", from - 2, y + 6.5, if h.tone == "red" then RED else prime, 17, 17)
        from += 21
        from += write(if h.mil then "FAUCON 1-1" else "UNITE 1-4", from, y + 9.5, 10.5, "small", WHITE) + 9
        if to - from > 60 then
            piece("tick", from, y + 8, prime)
            write(h.area or "LEONIDA", from + 15, y + 9.5, 10.5, "small", DIM, nil, to - from - 18)
        end
    end

    -- buttons on their own small blades, right under the footer; returns the room they took
    local function draw_prompts(list: { any }, right: (number) -> number, y: number): number
        local widths = {}
        for i, p in list do
            widths[i] = V.draw_prompt({ key = p.key, label = "" }, 0, 0, 24, true) + measure(p.label, 11.5, "body") + 34
        end
        local one_line = #list == 2 and widths[1] + widths[2] - 4 <= BW + 14
        local edge = right(y)
        for i = #list, 1, -1 do -- the first one ends up on the left
            local row = if one_line or #list == 1 then y else y + (i - 1) * 38
            if not one_line then
                edge = right(row)
            end
            local w = widths[i]
            local x = edge - w
            tag(x, row, w)
            local bw = V.draw_prompt({ key = list[i].key, label = "" }, x + 17, row + 5, 24)
            write(list[i].label, x + 17 + bw, row + 11.5, 11.5, "body", WHITE)
            edge = x + K * 34 - 3
        end
        return if one_line or #list < 2 then 38 else 76
    end

    local function draw_blades()
        local h = V.hud
        V.unit_bottom = nil
        if h == nil or h.code == nil or V.show ~= nil or not M.show_hud() then
            look.t, look.sum = nil, nil
            return
        end
        prime, skin = if h.mil then OLIVE else BLUE, if h.mil then "m_" else ""
        local Draw = V.UI.draw
        local now = M.clock_s()
        local dt = math.clamp(now - (look.t or now), 0, 0.1)
        if look.t == nil then
            look.open, look.key_t, look.tile_t = 1, now, now -- just on duty: everything is shown for a while
        end
        look.t = now

        local sum = h.xp .. "/" .. tostring(h.pay) .. "/" .. tostring(h.rep)
        if sum ~= look.sum then
            look.gain = if look.sum ~= nil then h.xp - look.xp else 0
            look.sum, look.sum_t, look.xp = sum, now, h.xp
        end
        local plate = if h.countdown ~= nil then "offer" else h.code
        if plate ~= look.tile then
            look.tile, look.tile_t = plate, now
        end
        local order = h.order
        local key = plate .. (h.head or "") .. h.status .. (if order ~= nil then order.text .. order.done else "")
        if key ~= look.key then
            look.key, look.key_t = key, now
        end
        local xp_t = now - look.sum_t

        -- quiet patrol: the blade slides out to the right, the footer moves up
        local quiet = V.hud_discreet and h.step == 0 and h.tone ~= "red" and V.bolo == nil and V.cop_near == nil
            and now - look.key_t > C.HUD_QUIET_S and xp_t > C.HUD_XP_S
        local goal = if quiet then 0 else 1
        look.open += (goal - look.open) * math.min(1, dt * 8)
        if math.abs(goal - look.open) < 0.01 then
            look.open = goal
        end
        local open = look.open

        -- a document or a message is up as well: the game drops what is over ~360 pieces a frame, so the extras wait
        local compact = V.card ~= nil or V.toast_active()
        local left = C.UNIT_PIECES - Draw.count()
        local y0 = 34
        local right = function(y: number): number -- right edge of a blade that starts at this height
            return Draw.width() - 40 - K * (y - y0)
        end
        local y = y0
        draw_bar(h, right(y) - BW - K * 16, y, now, xp_t, if compact then left - 130 else left)
        y += 20
        if open > 0.02 then
            Draw.set_alpha(open)
            draw_main(h, right(y) - BW - K * 88 + (1 - open) * 46, y, now, left - 70, not compact)
            Draw.set_alpha(1)
        end
        y += 92 * open
        if C.UNIT_PIECES - Draw.count() > 45 then
            draw_foot(h, right(y) - BW - K * 30, y, xp_t)
        end
        y += 34
        -- "open the radio" goes away with the blade, everything you can do right now stays
        local list = {}
        if h.prompt ~= nil and (open > 0.6 or h.prompt.key ~= "radio") then
            table.insert(list, h.prompt)
        end
        if h.prompt2 ~= nil and (not compact or h.prompt2.key == "command") then
            table.insert(list, h.prompt2)
        end
        while #list > 0 and C.UNIT_PIECES - Draw.count() < 34 * #list do
            table.remove(list)
        end
        if #list > 0 then
            y += draw_prompts(list, right, y)
        end
        V.unit_bottom = y
    end

    local function ready(): boolean
        if picture == nil and V.UI ~= nil then
            picture = V.UI.draw.picture(PATH, "ld_hud_atlas") or false
            M.log("hud: atlas " .. (if picture then "loaded" else "not loaded, plain card"))
        end
        return picture and V.UI.draw.backend() ~= "overlay" -- the kit's overlay cannot cut pieces out of a picture
    end
    -- for the messages (affichage/notifications.luau)
    V.hud_kit = { ready = ready, piece = piece, stretch = stretch, write = write, measure = measure, prompts = draw_prompts,
        break_lines = break_lines,
        slope = K, sprites = A.sprites, blue = BLUE, olive = OLIVE, red = RED, amber = AMBER, soft = SOFT, dim = DIM, white = WHITE }

    -- size and corner chosen by the player: every piece of the HUD is drawn smaller or bigger, somewhere else
    V.hud_sizes = { 1, 1.15, 0.7, 0.85 }
    C.HUD_PLACES = { right = "HAUT DROITE", left = "HAUT GAUCHE", low = "BAS DROITE" }
    local NEXT = { right = "left", left = "low", low = "right" }
    V.hud_size = if table.find(V.hud_sizes, store.get("hud_size")) ~= nil then store.get("hud_size") else 1
    V.hud_place = if C.HUD_PLACES[store.get("hud_place") or ""] ~= nil then store.get("hud_place") else "right"
    function V.hud_next(what: string): string
        if what == "hud_size" then
            V.hud_size = V.hud_sizes[table.find(V.hud_sizes, V.hud_size) % #V.hud_sizes + 1]
        else
            V.hud_place = NEXT[V.hud_place]
        end
        store.set(what, V[what])
        return "Parametre enregistre."
    end

    local LEFT_PART = 40 + BW + 50 -- the blades with their slant, from the right edge of the screen
    local DEEP = 262 -- the lowest line the HUD and its buttons reach
    local function placed(draw: () -> ())
        local k, place = V.hud_size, V.hud_place
        if k == 1 and place == "right" then
            draw()
            return
        end
        local Draw = V.UI.draw
        local W = Draw.width()
        local from = if place == "left" then W - LEFT_PART else W
        local to = if place == "left" then 20 else W
        local down = if place == "low" then Draw.height() - 20 - DEEP * k else 0
        local real, inside = {}, false
        -- the kit draws some pieces with others: only the outer call is moved
        local function outer(name: string, move: (any, ...any) -> ...any)
            local fn = Draw[name]
            real[name] = fn
            Draw[name] = function(...)
                if inside then return fn(...) end
                inside = true
                local a, b = move(fn, ...)
                inside = false
                return a, b
            end
        end
        for _, name in { "image", "icon", "shape" } do
            outer(name, function(fn, what, x, y, w, h, ...) return fn(what, to + (x - from) * k, down + y * k, w * k, h * k, ...) end)
        end
        outer("rect", function(fn, x, y, w, h, ...) return fn(to + (x - from) * k, down + y * k, w * k, h * k, ...) end)
        outer("round_rect", function(fn, x, y, w, h, r, c) return fn(to + (x - from) * k, down + y * k, w * k, h * k, r * k, c) end)
        outer("text", function(fn, text, x, y, opts)
            local o = table.clone(opts or {})
            o.size = (o.size or 24) * k
            for _, key in { "max_width", "tracking", "wrap", "line_gap" } do
                if o[key] ~= nil then o[key] *= k end
            end
            local w, h = fn(text, to + (x - from) * k, down + y * k, o)
            return w / k, h / k
        end)
        local ok, err = pcall(draw)
        for name, fn in real do Draw[name] = fn end
        V.unit_bottom = if place == "right" and V.unit_bottom ~= nil then V.unit_bottom * k else nil -- a document goes under it
        if not ok then error(err, 0) end
    end

    function V.draw_unit()
        if ready() then
            local ok, err = pcall(placed, draw_blades)
            if ok then
                return
            end
            V.UI.draw.set_alpha(1)
            picture = false -- an error here must not take the radio and the messages down with it
            M.log("hud: plain card from now on: " .. tostring(err))
        end
        placed(plain_card)
    end
end

-- Leonida Patrol: patrol HUD, messages and screen markers (drawn by the UI kit).
-- Part of leonida_patrol.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.

type Toast = any
type Station = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log = M.log
    local toasts = M.toasts

    -- ---------------------------------------------------------------------------
    -- Patrol HUD, layout A (user pick 2026-12-11): no boxes, the game's own
    -- condensed capitals over a soft dark blur. Top left: duty block; bottom
    -- centre: the newest message. Drawn by the UI kit on the tick (V.kit_hud),
    -- in the game's font. Our own overlay fonts (vise.ui.load_font) are NOT used:
    -- in game they drew as blue/white blocks (2026-12-11).
    -- ---------------------------------------------------------------------------
    C.HUD_BLUE = { 84, 136, 255, 1 }
    C.HUD_RED = { 255, 110, 110, 1 }
    C.HUD_GREY = { 200, 206, 218, 1 }
    V.hud_failed = false
    V.kit_hud_on = false

    C.HUD_SOFT = { 230, 234, 242, 1 } -- second-level text: near white, readable over bright sky
    C.HUD_CHIP_BLUE = { 47, 95, 208, 1 }
    C.HUD_CHIP_RED = { 198, 40, 40, 1 }
    C.PAD_ICON = {
        LB = "btn_lb", RB = "btn_rb", L3 = "btn_l3", X = "btn_x",
        ["D-pad Left"] = "btn_dpad_left", ["D-pad Right"] = "btn_dpad_right",
        ["D-pad Up"] = "btn_dpad_up", ["D-pad Down"] = "btn_dpad_down",
    }

    -- A filled label ("ON DUTY", "PURSUIT", "DISPATCH"): the state is in the word,
    -- not only in the colour. Returns its width; dry = only measure.
    function V.draw_chip(text: string, x: number, y: number, cap: number, bg: any, dot: boolean, dry: boolean?): number
        local UI = V.UI
        local Draw = UI.draw
        local size = Draw.cap_size(cap, "condensed")
        local padx = cap * 0.75
        local dw = if dot then cap else 0
        local w = padx * 2 + dw + Draw.measure(text, size, "condensed", 1.4)
        if not dry then
            local h = cap * 2
            Draw.round_rect(x, y, w, h, cap * 0.25, bg)
            if dot then
                local d = cap * 0.55
                Draw.shape("circle", x + padx, y + (h - d) / 2, d, d, { 255, 255, 255, 1 })
            end
            UI.text(text, x + padx + dw, y + cap * 0.5, { size = size, face = "condensed", capline = true, tracking = 1.4 })
        end
        return w
    end

    -- A control hint: the game's own controller buttons (or the key on a white
    -- cap), then what it does. hb = button height. Returns its width; dry = only measure.
    function V.draw_prompt(p: any, x: number, y: number, hb: number, dry: boolean?): number
        local UI = V.UI
        local Draw = UI.draw
        local c = C.CONTROLS[p.key]
        if c == nil then
            return 0
        end
        local cap = hb * 0.5
        local ty = y + (hb - cap) / 2
        local cx = x
        local icons: { string }? = nil
        if V.pad then
            local list: { string } = {}
            for part in string.gmatch(c[2], "[^+]+") do
                local name = C.PAD_ICON[(string.gsub(part, "^%s*(.-)%s*$", "%1"))]
                if name == nil or not Draw.has_icon(name) then
                    list = {}
                    break
                end
                table.insert(list, name)
            end
            if #list > 0 then
                icons = list
            end
        end
        if icons ~= nil then
            local psize = Draw.cap_size(cap, "bold")
            for i, name in icons do
                if i > 1 then
                    if not dry then
                        UI.text("+", cx + cap * 0.3, ty, { size = psize, face = "bold", capline = true })
                    end
                    cx += cap * 0.6 + Draw.measure("+", psize, "bold")
                end
                local w, h = Draw.button_size(name, hb)
                if not dry then
                    Draw.icon(name, cx, y + (hb - h) / 2, w, h)
                end
                cx += w
            end
        else
            local key = if V.pad then c[2] else c[1]
            local ks = Draw.cap_size(cap * 0.9, "bold")
            local kw = Draw.measure(key, ks, "bold") + cap * 1.4
            if not dry then
                Draw.round_rect(cx, y, kw, hb, hb * 0.2, { 245, 245, 245, 1 })
                UI.text(key, cx + kw / 2, y + (hb - cap * 0.9) / 2, { size = ks, face = "bold", capline = true,
                    align = "center", color = { 20, 22, 28, 1 } })
            end
            cx += kw
        end
        cx += cap * 0.8
        local ls = Draw.cap_size(cap, "bold")
        if not dry then
            UI.text(p.label, cx, ty, { size = ls, face = "bold", capline = true })
        end
        return cx + Draw.measure(p.label, ls, "bold") - x
    end

    -- A dark band behind HUD text, so it reads over a bright sky. "right": solid
    -- from x, fading out to the right; "mid": fading out to both sides. Top and
    -- bottom fade out in steps (the kit has no 2-D soft edge that keeps its shape:
    -- the round "soft" shape left a dark blot beside the text, 2026-12-11).
    function V.draw_shade(mode: string, x: number, w: number, top: number, bottom: number, a: number)
        local Draw = V.UI.draw
        local function band(y: number, h: number, al: number)
            local c = { 6, 8, 12, al }
            if mode == "right" then
                local solid = w * 0.4
                Draw.rect(x, y, solid, h, c)
                Draw.shape("fade_right", x + solid, y, w - solid, h, c)
            else
                Draw.shape("fade_mid", x, y, w, h, c)
            end
        end
        local steps = 3 -- every band is up to 2 pieces of the ~360 a frame
        local sh = 66 / steps
        band(top, bottom - top, a)
        for i = 1, steps do
            local al = a * (1 - i / (steps + 1))
            band(top - i * sh, sh, al)
            band(bottom + (i - 1) * sh, sh, al)
        end
    end

    -- Patrol HUD, "call first" (user OK 2026-12-11, made with the ui-ux-pro-max
    -- rules): the active call is the headline, ON DUTY a small chip, every text at
    -- least cap 12 in near white, alerts carry a word, the next step and its button
    -- are always shown.
    function V.draw_hud_a()
        local UI = V.UI
        local Draw = UI.draw
        local white = UI.look.colors.text
        local function cond(cap: number): number
            return Draw.cap_size(cap, "condensed")
        end
        local h = V.hud
        local compact = V.card ~= nil -- the card needs the sprites: short block during a stop
        if h ~= nil and M.show_hud() then
            local x, y = 52, 96
            local bh = 28 + 18 + 26 + (if h.sub ~= nil then 28 else 0) + 30 + (if h.prompt ~= nil then 44 else 0)
                + (if h.prompt2 ~= nil then 40 else 0) + (if h.partner ~= nil then 26 else 0)
                + (if compact then 0 else 64 + (if h.prisoners > 0 then 26 else 0))
            V.draw_shade("right", 0, 900, y - 24, y + bh, 0.62)
            local cx = x
            cx += V.draw_chip("ON DUTY", cx, y, 13, C.HUD_CHIP_BLUE, true) + 10
            if h.alert_text ~= nil then
                cx += V.draw_chip(h.alert_text, cx, y, 13, C.HUD_CHIP_RED, false) + 10
            end
            UI.text(string.upper(h.rank) .. "  ·  " .. (h.area or "LEONIDA"), cx + 2, y + 6.5,
                { size = cond(13), face = "condensed", capline = true, tracking = 1.4, color = C.HUD_SOFT,
                    max_width = math.max(60, 600 - (cx - x)) })
            local ly = y + 26 + 20
            UI.text(h.head or "ON PATROL", x, ly, { size = cond(26), face = "condensed", capline = true, tracking = 0.6,
                max_width = 600 })
            ly += 26 + 16
            if h.sub ~= nil then
                UI.text(h.sub, x, ly, { size = Draw.cap_size(14, "plain"), capline = true, color = C.HUD_SOFT, max_width = 600 })
                ly += 14 + 14
            end
            Draw.shape("chevron_right", x - 5, ly - 4, 22, 22, white)
            UI.text(h.status, x + 22, ly, { size = Draw.cap_size(14, "bold"), face = "bold", capline = true, max_width = 578 })
            ly += 14 + 16
            if h.prompt ~= nil then
                V.draw_prompt(h.prompt, x, ly, 28)
                ly += 28 + 16
            end
            if h.prompt2 ~= nil then
                V.draw_prompt(h.prompt2, x, ly - 4, 24)
                ly += 24 + 16
            end
            if not compact then
                ly += 6
                local frac = if h.next_xp ~= nil and h.next_xp > 0 then math.clamp(h.xp / h.next_xp, 0, 1) else 1
                Draw.round_rect(x, ly + 3, 220, 6, 3, { 255, 255, 255, 0.3 })
                Draw.round_rect(x, ly + 3, math.max(6, 220 * frac), 6, 3, white)
                UI.text(if h.next_xp ~= nil then string.format("%d / %d XP", h.xp, h.next_xp) else string.format("%d XP", h.xp),
                    x + 236, ly, { size = cond(12), face = "condensed", capline = true, tracking = 1.2, color = C.HUD_SOFT })
                ly += 12 + 16
                UI.text(string.format("$%d  ·  REP %d  ·  %d ARRESTS  ·  %d CITATIONS  ·  %d PURSUITS", h.pay or 0, h.rep or 50, h.arrests, h.citations, h.pursuits),
                    x, ly, { size = cond(13), face = "condensed", capline = true, tracking = 1.2, color = C.HUD_SOFT })
                if h.prisoners > 0 then
                    ly += 13 + 14
                    UI.text(string.format("%d IN CUSTODY", h.prisoners), x, ly,
                        { size = cond(13), face = "condensed", capline = true, tracking = 1.2, color = C.HUD_SOFT })
                end
                ly += 13 + 14
            end
            if h.partner ~= nil then
                UI.text("PARTNER  ·  " .. h.partner, x, ly, { size = cond(13), face = "condensed", capline = true,
                    tracking = 1.2, color = C.HUD_SOFT, max_width = 600 })
            end
        end
        V.draw_toast()
    end

    -- The newest message that is still up, lower third: kicker chip, headline,
    -- body, and the button that answers it. Fades in 0.22 s, out 0.18 s.
    function V.draw_toast()
        if V.show ~= nil then
            return -- the showroom owns the lower screen
        end
        local t: Toast? = nil
        for _, c in toasts do
            if c.expires > M.clock_s() then
                t = c
                break
            end
        end
        if t == nil then
            return
        end
        local UI = V.UI
        local Draw = UI.draw
        local kicker, head = string.match(t.title, "^(%u[%u ]*):%s*(.+)$")
        if kicker == nil or head == nil then
            kicker, head = "LEONIDA PATROL", t.title
        end
        local red = kicker == "DISPATCH" or kicker == "PURSUIT" or string.find(head, "PURSUIT") ~= nil
            or string.find(head, "WARRANT") ~= nil
        local a_in = math.clamp((M.clock_s() - (t.born or 0)) / 0.22, 0, 1)
        local al = math.min(a_in, math.clamp((t.expires - M.clock_s()) / 0.18, 0, 1))
        local bcap = 15
        local bsize = Draw.cap_size(bcap, "plain")
        local lines = {}
        local line = ""
        for word in string.gmatch(table.concat(t.lines, " "), "%S+") do
            local try = if line == "" then word else line .. " " .. word
            if line ~= "" and Draw.measure(try, bsize, "plain") > 860 then
                table.insert(lines, line)
                line = word
            else
                line = try
            end
        end
        if line ~= "" then
            table.insert(lines, line)
        end
        local step = 28
        local hb = 28
        local total = 28 + 16 + 26 + (if #lines > 0 then 18 + (#lines - 1) * step + bcap else 0)
            + (if t.prompt ~= nil then 18 + hb else 0)
        local cx = Draw.width() / 2
        local top = Draw.height() - 150 - total + (1 - a_in) * 12
        Draw.set_alpha(al)
        V.draw_shade("mid", cx - 760, 1520, top - 20, top + total + 20, 0.66)
        local kcol = if red then C.HUD_CHIP_RED else C.HUD_CHIP_BLUE
        local kw = V.draw_chip(kicker, 0, 0, 14, kcol, false, true)
        V.draw_chip(kicker, cx - kw / 2, top, 14, kcol, false)
        local y = top + 28 + 16
        UI.text(string.upper(head), cx, y, { size = Draw.cap_size(26, "condensed"), face = "condensed", capline = true,
            tracking = 0.8, align = "center", max_width = 1200 })
        y += 26
        if #lines > 0 then
            y += 18
            for i, ln in lines do
                UI.text(ln, cx, y + (i - 1) * step, { size = bsize, capline = true, align = "center", color = C.HUD_SOFT })
            end
            y += (#lines - 1) * step + bcap
        end
        if t.prompt ~= nil then
            local pw = V.draw_prompt(t.prompt, 0, 0, hb, true)
            V.draw_prompt(t.prompt, cx - pw / 2, y + 18, hb)
        end
        Draw.set_alpha(1)
    end

    -- Station and suspect labels in the game's font (the station picture itself
    -- stays on the overlay). The suspect gets a shape (down triangle), not only red.
    function V.draw_marker_label(text: string, x: number, y: number)
        local UI = V.UI
        local Draw = UI.draw
        local size = Draw.cap_size(12, "condensed")
        local w = Draw.measure(text, size, "condensed", 1.2) + 18
        Draw.round_rect(x - w / 2, y, w, 26, 4, { 8, 10, 14, 0.82 })
        UI.text(text, x, y + 7, { size = size, face = "condensed", capline = true, tracking = 1.2, align = "center" })
    end

    function V.draw_markers()
        local Draw = V.UI.draw
        local W, H = Draw.width(), Draw.height()
        for _, icon in M.icon_draws() do
            if icon.fx ~= nil and icon.fy ~= nil and icon.klabel ~= nil then
                V.draw_marker_label(icon.klabel, icon.fx * W, icon.fy * H + 4)
            end
        end
        local sd = V.suspect_draw
        if sd ~= nil and sd.fx ~= nil then
            local x, y = sd.fx * W, sd.fy * H
            Draw.shape("tri_down", x - 17, y - 36, 34, 32, { 255, 255, 255, 1 })
            -- red for the suspect, yellow for a call location to drive to
            Draw.shape("tri_down", x - 12, y - 33, 24, 23, if sd.call then { 240, 190, 40, 1 } else { 227, 52, 47, 1 })
            V.draw_marker_label(sd.klabel, x, y + 2)
        end
    end

    -- runs inside V.UI.tick (registered once); nothing on loading screens / fades
    function V.kit_hud(_dt: number)
        if V.UI == nil or V.hud_failed or V.UI.busy() or V.screen_shown == false then
            return -- loading screen or stop page
        end
        local ok, err = pcall(function()
            V.draw_markers()
            V.draw_doc()
            if V.draw_radar ~= nil then
                V.draw_radar()
            end
            V.draw_hud_a()
            if V.draw_showroom_kit ~= nil then
                V.draw_showroom_kit()
            end
        end)
        if not ok then
            V.UI.draw.set_alpha(1)
            V.hud_failed = true
            log("game-look HUD failed, old boxes from now on: " .. tostring(err))
        end
    end
end

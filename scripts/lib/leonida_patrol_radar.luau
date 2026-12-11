-- Leonida Patrol: patrol radar (top right) and random events (user wish 2026-12-11, untested).
-- Radar: on duty in a car it shows the patrol car's speed, the speed of the car right ahead
-- (same lane, up to 70 m) and its tag. No tag native is verified, so each car gets a made-up tag
-- that stays the same for that car (V.plate_of) and is the one the stop's record uses later.
-- Random events: every 50-120 s, while nothing else is going on, a traffic car near you starts
-- driving badly (red light runner, speeder, weaving driver): wander task with the aggressive style
-- (V.ai group "event", an error switches it off). A yellow marker follows it. Pull it over and the
-- stop is justified (+XP, the matching offence on the ticket).
-- Speeds are shown in mph. The speed limit is unknown, so a car over
-- C.RADAR_FAST_KMH is shown red.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, is_dead = M.log, M.hint, M.call, M.valid, M.is_dead
    local pos, speed, rand_int, pick = M.pos, M.speed, M.rand_int, M.pick
    local driver_of, vehicle_of, dist_between = M.driver_of, M.vehicle_of, M.dist_between
    local follow_blip, move_blip, remove_blip = M.follow_blip, M.move_blip, M.remove_blip

    C.RADAR_RANGE_M = 70
    C.RADAR_LANE_M = 2.8
    C.RADAR_FAST_KMH = 60 -- mph
    C.EVENT_MIN_S = 50
    C.EVENT_MAX_S = 120
    C.EVENT_LIFE_S = 100
    C.EVENT_GONE_M = 180

    V.radar = { own = 0.0, tgt = nil :: any, t = 0.0, show = false, blink = 0.0, fast = 0.0, fast_t = 0.0, fast_h = nil :: any }
    V.plates = {} :: { [string]: string }
    V.plate_count = 0

    -- one stable tag per car handle
    function V.plate_of(veh: string): string
        local p = V.plates[veh]
        if p == nil then
            if V.plate_count > 300 then
                V.plates, V.plate_count = {}, 0
            end
            p = V.make_plate()
            V.plates[veh] = p
            V.plate_count += 1
        end
        return p
    end

    local function kmh(h: string): number
        return speed(h) * 2.23694 -- mph
    end

    function V.update_radar(me: string, dt: number)
        local R = V.radar
        local mine = if M.on_duty() then vehicle_of(me) else nil
        if mine == nil then
            R.show, R.tgt = false, nil
            return
        end
        R.show = true
        R.blink = (R.blink + dt) % 1.0
        R.own = kmh(mine)
        local tg = R.tgt
        if tg ~= nil then
            if not valid(tg.h) then
                R.tgt = nil
            else
                tg.kmh = kmh(tg.h)
                if R.fast_h ~= tg.h then
                    R.fast_h, R.fast = tg.h, 0.0
                end
                if tg.kmh > R.fast then
                    R.fast = tg.kmh
                end
                R.fast_t = 8.0
            end
        elseif R.fast_t > 0 then
            R.fast_t -= dt
            if R.fast_t <= 0 then
                R.fast, R.fast_h = 0.0, nil
            end
        end
        R.t -= dt
        if R.t > 0 then
            return
        end
        R.t = 0.25
        local mx, my = pos(mine)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", mine)
        if mx == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then
            R.tgt = nil
            return
        end
        local best: any = nil
        for _, h in M.nearby_vehicles(me) do
            if h ~= mine and valid(h) then
                local x, y = pos(h)
                if x ~= nil then
                    local dx, dy = (x :: number) - (mx :: number), (y :: number) - (my :: number)
                    local along = dx * (fx :: number) + dy * (fy :: number)
                    local side = math.abs(dx * (fy :: number) - dy * (fx :: number))
                    if along > 3 and along < C.RADAR_RANGE_M and side < C.RADAR_LANE_M
                        and (best == nil or along < best.d) then
                        best = { h = h, d = along }
                    end
                end
            end
        end
        if best == nil then
            R.tgt = nil
        else
            local tag = V.plate_of(best.h)
            local st = M.stop()
            if st ~= nil and st.vehicle == best.h then
                tag = st.record.plate
                V.plates[best.h] = tag
            end
            R.tgt = { h = best.h, d = best.d, kmh = kmh(best.h), plate = tag }
        end
    end

    -- seven-segment digits (a b c d e f g), like a police dual radar
    local SEG = { [0] = "abcdef", [1] = "bc", [2] = "abdeg", [3] = "abcdg", [4] = "bcfg", [5] = "acdfg",
        [6] = "acdefg", [7] = "abc", [8] = "abcdefg", [9] = "abcdfg" }

    local function digit(Draw: any, x: number, y: number, w: number, h: number, t: number, n: number, col: any)
        local on = SEG[n]
        local hv = (h - 3 * t) / 2
        for k = 1, #on do
            local c = string.sub(on, k, k)
            if c == "a" then Draw.rect(x + t, y, w - 2 * t, t, col)
            elseif c == "d" then Draw.rect(x + t, y + h - t, w - 2 * t, t, col)
            elseif c == "g" then Draw.rect(x + t, y + (h - t) / 2, w - 2 * t, t, col)
            elseif c == "f" then Draw.rect(x, y + t, t, hv, col)
            elseif c == "b" then Draw.rect(x + w - t, y + t, t, hv, col)
            elseif c == "e" then Draw.rect(x, y + (h + t) / 2, t, hv, col)
            else Draw.rect(x + w - t, y + (h + t) / 2, t, hv, col) end
        end
    end

    -- a 3-digit window with unlit ghost segments, a soft glow and lit digits; value nil shows dashes
    local function window(Draw: any, x: number, y: number, value: number?, col: any, ghost: boolean)
        local w, h, t, gap = 30, 52, 6, 8
        local WH = h + 16
        Draw.rect(x, y, 122, WH, { 3, 3, 5, 1 })
        Draw.rect(x, y, 122, 2, { 0, 0, 0, 1 }) -- inner shadow, top
        Draw.rect(x, y + WH - 1, 122, 1, { 52, 56, 66, 1 }) -- glass edge, bottom
        local dx, dy = x + 8, y + 8
        local dim = { col[1] * 0.16, col[2] * 0.16, col[3] * 0.16, 1 }
        if ghost then
            for k = 0, 2 do
                digit(Draw, dx + k * (w + gap), dy, w, h, t, 8, dim)
            end
        end
        if value == nil then
            for k = 0, 2 do
                Draw.rect(dx + k * (w + gap) + 6, dy + (h - t) / 2, w - 12, t, col)
            end
            return
        end
        Draw.rect(x + 3, y + 3, 116, WH - 6, { col[1], col[2], col[3], 0.07 }) -- glow
        local v = math.clamp(math.floor(value + 0.5), 0, 999)
        local ds = { math.floor(v / 100), math.floor(v / 10) % 10, v % 10 }
        for k = 1, 3 do
            local lead = (k == 1 and v < 100) or (k == 2 and v < 10)
            if not lead then
                digit(Draw, dx + (k - 1) * (w + gap), dy, w, h, t, ds[k], col)
            end
        end
    end

    -- a small round lamp
    local function lamp(Draw: any, x: number, y: number, on: boolean, col: any)
        Draw.shape("circle", x, y, 12, 12, { 30, 32, 38, 1 })
        Draw.shape("circle", x + 2, y + 2, 8, 8, if on then col else { col[1] * 0.22, col[2] * 0.22, col[3] * 0.22, 1 })
    end

    -- top right, drawn by the UI kit (called from V.kit_hud)
    function V.draw_radar()
        local R = V.radar
        if not R.show or V.UI == nil or not M.on_duty() then
            return
        end
        local UI = V.UI
        local Draw = UI.draw
        local W, H = 430, 138
        local x, y = Draw.width() - W - 56, 30
        local cond = function(cap: number): number
            return Draw.cap_size(cap, "condensed")
        end
        local green, red, amber = { 70, 240, 100, 1 }, { 255, 64, 52, 1 }, { 255, 190, 60, 1 }
        local tg = R.tgt
        local fast = tg ~= nil and tg.kmh > C.RADAR_FAST_KMH
        local ghost = V.card == nil -- the kit draws about 360 pieces a frame: no ghosts while a card is up
        -- housing: bezel, brushed top edge, black body
        Draw.rect(x - 3, y - 3, W + 6, H + 6, { 58, 62, 72, 1 })
        Draw.rect(x - 3, y - 3, W + 6, 2, { 120, 126, 140, 1 })
        Draw.rect(x, y, W, H, { 15, 16, 20, 0.97 })
        Draw.rect(x, y + 26, W, 1, { 40, 43, 52, 1 })
        -- header: lamps and name on the left, the tag as a small plate on the right
        lamp(Draw, x + 14, y + 7, tg ~= nil, green)
        lamp(Draw, x + 32, y + 7, fast and R.blink < 0.5, red)
        UI.text("DUAL RADAR", x + 54, y + 8, { size = cond(11), face = "condensed", capline = true, tracking = 2.0, color = C.HUD_GREY })
        if tg ~= nil then
            local ptxt = tg.plate
            local pw = 108
            local px = x + W - pw - 14
            Draw.rect(px, y + 3, pw, 20, { 236, 232, 214, 1 })
            Draw.rect(px, y + 3, pw, 5, { 31, 79, 140, 1 })
            UI.text(ptxt, px + pw / 2, y + 9, { size = cond(11), face = "bold", capline = true, tracking = 1.4, align = "center", color = { 24, 28, 40, 1 } })
            UI.text(string.format("%d M", math.floor(tg.d + 0.5)), px - 10, y + 8,
                { size = cond(11), face = "condensed", capline = true, tracking = 1.2, align = "right", color = C.HUD_SOFT })
        end
        local wy = y + 38
        local x1, x2, x3 = x + 20, x + 20 + 134, x + 20 + 268
        window(Draw, x1, wy, if tg ~= nil then tg.kmh else nil, green, ghost)
        window(Draw, x2, wy, if R.fast > 0 then R.fast else nil, red, ghost)
        window(Draw, x3, wy, R.own, green, ghost)
        local ly = wy + 76
        local lab = { size = cond(11), face = "condensed", capline = true, tracking = 1.8, align = "center" }
        lab.color = C.HUD_GREY
        UI.text("TARGET", x1 + 61, ly, lab)
        UI.text(if fast then "FAST !" else "FAST", x2 + 61, ly,
            { size = cond(11), face = "condensed", capline = true, tracking = 1.8, align = "center", color = if fast then red else C.HUD_GREY })
        UI.text("PATROL", x3 + 61, ly, lab)
        UI.text("MPH", x + W - 14, y + H - 16, { size = cond(10), face = "condensed", capline = true, tracking = 1.8, align = "right", color = amber })
    end

    -- ---------------------------------------------------------------------------
    -- random events
    -- ---------------------------------------------------------------------------
    C.EVENTS = {
        { id = "redlight", text = "A car is running red lights ahead.", speed = 17.0, xp = 30 },
        { id = "speed", text = "A car is doing way over the limit.", speed = 34.0, xp = 35 },
        { id = "reckless", text = "A car is weaving through traffic.", speed = 26.0, xp = 40 },
    }
    V.event = nil :: any
    V.ev_timer = 30.0

    local function end_event(why: string)
        local e = V.event
        if e == nil then
            return
        end
        remove_blip(e.blip)
        if valid(e.drv) and M.stop() == nil then
            V.keep_driver(e.drv, false)
            M.free(e.car, e.drv)
        end
        log("event: ended (" .. why .. ")")
        V.event = nil
        V.ev_timer = rand_int(C.EVENT_MIN_S, C.EVENT_MAX_S)
    end
    V.end_event = end_event

    local function busy(): boolean
        return M.stop() ~= nil or M.search() ~= nil or M.offer() ~= nil or V.respond ~= nil or V.scene ~= nil
    end

    local function start_event(me: string)
        local mine = vehicle_of(me)
        local cands: { any } = {}
        for _, h in M.nearby_vehicles(me) do
            if h ~= mine and valid(h) then
                local drv = driver_of(h)
                if drv ~= nil and drv ~= me and not M.is_cop_quiet(drv) and not is_dead(drv) then
                    local d = dist_between(me, h)
                    if d >= 20 and d <= 75 and speed(h) > 3 then
                        table.insert(cands, { h = h, drv = drv, d = d })
                    end
                end
            end
        end
        if #cands == 0 then
            V.ev_timer = 15
            return
        end
        local c = pick(cands)
        local def = pick(C.EVENTS)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", c.h, true, true)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", c.drv, true, true)
        V.keep_driver(c.drv, true)
        local ok = V.ai("event", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", c.drv, c.h, def.speed, C.STYLE_FLEE, false)
        if not ok then
            M.free(c.h, c.drv)
            V.ev_timer = 120
            return
        end
        V.event = { def = def, car = c.h, drv = c.drv, t = 0.0, blip = follow_blip(c.h, C.COLOR_YELLOW), re = 6.0 }
        V.plate_of(c.h)
        log(string.format("event: %s started, car %.0f m away", def.id, c.d))
        hint("TRAFFIC EVENT", def.text .. " Pull it over.", 7)
    end

    function V.update_events(me: string, dt: number)
        local e = V.event
        if not M.on_duty() then
            if e ~= nil then
                end_event("off duty")
            end
            return
        end
        if e == nil then
            if busy() then
                return
            end
            V.ev_timer -= dt
            if V.ev_timer <= 0 then
                start_event(me)
            end
            return
        end
        e.t += dt
        if not valid(e.car) or not valid(e.drv) then
            end_event("car gone")
            return
        end
        local st = M.stop()
        if st ~= nil then
            if st.vehicle == e.car then
                -- the officer pulled it over: the stop is justified, the offence is on the record
                st.record.event_kind = e.def.id
                M.add_xp(e.def.xp, "witnessed " .. e.def.id .. ", car stopped")
                hint("JUSTIFIED STOP", "You saw it yourself. +" .. tostring(e.def.xp) .. " XP", 5)
                remove_blip(e.blip)
                log("event: " .. e.def.id .. " car stopped by the player")
                V.event = nil
                V.ev_timer = rand_int(C.EVENT_MIN_S, C.EVENT_MAX_S)
            else
                end_event("other stop")
            end
            return
        end
        e.re -= dt
        if e.re <= 0 then -- keep it driving the same way
            e.re = 6.0
            V.ai("event", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", e.drv, e.car, e.def.speed, C.STYLE_FLEE, false)
        end
        move_blip(e.blip, e.car)
        if dist_between(me, e.car) > C.EVENT_GONE_M then
            end_event("too far")
        elseif e.t > C.EVENT_LIFE_S then
            end_event("timeout")
        end
    end
end

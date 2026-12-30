-- Leonida Dispatch: what somebody on the run does besides running (decided by leonida_dispatch/rue/brain): change
-- direction, duck away, take an empty car, throw away what they carry. What was thrown away lies there as evidence:
-- marked on the map, picked up by walking over it, and without it that charge falls in court.

type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid = M.log, M.hint, M.call, M.valid
    local dist_between, vehicle_of, pos = M.dist_between, M.vehicle_of, M.pos

    C.DODGE_S = 3 -- runs the other way this long
    C.STEAL_M, C.STEAL_S = 18, 10 -- an empty car this close, and the time to get in
    C.HIDE_FOUND_M = 9 -- this close you find somebody who hides
    C.LOOT_M, C.LOOT_KEEP_S = 2.2, 600

    -- an empty car nobody of ours uses; police cars and the one the officer came in are never taken
    function V.empty_car(s: Stop, me: string, reach: number): string?
        local ok, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
        local best, near = nil :: string?, reach
        for _, car in M.nearby_vehicles(me) do
            if valid(car) and car ~= s.vehicle and car ~= V.lights_veh and M.driver_of(car) == nil and V.is_free(car)
                and not V.is_cycle(car) and car ~= V.my_car and not (ok and car == last) and not V.is_police_car(car) then
                local d = dist_between(s.driver, car)
                if d < near then
                    best, near = car, d
                end
            end
        end
        return best
    end

    -- the flee order is not repeated while a move is on
    local function begin(s: Stop, move: any): boolean
        move.t = 0
        s.move, s.flee_again = move, -999
        return true
    end
    local function run_on(s: Stop)
        s.move, s.flee_again = nil, 999
    end

    function V.run_dodge(s: Stop, me: string): boolean
        local x, y = pos(s.driver)
        local mx, my = pos(me)
        if x == nil or mx == nil then
            return true
        end
        local ax, ay = x - mx, y - my -- away from the officer
        local len = math.max(math.sqrt(ax * ax + ay * ay), 0.1)
        for _, h in V.nearby_peds(me) do -- the task needs somebody to run to: a passer-by off to the side
            local hx, hy = pos(h)
            if hx ~= nil and h ~= s.driver and h ~= me then
                local dx, dy = hx - x, hy - y
                local d = math.sqrt(dx * dx + dy * dy)
                local ahead = (dx * ax + dy * ay) / (math.max(d, 0.1) * len)
                if d > 8 and d < 35 and ahead > -0.3 and ahead < 0.75 then
                    V.walk_to(s.driver, h, 2.0, true)
                    log("run: " .. s.record.name .. " changes direction")
                    return begin(s, { what = "dodge" })
                end
            end
        end
        return true
    end

    function V.run_hide(s: Stop, me: string): boolean
        local cover = V.empty_car(s, me, 40)
        if cover == nil or s.hid then
            return false
        end
        s.hid = true -- once
        V.walk_to(s.driver, cover, 1.5, true)
        V.remove_blip(s.blip)
        s.blip = nil
        log("run: " .. s.record.name .. " hides")
        hint("DISPATCH", "We lost sight of them. They must be hiding close by. Search around the parked cars.", 7)
        return begin(s, { what = "hide", car = cover })
    end

    function V.run_steal(s: Stop, me: string): boolean
        local car = V.empty_car(s, me, C.STEAL_M)
        if car == nil or not V.ai("board", "TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", s.driver, car, C.STEAL_S * 1000, -1, 2.0, 1) then
            return false
        end
        log("run: " .. s.record.name .. " goes for a car")
        hint("FOOT PURSUIT", s.record.name .. " runs to a parked car!", 5)
        return begin(s, { what = "steal", car = car })
    end

    -- ---------------------------------------------------------------------
    -- What was thrown away
    -- ---------------------------------------------------------------------
    local loot: { any } = {}
    V.loot = loot

    function V.run_drop(s: Stop, me: string): boolean
        local r = s.record
        local x, y, z = pos(s.driver)
        if r.carry == nil or x == nil then
            return false
        end
        r.thrown, r.carry = r.carry, nil
        r.thrown_found = false
        local id = M.GameUI.blip({ coords = { x = x, y = y, z = z }, style = C.BLIP_STYLE_WAYPOINT, color = C.COLOR_YELLOW, icon = "callout" })
        table.insert(loot, { x = x, y = y, z = z, r = r, blip = id, t = 0 })
        log("run: " .. r.name .. " throws away " .. r.thrown.text)
        hint("EVIDENCE", r.name .. " throws something away! The place is on your map. Pick it up later.", 7)
        return true
    end

    local function drop_loot(i: number)
        local l = table.remove(loot, i) :: any
        if l.blip ~= nil then
            V.remove_blip(l.blip)
        end
    end

    local function update_loot(me: string, dt: number)
        if #loot == 0 then
            return
        end
        local x, y, z = pos(me)
        for i = #loot, 1, -1 do
            local l = loot[i]
            l.t += dt
            if x ~= nil and vehicle_of(me) == nil and math.sqrt((l.x - x) ^ 2 + (l.y - y) ^ 2) < C.LOOT_M and math.abs(l.z - z) < 3 then
                l.r.thrown_found = true
                V.evidence_found(l.r)
                hint("EVIDENCE", "You found " .. l.r.thrown.text .. ". It counts in court.", 7)
                drop_loot(i)
            elseif l.t > C.LOOT_KEEP_S then
                drop_loot(i)
            end
        end
    end
    V.system({ name = "loot", order = 315, tick = update_loot, off = function(_reason: string)
        for i = #loot, 1, -1 do
            drop_loot(i)
        end
    end })

    -- every tick of a run, before V.run_tick; true = it is something else now (a car chase, or caught)
    function V.run_moves(s: Stop, me: string, dt: number): boolean
        local m = s.move
        if m == nil then
            return false
        elseif s.hit_t ~= nil then
            run_on(s)
            return false
        end
        m.t += dt
        if m.what == "steal" then
            local car = vehicle_of(s.driver)
            if car ~= nil and M.driver_of(car) == s.driver then
                s.move, s.armed, s.driver_out, s.leaving = nil, nil, false, nil
                V.foot_to_car(s, me, car)
                return true
            elseif not valid(m.car) or m.t > C.STEAL_S then
                run_on(s)
            end
        elseif m.what == "hide" then
            if not valid(m.car) or dist_between(me, s.driver) < C.HIDE_FOUND_M then
                s.blip, s.blip_foot = M.follow_blip(s.driver, C.COLOR_RED, "suspect_foot"), true
                run_on(s)
                if M.rand() < 0.5 then
                    V.end_run(s, me, "found in the hiding place")
                    return true
                end
                hint("FOOT PURSUIT", "You found " .. s.record.name .. ". They run again!", 5)
            elseif not m.there and dist_between(s.driver, m.car) < 3 then
                m.there = true
                call("TASK::CLEAR_PED_TASKS", "h,b->", s.driver, true)
            end
        elseif m.t > C.DODGE_S then
            run_on(s)
        end
        return false
    end
end

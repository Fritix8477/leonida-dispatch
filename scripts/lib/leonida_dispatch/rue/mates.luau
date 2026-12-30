-- Leonida Dispatch: more than one suspect. A passenger is a stop of their own (the same table, mind, menus, fight, chase
-- and arrest as a person on foot) that waits in V.mates while another one is THE stop. Every tick each of them runs once
-- through V.update_stop in the background. Who is THE stop changes by itself: the one who makes trouble, else the one you
-- stand next to; talking and the car search therefore need nothing extra.
-- shortcut: only THE stop survives a script reload (leonida_dispatch/work), save V.mates too if scripts ever
-- reload while people play.

type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, is_dead = M.log, M.hint, M.call, M.valid, M.is_dead
    local vehicle_of, driver_of, dist_between, rand = M.vehicle_of, M.driver_of, M.dist_between, M.rand

    C.MATES_CHANCE = 0.2 -- a suspect's car has passengers; a call can say more: mates = { chance, most }
    C.MATES_MOST = 1
    C.MATES_SEATS = { 0, 1, 2 } -- beside the driver, then the back
    -- GET_PED_IN_VEHICLE_SEAT by hash: under that name VISE has another native (docs/natives-verified: "mislabeled")
    C.SEAT_PED_NATIVE = "0x8F49AC9944BF22DD"
    C.MATES_LOST_M = 200
    C.MATES_SWITCH_M = 2.2

    V.mates = {} :: { Stop }
    V.force_mates = nil :: number?
    V.background = false

    -- how many come along; a test call has none unless it says so
    function V.mates_count(kind: any): number
        local forced = V.force_mates
        V.force_mates = nil
        if forced ~= nil or V.force_mood ~= nil then
            return forced or 0
        end
        local m = kind.mates or { C.MATES_CHANCE, C.MATES_MOST }
        return if rand() < m[1] then 1 + math.floor(rand() * m[2]) else 0
    end

    -- people in the back need doors there: in a car without them they lay on the boot and the bonnet (user, 2026-12-24).
    -- Signature read from the game's code; an error switches it off, then nobody sits in the back. The back doors
    -- are 1 and 3; 0 and 2 are the front, 4 and 5 bonnet and boot (a car with two doors: 0-2-45, log 2026-12-24).
    function V.rear_doors(car: string): boolean
        if V.ai_off.doors then
            return false
        end
        local found, all = "", true
        for door = 0, 5 do
            local ok, has = call("VEHICLE::_DOES_VEHICLE_HAVE_DOOR", "h,i32->b", car, door)
            if not ok then
                V.ai_off.doors = true
                log("mates: rear doors unknown, the back stays empty")
                return false
            end
            all = all and (has == true or door ~= 1 and door ~= 3)
            found ..= if has == true then tostring(door) else "-"
        end
        log("mates: doors " .. found .. ", people in the back: " .. tostring(all))
        return all
    end

    -- does somebody in the back really sit inside? Measured from the driver. nil = yes, else what is wrong
    C.BACK_FAR_M, C.BACK_NEAR_M, C.BACK_UP_M = 1.6, 0.3, 0.35
    function V.not_inside(car: string, ped: string): string?
        local drv = driver_of(car)
        if drv == nil then
            return "no driver to measure from"
        end
        local x, y, z = M.pos(ped)
        local dx, dy, dz = M.pos(drv)
        local ok, fx, fy, fz = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", car)
        if x == nil or dx == nil or not ok or type(fx) ~= "number" then
            return "place unreadable"
        end
        local back = -((x - dx) * fx + (y - dy) * fy + (z - dz) * fz)
        local up = (z - dz) + back * fz
        local where = string.format("%.2f m behind the driver, %.2f m up", back, up)
        log("mates: in the back: " .. where)
        return if back > C.BACK_FAR_M or back < C.BACK_NEAR_M or up > C.BACK_UP_M then "not inside the car: " .. where else nil
    end

    -- everybody of the running call, THE stop first
    function V.suspects(): { Stop }
        local list = table.clone(V.mates)
        local s = M.stop()
        if s ~= nil then
            table.insert(list, 1, s)
        end
        return list
    end

    -- one of them, or the car of one
    function V.is_suspect(h: string): boolean
        for _, s in V.suspects() do
            if s.driver == h or s.vehicle == h then
                return true
            end
        end
        return false
    end

    function V.mates_add(peds: { string }, main: Stop)
        local r = main.record
        local bad = r.warrant or r.stolen or main.kind.id == "robbery"
        local kind = { id = "passenger", title = "Passenger", on_foot = true, crime = "suspicious", warrant = if bad then 0.35 else 0.1,
            contraband = 0, arrest_chance = if bad then 0.6 else 0,
            carry_item = if V.is_armed(r) then { text = "a loaded handgun with no permit", arrest = true, chance = 0.5 }
                else { text = "a small bag of pills", arrest = true, chance = 0.15 } }
        for _, ped in peds do
            if valid(ped) and not V.is_suspect(ped) then
                local rec = V.record_for(ped, kind)
                V.foot_record(rec, kind)
                table.insert(V.mates, { kind = kind, stage = "stopped", vehicle = ped, driver = ped, record = rec, foot = true, mate = true,
                    timer = 0, lost_timer = 0, boxed_timer = 0, driver_out = false, ai_ok = false, ai_timer = 0, held = false,
                    mood = "comply", mood_done = true, stall_tries = 0, max_v = 0, news_timer = 12, twist_done = true })
                log("mates: " .. rec.name .. " is in the car too")
            end
        end
    end

    -- who sat in the car before we stopped it (ordinary traffic): suspects like the ones we put there (user 2026-12-25)
    function V.mates_aboard(main: Stop)
        local list = {}
        for _, seat in C.MATES_SEATS do
            local ok, ped = call(C.SEAT_PED_NATIVE, "h,i32->h", main.vehicle, seat)
            if ok and type(ped) == "string" and valid(ped) and not is_dead(ped) and ped ~= main.driver and vehicle_of(ped) == main.vehicle then
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                V.keep_driver(ped, true)
                table.insert(list, ped)
            end
        end
        if #list > 0 then
            V.mates_add(list, main)
            hint("TRAFFIC STOP", string.format("There are %d people in the car.", #list + 1), 6)
        end
    end

    -- sits calmly in a car somebody drives: goes wherever it goes
    local function aboard(m: Stop): boolean
        local car = if m.mate and m.stage == "stopped" and not m.cuffed then vehicle_of(m.driver) else nil
        if car == nil then
            return false
        end
        local drv = driver_of(car)
        return drv ~= nil and drv ~= m.driver and not is_dead(drv)
    end

    -- the car they sit in is not stopped by you (yet)
    local function under_way(m: Stop): boolean
        local car = vehicle_of(m.driver)
        for _, s in V.suspects() do
            if not s.mate and s.vehicle == car then
                return s.stage ~= "stopped"
            end
        end
        return true
    end

    local function calm(s: Stop): boolean
        return s.stage == "stopped" or s.stage == "fallen"
    end

    local function make_current(m: Stop)
        local cur = M.stop()
        if cur ~= nil then
            V.remove_prompt(cur.prompt)
            cur.prompt = nil
        end
        local at = table.find(V.mates, m) :: number
        if cur ~= nil then
            V.mates[at] = cur
        else
            table.remove(V.mates, at)
        end
        V.talk_stop = false
        M.set_stop(m)
        log("mates: now " .. m.record.name .. " (" .. m.stage .. ")")
    end

    -- one tick of somebody who is not THE stop
    local function run(m: Stop, me: string, dt: number)
        local cur = M.stop()
        M.set_stop(m)
        V.background = true
        local ok, err = pcall(V.update_stop, me, dt)
        V.background = false
        if M.stop() ~= m then
            local at = table.find(V.mates, m)
            if at ~= nil then
                table.remove(V.mates, at)
            end
        end
        M.set_stop(cur)
        if not ok then
            error(err, 0)
        end
    end

    local function wanted(cur: Stop, me: string): Stop?
        if V.talk_open or not calm(cur) or (V.searching ~= nil and V.searching.s == cur) then
            return nil
        end
        for _, m in V.mates do
            if not calm(m) and not (m.mate and m.stage == "locate") then
                return m -- trouble
            end
        end
        if vehicle_of(me) ~= nil or cur.stage ~= "stopped" then
            return nil
        end
        local best, best_d = nil, dist_between(me, cur.driver) - 0.3
        for _, m in V.mates do
            local d = if m.stage == "stopped" then dist_between(me, m.driver) else math.huge
            if d <= C.MATES_SWITCH_M and d < best_d then
                best, best_d = m, d
            elseif cur.mate and not m.mate and m.stage == "stopped" and best == nil and dist_between(me, cur.driver) > C.MATES_SWITCH_M then
                best = m -- nobody right here: the car is THE stop, so it can be searched
            end
        end
        return best
    end

    local alone_t = 0.0

    -- after V.update_stop
    function V.update_mates(me: string, dt: number)
        if #V.mates == 0 then
            return
        end
        for _, m in table.clone(V.mates) do
            if not (aboard(m) and under_way(m)) then
                run(m, me, dt)
            end
        end
        for i = #V.mates, 1, -1 do
            local m = V.mates[i]
            if m.mate and calm(m) and not aboard(m) and dist_between(me, m.driver) > C.MATES_LOST_M then
                log("mates: " .. m.record.name .. " is left behind")
                V.remove_blip(m.blip)
                V.release_foot(m)
                table.remove(V.mates, i)
            end
        end
        for _, s in V.suspects() do
            if s.mate and s.blip == nil and s.move == nil and valid(s.driver) and vehicle_of(s.driver) == nil then
                s.blip, s.blip_foot = M.follow_blip(s.driver, C.COLOR_RED, "suspect_foot"), true
            end
        end
        local cur = M.stop()
        if cur ~= nil then
            alone_t = 0
            local m = wanted(cur, me)
            if m ~= nil then
                make_current(m)
            end
            return
        end
        alone_t += dt
        if alone_t < 1 then
            return -- a driver who may go gets back in first
        end
        for i = #V.mates, 1, -1 do
            local m = V.mates[i]
            if aboard(m) then -- drives away with them
                V.release_foot(m)
                table.remove(V.mates, i)
            end
        end
        if V.mates[1] ~= nil then
            local m = V.mates[1]
            make_current(m)
            if m.mate then
                hint("TRAFFIC STOP", m.record.name .. " is still here. Talk to them, arrest them or let them go.", 6)
            end
        end
    end

    -- the call is ended by the officer: all of them may go. THE stop itself is not touched
    function V.mates_clear()
        local cur = M.stop()
        while #V.mates > 0 do
            M.set_stop(table.remove(V.mates))
            M.clear_stop(true)
        end
        M.set_stop(cur)
    end
end

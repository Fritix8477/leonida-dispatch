-- Leonida Dispatch: makes cars and people, the foundation for everybody the mod brings into the world.
--   V.make(me, job)   who = name for the log, ped = model, car = model (nil: a person on foot), seat = -1 (the wheel),
--                     tries = at most (default C.MAKE_TRIES),
--                     spot(tries) -> x, y, z, h, own_car: own_car = an empty car that is already there; nil = no spot
--                     check(car, ped) -> why not (optional, 1 s after getting in; nil = fine),
--                     done(car, ped), failed(why). In a car the person sits at the wheel when done runs.
--   V.make_cancel(job), V.update_makes(me, dt)
--   V.known_at, V.find_new: for the systems that still have their own steps (backup, scene, stage)
-- VISE's create calls give no handle back, so the new entity has to be found. The game's nearby lists stop at the 23
-- nearest (log 2026-12-24): at a busy place the new one was never in them. PED::GET_CLOSEST_PED asks at the spot itself,
-- and the car list can be asked from the view of any person (decompiled 0x4BEAA60), so one who stands near the spot.
-- VISE 1.1.0 can also ask the game's whole list for the one nearest to a point, at any distance from the officer.
-- In Luau because VISE offers its create calls only here.

type Set = { [string]: boolean }

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, pos, valid = M.log, M.call, M.pos, M.valid
    local vehicle_of, driver_of, clock = M.vehicle_of, M.driver_of, M.clock

    C.MAKE_TRIES = 3
    C.MAKE_LOAD_S = 8
    C.MAKE_FIND_S = 5
    C.MAKE_SEAT_S = 3
    C.MAKE_CAR_M = 60 -- the car is looked for this far around the spot (traffic snaps it to a lane)
    C.MAKE_LOST_S = 20 -- one that turns up late is still deleted

    local out = buffer.create(16)
    local closest_broken = false

    -- the person nearest to a point, any distance from the officer. The flags are VISE's own (npc_director.luau): the
    -- second one lets people made by scripts through
    local function closest(x: number, y: number, z: number, r: number): string?
        if closest_broken then
            return nil
        end
        buffer.fill(out, 0, 0)
        local ok, found = pcall(vise.native.call, "PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b", x, y, z, r, true, true, out,
            false, false, false, false)
        if not ok then
            closest_broken = true
            log("make: search at the spot off for this session: " .. tostring(found))
            return nil
        end
        local h = buffer.readstring(out, 0, 16)
        return if found == true and valid(h) then h else nil
    end

    local function seen_by(ped: string, set: Set)
        for _, h in M.nearby_vehicles(ped) do
            set[h] = true
        end
        for _, h in V.nearby_peds(ped) do
            set[h] = true
        end
    end

    -- who and what is there already, before something new is made at the spot
    function V.known_at(me: string, x: number, y: number, z: number): Set
        local set: Set = {}
        seen_by(me, set)
        local eyes = closest(x, y, z, 40)
        if eyes ~= nil then
            set[eyes] = true
            if eyes ~= me then
                seen_by(eyes, set)
            end
        end
        return set
    end

    -- the entity nearest to the spot, wherever the officer is (signature from VISE's world_helpers.luau)
    local function nearest(car: boolean, x: number, y: number, z: number, skip: string?): string?
        local ok, h = pcall(vise.native.call, "VISE::_POOL_FIND_NEAREST", "i32,f32,f32,f32,f32,h->h", if car then 1 else 0,
            x, y, z, 15, skip or string.rep("\0", 16))
        return if ok and type(h) == "string" and valid(h) then h else nil
    end

    local next_look: { [string]: number } = {}

    -- the new car or person of this model near the spot; r counts for the officer's own lists
    function V.find_new(kind: string, me: string, model: string, x: number, y: number, z: number, r: number, known: Set?): string?
        local car = kind == "car"
        local function among(list: { any }, within: number): string?
            if not car then -- a new person stands on their feet: an officer at the wheel belongs to another unit
                local afoot = {}
                for _, p in list do
                    if vehicle_of(p) == nil then
                        table.insert(afoot, p)
                    end
                end
                list = afoot
            end
            return V.find_near(list, model, x, y, within, car, known)
        end
        local h = among(if car then M.nearby_vehicles(me) else V.nearby_peds(me), r)
        if h ~= nil or clock() < (next_look[model] or 0) then
            return h
        end
        next_look[model] = clock() + 0.25
        local first = nearest(car, x, y, z)
        local second = if first ~= nil then nearest(car, x, y, z, first) else nil -- a passer-by may stand nearer
        h = among({ first, second } :: { any }, r)
        if h ~= nil then
            log("make: " .. kind .. " found at the spot")
            return h
        end
        if car then
            local eyes = closest(x, y, z, 40)
            if eyes ~= nil and eyes ~= me then
                h = among(M.nearby_vehicles(eyes), math.min(r, 15))
            end
        else
            for i = 0, 8 do -- the spot, then around it: only one answer per question, a passer-by may stand nearer
                local a, d = i * 0.7854, if i == 0 then 0 else 3
                local p = closest(x + math.cos(a) * d, y + math.sin(a) * d, z, if i == 0 then math.min(r, 6) else 2)
                h = if p ~= nil then among({ p }, r) else nil
                if h ~= nil or (i == 0 and p == nil) then
                    break
                end
            end
        end
        if h ~= nil then
            log("make: " .. kind .. " found at the spot, it was not in the officer's list")
        end
        return h
    end

    local jobs: { any } = {}
    local lost: { any } = {} -- asked for, not found in time
    local lost_t = 0.0

    local function ask(j: any, what: string): boolean?
        local ok, taken
        if what == "car" then
            ok, taken = pcall(vise.native.call, "VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", j.car_model, j.x, j.y, j.z, j.h)
        elseif j.car ~= nil then
            ok, taken = pcall(V.create_ped, j.ped_model, j.x + 2.5, j.y, j.z + 0.3, 0.0)
        else
            ok, taken = pcall(V.create_ped, j.ped_model, j.x, j.y, j.z, j.h)
        end
        if ok and taken == 0 then
            return nil -- the game's queue is busy: again next tick
        end
        if not ok or taken ~= 1 then
            log("make: " .. j.who .. ": create answered " .. tostring(taken))
            return false
        end
        return true
    end

    -- given up, but it may still appear: deleted then
    function V.make_late(kind: string, model: string, x: number, y: number, z: number, known: Set)
        table.insert(lost, { kind = kind, model = model, x = x, y = y, z = z, known = known, t = C.MAKE_LOST_S })
    end

    -- nothing of a failed try stays in the world (a car that was there before does)
    local function clean(j: any)
        if j.phase == "find_car" or j.phase == "find_ped" then
            local car = j.phase == "find_car"
            V.make_late(if car then "car" else "ped", if car then j.car_model else j.ped_model, j.x, j.y, j.z, j.known)
        end
        for _, h in { j.ped or "", if j.own_car then "" else j.car or "" } do
            if h ~= "" and valid(h) then
                V.keep_driver(h, false)
                V.delete_entity(h)
            end
        end
        j.car, j.ped, j.own_car = nil, nil, nil
    end

    local function finish(j: any)
        local at = table.find(jobs, j)
        if at ~= nil then
            table.remove(jobs, at)
        end
        for _, m in { j.ped_model, j.car_model or "" } do
            if m ~= "" then
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", m)
            end
        end
    end

    -- false: no spot
    local function begin(j: any): boolean
        local x, y, z, h, own = j.spot(j.tries)
        if x == nil then
            return false
        end
        j.tries += 1
        if own == nil and V.spot_near ~= nil then
            x, y, z = V.spot_near(j.me, if j.car_model ~= nil then "car" else "ped", x, y, z, h)
        end
        j.x, j.y, j.z, j.h, j.car, j.own_car = x, y, z, h, own, own ~= nil
        j.phase, j.t, j.known = "load", 0.0, nil
        for _, m in { j.ped_model, if own ~= nil then "" else j.car_model or "" } do
            if m ~= "" then
                call("STREAMING::REQUEST_MODEL", "u64->", m)
            end
        end
        return true
    end

    local function fail_try(j: any, why: string)
        clean(j)
        log(string.format("make: %s: try %d failed (%s)", j.who, j.tries, why))
        if j.tries < j.most and begin(j) then
            return
        end
        finish(j)
        j.failed(why)
    end

    function V.make(me: string, job: any): any
        local j = { who = job.who, ped_model = job.ped, car_model = job.car, spot = job.spot, done = job.done, failed = job.failed,
            me = me, tries = 0, most = job.tries or C.MAKE_TRIES, seat = job.seat or -1, check = job.check } :: any
        if not begin(j) then
            return nil
        end
        table.insert(jobs, j)
        return j
    end

    function V.make_cancel(j: any)
        if table.find(jobs, j) ~= nil then
            clean(j)
            finish(j)
        end
    end

    local function loaded(m: string?): boolean
        if m == nil then
            return true
        end
        local ok, yes = call("STREAMING::HAS_MODEL_LOADED", "u64->b", m)
        return ok and yes == true
    end

    local function seat(j: any)
        call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", j.ped, j.car, j.seat)
        j.seat_t = 0.0
    end

    local function missing(me: string, j: any, what: string): string
        return string.format("%s not found; officer sees %d people, %d cars", what, #V.nearby_peds(me), #M.nearby_vehicles(me))
    end

    local function ask_step(j: any, what: string)
        local asked = ask(j, what)
        if asked == false then
            fail_try(j, what .. " refused")
        elseif asked then
            j.phase, j.t = "find_" .. what, 0.0
        elseif j.t > C.MAKE_LOAD_S then
            fail_try(j, "the game's queue stayed busy")
        end
    end

    local function step(me: string, j: any, dt: number)
        j.t += dt
        if j.car ~= nil and not valid(j.car) then
            fail_try(j, "the car is gone")
        elseif j.phase == "load" then
            if not loaded(j.ped_model) or (j.car == nil and not loaded(j.car_model)) then
                if j.t > C.MAKE_LOAD_S then
                    fail_try(j, "model did not load")
                end
                return
            end
            if j.own_car and (if j.seat < 0 then driver_of(j.car) ~= nil else not V.seat_free(j.car, j.seat)) then
                fail_try(j, "the seat is taken")
                return
            end
            j.known = j.known or V.known_at(me, j.x, j.y, j.z)
            ask_step(j, if j.car_model ~= nil and j.car == nil then "car" else "ped")
        elseif j.phase == "find_car" then
            local car = V.find_new("car", me, j.car_model, j.x, j.y, j.z, C.MAKE_CAR_M, j.known)
            if car ~= nil then
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
                j.car, j.phase, j.t = car, "ask_ped", 0.0
                local x, y, z = pos(car)
                if x ~= nil then -- it may have snapped to a lane
                    j.x, j.y, j.z = x, y, z
                end
            elseif j.t > C.MAKE_FIND_S then
                fail_try(j, missing(me, j, "car"))
            end
        elseif j.phase == "ask_ped" then
            ask_step(j, "ped")
        elseif j.phase == "find_ped" then
            local ped = V.find_new("ped", me, j.ped_model, j.x, j.y, j.z, if j.car == nil then 12 else 40, j.known)
            if ped == nil then
                if j.t > C.MAKE_FIND_S then
                    fail_try(j, missing(me, j, "person"))
                end
                return
            end
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
            V.make_visible(ped, j.car == nil)
            j.ped, j.phase, j.t = ped, "seat", 0.0
            if j.car ~= nil then
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", j.car, true, true)
                V.keep_driver(ped, true)
                seat(j)
                if j.seat < 0 then
                    call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", j.car, true, true, false)
                end
            end
        elseif not valid(j.ped) then
            fail_try(j, "the person is gone")
        elseif j.car == nil or (j.t >= (if j.check then 1.0 else 0.3) and vehicle_of(j.ped) == j.car) then
            local why = if j.check then j.check(j.car, j.ped) else nil
            if why ~= nil then
                fail_try(j, why)
                return
            end
            finish(j)
            log(string.format("make: %s ready, try %d", j.who, j.tries))
            j.done(j.car, j.ped)
        elseif j.t > C.MAKE_SEAT_S then
            fail_try(j, "did not get in")
        else
            j.seat_t += dt
            if j.seat_t >= 0.5 then
                seat(j)
            end
        end
    end

    function V.update_makes(me: string, dt: number)
        for _, j in table.clone(jobs) do
            step(me, j, dt)
        end
        lost_t -= dt
        if #jobs > 0 or lost_t > 0 then
            return -- a running job may be waiting for the same model
        end
        lost_t = 1.0
        for i = #lost, 1, -1 do
            local l = lost[i]
            l.t -= 1
            local h = V.find_new(l.kind, me, l.model, l.x, l.y, l.z, 12, l.known)
            if h ~= nil and vehicle_of(h) == nil and (l.kind == "ped" or driver_of(h) == nil) and not M.in_use(h) then
                log("make: a late " .. l.kind .. " is deleted")
                V.delete_entity(h)
                table.remove(lost, i)
            elseif l.t <= 0 then
                table.remove(lost, i)
            end
        end
    end
end

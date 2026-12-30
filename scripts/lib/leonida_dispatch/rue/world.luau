-- Leonida Dispatch: things that just happen on patrol, without a call. This file only decides when, and clears up. What
-- happens is a block of its own (leonida_dispatch/rue/happenings, leonida_dispatch/rue/trafficevents):
--   V.happening{ name, title (test menu), weight, night, day, from = "car" | "foot" | nil (both), during = "stop" | nil,
--                start = fn(e, me) -> bool    false: nobody here for it, another one gets its turn
--                tick = fn(e, me, dt) -> why?  a text ends it
--                stop = fn(e, why)?            its own clearing up
--                life, far }                   seconds and metres after which it ends by itself (default C.WORLD_LIFE_S / _FAR_M)
-- A block takes people and cars with V.take(e, h): they are kept from the game's own AI, marked as in use, and handed back
-- when it ends. One that becomes a stop leaves the event with V.let_go(e, h).
-- In Luau: it only strings existing parts together (messages, menus, stops). What a person decides once they fight or
-- run comes from the Rust plugin, as with every suspect.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, is_dead = M.log, M.hint, M.call, M.valid, M.is_dead
    local dist_between, vehicle_of, driver_of, rand, rand_int = M.dist_between, M.vehicle_of, M.driver_of, M.rand, M.rand_int
    local handle_buf = M.handle_buf

    C.WORLD_MIN_S, C.WORLD_MAX_S = 40, 100 -- between two of them
    C.WORLD_RETRY_S = 12 -- nothing fitted here
    C.WORLD_LIFE_S = 120
    C.WORLD_FAR_M = 120
    C.WORLD_STOP_CHANCE = 0.35 -- somebody turns up during a stop

    V.world_on = V.store.get("world_on") ~= false
    V.happening_now = nil :: any
    V.want_happening = nil :: string? -- the test menu names one
    V.world_t = 45.0

    local blocks, add = V.registry()
    V.happening = add
    V.happenings = blocks
    local last: any = nil

    -- ---------------------------------------------------------------------
    -- What the blocks are built with
    -- ---------------------------------------------------------------------
    function V.take(e: any, h: string)
        if table.find(e.held, h) == nil then
            table.insert(e.held, h)
        end
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
        V.keep_driver(h, true)
    end
    function V.let_go(e: any, h: string)
        local i = table.find(e.held, h)
        if i ~= nil then
            table.remove(e.held, i)
        end
    end
    function V.in_happening(h: string): boolean
        local e = V.happening_now
        return e ~= nil and table.find(e.held, h) ~= nil
    end
    -- back to their own life
    function V.free_person(h: string)
        if valid(h) and not is_dead(h) and not V.is_suspect(h) then
            V.keep_driver(h, false)
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(h))
        end
    end
    function V.walk_to(h: string, to: string, near: number, run: boolean?)
        V.ai("walk", "TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", h, to, -1, near, if run then 2.0 else 1.0)
    end
    -- one of the game's own poses or activities (Library: catalog kind "scenariodef"), the call the car search uses
    function V.pose(h: string, scenario: number, seconds: number?)
        V.ai("pose", "TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", h, scenario,
            if seconds ~= nil then math.floor(seconds * 1000) else -1, true, 0, 0.0, false)
    end
    function V.hit(h: string, target: string)
        V.ai("combat", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", h, target, 0, 16, 6000, 0)
    end

    -- units on their way or at work, and the cars they came for
    local function in_job(job: any, h: string): boolean
        for _, u in job.units do
            if u.car == h or u.ped == h then
                return true
            end
        end
        for _, a in job.actors do
            if a.car == h or a.ped == h then
                return true
            end
        end
        return false
    end

    -- nobody the mod already uses for something, and no car of ours
    function V.is_free(h: string): boolean
        local making, ghost, waiting = V.sp :: any, V.ghost :: any, V.pre :: any
        if V.is_suspect(h) or V.in_happening(h) or V.calmed[h] or V.backup_of(h) ~= nil or V.is_backup_car(h) or h == V.group_ped
            or V.on_stage(h) or V.on_truck ~= nil and V.on_truck(h) or V.scene ~= nil and in_job(V.scene, h)
            or making ~= nil and (making.car == h or making.ped == h)
            or ghost ~= nil and (ghost.veh == h or ghost.ped == h)
            or waiting ~= nil and waiting.ped == h
            or V.shop_is_stashed ~= nil and V.shop_is_stashed(h)
            or V.partner ~= nil and (V.partner :: any).ped == h then
            return false
        end
        for _, p in M.prisoners() do
            if p.ped == h or vehicle_of(p.ped) == h then
                return false
            end
        end
        for _, sv in V.services do
            if in_job(sv, h) then
                return false
            end
        end
        return true
    end

    -- somebody a script of the game needs (ours are found by V.is_free)
    function V.scripted(h: string): boolean
        local ok, yes = call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", h)
        return ok and yes == true
    end

    -- people on foot between two distances, the nearest first
    function V.passers(me: string, from: number, to: number): { string }
        local found: { { any } } = {}
        for _, h in V.nearby_peds(me) do
            if not is_dead(h) and vehicle_of(h) == nil and V.is_free(h) and not M.is_cop_quiet(h) and V.is_person(me, h) and not V.scripted(h) then
                local d = dist_between(me, h)
                if d >= from and d <= to then
                    table.insert(found, { h, d })
                end
            end
        end
        table.sort(found, function(a, b) return a[2] < b[2] end)
        local out: { string } = {}
        for i, f in found do
            out[i] = f[1]
        end
        return out
    end

    -- cars with a driver between two distances: { { h, drv, d } }
    function V.traffic_near(me: string, from: number, to: number): { any }
        local mine = vehicle_of(me)
        local out: { any } = {}
        for _, h in M.nearby_vehicles(me) do
            if h ~= mine and valid(h) and not V.is_cycle(h) and V.is_free(h) then
                local drv = driver_of(h)
                if drv ~= nil and drv ~= me and not M.is_cop_quiet(drv) and not is_dead(drv) and V.is_free(drv)
                    and not V.scripted(drv) and not V.scripted(h) then
                    local d = dist_between(me, h)
                    if d >= from and d <= to then
                        table.insert(out, { h = h, drv = drv, d = d })
                    end
                end
            end
        end
        return out
    end

    -- ---------------------------------------------------------------------
    -- When something happens
    -- ---------------------------------------------------------------------
    local function rest()
        V.world_t = rand_int(C.WORLD_MIN_S, C.WORLD_MAX_S)
    end

    function V.end_happening(why: string)
        local e = V.happening_now
        if e == nil then
            return
        end
        V.happening_now = nil -- first: whatever goes wrong below, the event is over
        rest()
        log("world: " .. e.def.name .. " over (" .. why .. ")")
        if e.def.stop ~= nil then
            V.run("world " .. e.def.name, e.def.stop, e, why)
        end
        for _, h in e.held do
            V.free_person(h)
        end
    end

    local function begin(me: string, def: any): boolean
        local e: any = { def = def, t = 0.0, held = {} }
        V.happening_now = e -- set while it starts, so V.is_free already knows its people
        local ok, started = V.run("world " .. def.name, def.start, e, me)
        if not ok or not started then
            V.happening_now = nil
            for _, h in e.held do
                V.free_person(h)
            end
            return false
        end
        last = def
        log("world: " .. def.name)
        return true
    end

    -- where the officer is right now: nil = nothing should happen
    local function moment(going: boolean?): (boolean, string?)
        local job = V.busy(false, if going then "offer" else nil) -- an offered call does not end what is under way
        if job == nil then
            return true, nil
        end
        local s = M.stop()
        return job == "stop" and s ~= nil and s.stage == "stopped", "stop"
    end

    local function fits(def: any, me: string, during: string?): boolean
        if def.during ~= during or V.duty_mode == "swat" and not def.traffic then -- SWAT: only what happens in traffic
            return false
        end
        return def.from == nil or (def.from == "car") == (vehicle_of(me) ~= nil)
    end

    local function next_one(me: string, during: string?)
        local night = V.is_night()
        local list: { any } = {}
        for _, def in blocks do
            if fits(def, me, during) then
                table.insert(list, def)
            end
        end
        -- up to four turns: a block that finds nobody makes room for the next
        for _ = 1, 4 do
            if #list == 0 then
                break
            end
            local def = V.pick_weighted(list, function(d: any): number return V.kind_weight(d, night) end, last)
            if begin(me, def) then
                return
            end
            table.remove(list, table.find(list, def))
        end
        V.world_t = C.WORLD_RETRY_S
    end

    function V.update_world(me: string, dt: number)
        local want = V.want_happening
        if want ~= nil then
            V.want_happening = nil
            local def: any = nil
            for _, d in blocks do
                def = if d.name == want then d else def
            end
            local free, during = moment()
            if def == nil then
                log("world: no block " .. want)
            elseif not free or during ~= def.during then
                hint("TEST EVENT", if def.during == "stop" then "Stop somebody first, then press again." else "Finish the stop, call or scene first.", 5)
            elseif not fits(def, me, during) then
                hint("TEST EVENT", if def.from == "car" then "Get in your car first." else "Get out of the car first.", 5)
            else
                V.end_happening("test")
                if begin(me, def) then
                    hint("TEST EVENT", def.title, 5) -- only from the test menu: on patrol nothing tells the player
                else
                    hint("TEST EVENT", "Nobody here for it. Go where there are more people or cars.", 6)
                end
            end
            return
        end

        local e = V.happening_now
        if e ~= nil then
            e.t += dt
            local ok, why = V.run("world " .. e.def.name, e.def.tick, e, me, dt)
            if V.happening_now ~= e then
                return
            end
            if not ok then
                V.end_happening("error")
            elseif why ~= nil then
                V.end_happening(why)
            elseif e.t > (e.def.life or C.WORLD_LIFE_S) then
                V.end_happening("time")
            else
                local far = true
                for _, h in e.held do
                    if valid(h) and dist_between(me, h) <= (e.def.far or C.WORLD_FAR_M) then
                        far = false
                    end
                end
                local free, during = moment(true)
                if far then
                    V.end_happening("far away")
                elseif (not free or during ~= e.def.during) and V.busy() ~= "search" then -- searching: the car of the event may be next
                    V.end_happening("the officer is busy")
                end
            end
            return
        end

        local free, during = moment()
        if not V.world_on or V.light_mode or not free or V.offer_covered() then -- not behind the garage or a menu
            return
        end
        V.world_t -= dt
        if V.world_t > 0 then
            return
        end
        if during == "stop" and rand() > C.WORLD_STOP_CHANCE then
            rest()
            return
        end
        next_one(me, during)
    end

    V.job({ name = "happening", order = 600, soft = true, on = function()
        return V.happening_now
    end })
    V.system({ name = "world", order = 180, tick = V.update_world, off = V.end_happening })
end

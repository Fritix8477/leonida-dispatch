-- Aerial support for the coordinated pursuit: a Police Maverick made in the air behind the player, then its pilot, then the
-- game's own helicopter chase. Three tries, then the player is told; the ground units continue the mission.
return function(M: any)
    local V, call, pos, valid = M.V, M.call, M.pos, M.valid
    local pilot_model = "0x7D2042290C6283EF" -- vise-validate: model-hash; Vice City police pilot
    local heli_model = "0x58FC7079F9A30ABA" -- vise-validate: model-hash; Police Maverick
    local late_cleanup = nil
    -- A crew asked for just before a script reload appears after the old version is gone. What was asked, and who was
    -- there before, is kept in storage "air_pending" until both have been found; the next version removes them.
    local pending_saved = false
    local function forget_pending()
        if pending_saved then
            pending_saved = false
            vise.storage.remove("air_pending")
        end
    end

    local function matching(list: { string }, known: any, model: string, job: any, range: number): string?
        local best, score = nil, math.huge
        for _, h in list do
            if not known[h] and valid(h) then
                local ok, actual = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
                local x, y, z = pos(h)
                if ok and type(actual) == "string" and actual:upper() == model:upper() and x ~= nil and y ~= nil and z ~= nil then
                    local d = (x - job.x)^2 + (y - job.y)^2
                    if d < range^2 and d < score and math.abs(z - job.z) < 70 then best, score = h, d end
                end
            end
        end
        return best
    end

    -- The game's nearby lists end ~60 m from the player, who drives on while the crew is made: look around its own spot too.
    local function around(me: string, x: number, y: number, z: number, what: number): { string }
        local list = if V.entities_near ~= nil then V.entities_near(x, y, z, 90, what) else {}
        for _, h in (if what == 1 then V.nearby_peds(me) else M.nearby_vehicles(me)) do
            if table.find(list, h) == nil then table.insert(list, h) end
        end
        return list
    end

    local function known(list: { string }): any
        local set = {}
        for _, h in list do set[h] = true end
        return set
    end

    local function save_pending(job: any, me: string)
        local peds, cars = {}, {}
        for _, h in around(me, job.x, job.y, job.z, 1) do table.insert(peds, V.hex(h)) end
        for _, h in around(me, job.x, job.y, job.z, 2) do if h ~= job.heli then table.insert(cars, V.hex(h)) end end
        pending_saved = true
        vise.storage.set("air_pending", { x = job.x, y = job.y, z = job.z, peds = peds, cars = cars })
    end

    local first_update = true
    local function take_over_pending()
        first_update = false
        local old = vise.storage.get("air_pending")
        if type(old) ~= "table" then return end
        pending_saved = true
        if type(old.x) ~= "number" or type(old.y) ~= "number" or type(old.z) ~= "number" or not V.same_session() then
            forget_pending()
            return
        end
        local job = { x = old.x, y = old.y, z = old.z, ped_known = {}, car_known = {} }
        for _, t in old.peds or {} do local h = V.unhex(t); if h ~= nil then job.ped_known[h] = true end end
        for _, t in old.cars or {} do local h = V.unhex(t); if h ~= nil then job.car_known[h] = true end end
        late_cleanup = { job = job, t = 8, poll = 0 }
    end

    -- also called when the script goes away: an aircraft in the air would stay there without anyone to steer it
    function V.clear_air_support(me: string?)
        V.air_support_want, V.air_support_try, V.air_support_held = false, nil, 0
        local job = V.air_support
        V.air_support = nil
        if job == nil then return end
        if me ~= nil and job.pilot == nil and job.ped_known ~= nil then
            job.pilot = matching(around(me, job.x, job.y, job.z, 1), job.ped_known, pilot_model, job, 60)
        end
        if me ~= nil and job.heli == nil and job.car_known ~= nil then
            job.heli = matching(around(me, job.x, job.y, job.z, 2), job.car_known, heli_model, job, 90)
        end
        if job.blip ~= nil then M.remove_blip(job.blip) end
        if job.pilot ~= nil then
            if V.scene_friendly ~= nil then V.scene_friendly[job.pilot] = nil end
            if valid(job.pilot) then V.delete_entity(job.pilot) end
        end
        if job.heli ~= nil and valid(job.heli) then V.delete_entity(job.heli) end
        if (job.ped_known ~= nil and job.pilot == nil) or (job.car_known ~= nil and job.heli == nil) then
            late_cleanup = { job = job, t = 6, poll = 0 }
        else
            forget_pending()
        end
        M.log("air support: cleared")
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pilot_model)
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", heli_model)
    end

    -- in the air, behind something and out of sight if possible; nil only without a position
    local function spot_behind(ent: string, back: number, up: number): (number?, number?, number?, number?)
        local x, y, z = pos(ent)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ent)
        if x == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then return nil end
        for _, side in { 0, -30, 30 } do
            local ax, ay = x - fx * back + fy * side, y - fy * back - fx * side
            if not V.spawn_in_view(ax, ay, z + up) then return ax, ay, z + up, math.atan2(-fx, fy) end
        end
        return x - fx * back, y - fy * back, z + up, math.atan2(-fx, fy)
    end

    local function move(heli: string, x: number, y: number, z: number, h: number)
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", heli, x, y, z, false, false, false, 0.0)
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", heli, math.deg(h))
    end

    local function begin(me: string, job: any): boolean
        local x, y, z, h = spot_behind(M.vehicle_of(me) or me, 50, 45)
        if x == nil then return false end
        job.x, job.y, job.z, job.h = x, y, z, h
        return true
    end

    local function chase(job: any): boolean
        return V.ai("air_support", "TASK::TASK_HELI_CHASE", "h,h,v3->", job.pilot, job.target, 0, 0, 35)
    end

    -- one try did not work: twice more, then the player knows
    local function again(me: string, job: any, why: string)
        M.log("air support: " .. why .. ", try " .. job.try)
        V.clear_air_support(me)
        if job.try < 3 then
            V.air_support_try, V.air_support_want, V.air_support_wait = job.try + 1, true, 1.5
        else
            M.hint("RADIO", "Central : aucun helicoptere disponible pour le moment.", 6)
        end
    end

    -- In flight the task is given again now and then. An aircraft that falls behind is brought up out of sight; when the
    -- game's chase does not move it, the mod steers it like the military aircraft.
    local function fly_on(me: string, job: any, dt: number)
        if not valid(job.heli) or not valid(job.pilot) or M.is_dead(job.pilot) or M.vehicle_of(job.pilot) ~= job.heli then
            V.clear_air_support(me)
            return
        end
        local hx, hy = pos(job.heli)
        local tx, ty, tz = pos(job.target)
        if hx == nil or tx == nil then return end
        local gap = math.sqrt((hx - tx) ^ 2 + (hy - ty) ^ 2)
        if job.fly ~= nil then
            job.fly.want_h = math.atan2(hx - tx, ty - hy)
            job.fly.want_z = tz + 40
            job.fly.want_v = math.clamp((gap - 25) * 1.2, 0, 85)
            V.fly_aircraft(job.heli, job.fly, dt)
        end
        job.t += dt
        if job.t < 3 then return end
        job.t = 0
        if gap > 160 and gap > (job.gap or math.huge) - 20 then -- not getting closer
            local x, y, z, h = spot_behind(job.target, 70, 45)
            if x ~= nil then
                job.lost = (job.lost or 0) + 1
                move(job.heli, x, y, z, h)
                M.log(string.format("air support: %.0f m behind, brought up (%d)", gap, job.lost))
                if job.fly ~= nil then
                    job.fly.x, job.fly.y, job.fly.z, job.fly.h = x, y, z, h
                elseif job.lost >= 2 and V.fly_aircraft ~= nil then
                    job.fly = V.new_flight(x, y, z, h, 30)
                    job.fly.turn, job.fly.accel = 0.9, 18
                    M.log("air support: steered by the mod")
                end
            end
            job.gap = nil
        else
            job.gap = gap
        end
        if job.fly == nil then chase(job) end
    end

    function V.update_air_support(me: string, dt: number)
        if first_update then take_over_pending() end
        if late_cleanup ~= nil then
            local cleanup = late_cleanup
            local job = cleanup.job
            cleanup.t -= dt
            cleanup.poll -= dt
            if cleanup.poll <= 0 then
                cleanup.poll = 0.4
                if job.pilot == nil and job.ped_known ~= nil then
                    job.pilot = matching(around(me, job.x, job.y, job.z, 1), job.ped_known, pilot_model, job, 60)
                    if job.pilot ~= nil then V.delete_entity(job.pilot) end
                end
                if job.heli == nil and job.car_known ~= nil then
                    job.heli = matching(around(me, job.x, job.y, job.z, 2), job.car_known, heli_model, job, 90)
                    if job.heli ~= nil then V.delete_entity(job.heli) end
                end
                if cleanup.t <= 0 or ((job.pilot ~= nil or job.ped_known == nil) and (job.heli ~= nil or job.car_known == nil)) then
                    late_cleanup = nil
                    forget_pending()
                end
            end
        end
        local stop = M.stop()
        if not M.on_duty() or stop == nil or stop.stage ~= "pursuit" or stop.foot or not valid(stop.vehicle) then
            if V.air_support ~= nil or V.air_support_want then V.clear_air_support(me) end
            return
        end
        local job = V.air_support
        if job == nil then
            if not V.air_support_want or late_cleanup ~= nil then return end
            V.air_support_wait = (V.air_support_wait or 0) - dt
            if V.air_support_wait > 0 then return end
            V.air_support_wait = 0.5
            V.air_support_held = (V.air_support_held or 0) + 0.5
            for _, b in V.backups or {} do -- one creation at a time, but the ground units do not hold it for ever
                if (b.phase == "load" or b.phase == "find_car" or b.phase == "find_ped" or b.phase == "crew") and V.air_support_held < 8 then return end
            end
            job = { try = V.air_support_try or 1, target = stop.vehicle, phase = "load", t = 0, poll = 0 }
            V.air_support_want, V.air_support_try, V.air_support_held = false, nil, 0
            if not begin(me, job) then again(me, job, "no position"); return end
            V.air_support = job
            call("STREAMING::REQUEST_MODEL", "u64->", pilot_model)
            call("STREAMING::REQUEST_MODEL", "u64->", heli_model)
        end
        if job.target ~= stop.vehicle then V.clear_air_support(me); return end
        if job.phase == "flight" then fly_on(me, job, dt); return end
        job.t += dt
        job.poll -= dt
        if job.poll > 0 then return end
        job.poll = 0.15
        if job.t > (if job.phase == "load" then 12 else 4) then again(me, job, "timed out at " .. job.phase); return end
        if job.phase == "load" then
            local _, a = call("STREAMING::HAS_MODEL_LOADED", "u64->b", pilot_model)
            local _, b = call("STREAMING::HAS_MODEL_LOADED", "u64->b", heli_model)
            if a ~= true or b ~= true then return end
            begin(me, job) -- the player has driven on since
            job.car_known = known(around(me, job.x, job.y, job.z, 2))
            save_pending(job, me)
            local ok, taken = call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", heli_model, job.x, job.y, job.z, job.h)
            if not ok or taken ~= 1 then
                job.car_known = nil -- 0: the game makes one thing at a time, ask again
                return
            end
            job.phase, job.t = "heli", 0
        elseif job.phase == "heli" then
            local heli = matching(around(me, job.x, job.y, job.z, 2), job.car_known, heli_model, job, 90)
            if heli == nil then return end
            job.heli = heli
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", heli, true, true)
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", heli, true)
            call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", heli, true)
            call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", heli, true, true, false)
            call("VEHICLE::SET_HELI_BLADES_FULL_SPEED", "h->", heli)
            job.phase, job.t = "pilot", 0
        elseif job.phase == "pilot" then
            -- close to the player again: the game makes nobody far away
            local x, y, z, h = spot_behind(M.vehicle_of(me) or me, 35, 40)
            if x == nil then return end
            job.x, job.y, job.z, job.h = x, y, z, h
            move(job.heli, x, y, z, h)
            job.ped_known = known(around(me, x, y, z, 1))
            save_pending(job, me)
            local ok, taken = pcall(V.create_ped, pilot_model, x, y, z + 3, h)
            if not ok or taken ~= 1 then
                job.ped_known = nil
                return
            end
            job.phase, job.t = "board", 0
        elseif job.phase == "board" then
            if job.pilot == nil then
                local ped = matching(around(me, job.x, job.y, job.z, 1), job.ped_known, pilot_model, job, 60)
                if ped == nil then return end
                job.pilot = ped
                forget_pending()
                V.show_spawned_ped(ped)
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                V.keep_driver(ped, true)
                V.scene_friendly = V.scene_friendly or {}
                V.scene_friendly[ped] = true
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, job.heli, -1)
            end
            if M.vehicle_of(job.pilot) ~= job.heli then return end
            V.keep_driver(job.pilot, false)
            if not chase(job) and V.fly_aircraft == nil then again(me, job, "no chase task"); return end
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", job.heli, false)
            job.phase, job.t = "flight", 0
            job.blip = M.mark(job.heli)
            M.hint("RADIO", "Unite aerienne : visuel sur le suspect.", 6)
            if V.say ~= nil then V.say({ "air_tracking" }, true) end
            M.log("air support: Police Maverick is tracking the pursuit")
            call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pilot_model)
            call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", heli_model)
        end
    end
end

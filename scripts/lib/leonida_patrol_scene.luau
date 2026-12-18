-- Leonida Patrol: accident scene (a call with a staged scene, not a suspect), tow truck and
-- ambulance. Part of leonida_patrol.luau; the main script calls the returned function once.
--
-- The accident is built from two real traffic cars near the player (no spawn needed): the
-- second car is moved against the first, both are frozen where they stand, damaged
-- (engine health) and the drivers get out and wait beside them. The player talks to both
-- drivers (what happened, ID, breath test, injuries), examines the scene, cites the
-- driver at fault, and asks for an ambulance and a tow truck. Those two units are spawned
-- 40 m behind the scene (VISE::_CREATE_VEHICLE / _CREATE_PED, as the backup unit), drive up
-- with TASK_VEHICLE_DRIVE_TO_COORD, work for a while and leave. A tow truck that cannot be
-- spawned still takes the cars (they are deleted after a delay). Experimental, untested.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local GameUI = M.GameUI
    local log, hint, call, pos, valid = M.log, M.hint, M.call, M.pos, M.valid
    local dist_between, vehicle_of, is_dead, handle_buf = M.dist_between, M.vehicle_of, M.is_dead, M.handle_buf
    local follow_blip, remove_blip, driver_of, rand, pick = M.follow_blip, M.remove_blip, M.driver_of, M.rand, M.pick
    local add_xp, make_record, is_cop_quiet = M.add_xp, M.make_record, M.is_cop_quiet

    C.SCENE_TALK_M = 4.5 -- walk this close to a driver and the stop key talks
    C.SCENE_MAX_S = 900 -- a scene nobody clears is reassigned after this
    C.SCENE_ABANDON_M = 350
    C.SCENE_UNIT_BEHIND_M = 40
    C.SCENE_TOW_DELAY_S = 30
    C.SCENE_EMS_DELAY_S = 20
    C.SCENE_TOW_WORK_S = 7
    C.SCENE_EMS_WORK_S = 15
    C.SCENE_FINE = 350
    -- vise-validate: model-hash (vehicle catalog of vise-menu: Declasse Ambulance, '80 Interstate Yankee tow truck)
    C.EMS_MODEL = "0x3B0670BEA7102573" -- vise-validate: model-hash
    C.TOW_MODEL = "0x3F0D910B190DB6FC" -- vise-validate: model-hash
    C.MEDIC_PED = "0x7462BBDCEB2B8C3B" -- vise-validate: model-hash; s_m_x_aa_medicalstaff_00
    C.TOW_PED = "0x4A2710A23AF0756A" -- vise-validate: model-hash; s_m_x_aa_towtruckdriver_00 (vise-menu ped catalog)

    V.scene = nil :: any
    V.scene_near = nil :: any -- the driver the player stands next to (talk key)

    local function delete(h: string?)
        if h ~= nil and valid(h) then
            V.keep_driver(h, false)
            V.delete_entity(h)
        end
    end

    local function release_ped(h: string?)
        if h ~= nil and valid(h) and not is_dead(h) then
            V.keep_driver(h, false)
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(h))
        end
    end

    -- ---------------------------------------------------------------------
    -- Service units (ambulance, tow truck)
    -- ---------------------------------------------------------------------
    local function find_near(list: { string }, model: string, x: number, y: number, r: number, want_empty: boolean, skip: { [string]: boolean }?): string?
        for _, h in list do
            local ok_m, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
            if ok_m and type(m) == "string" and m:upper() == model:upper() and not (skip ~= nil and skip[h]) then
                local hx, hy = pos(h)
                if hx ~= nil and ((hx :: number) - x) ^ 2 + ((hy :: number) - y) ^ 2 < r * r then
                    if not want_empty or driver_of(h) == nil then
                        return h
                    end
                end
            end
        end
        return nil
    end

    local function lights_on(car: string)
        local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
        if ok and on ~= true then
            call("VEHICLE::SET_VEHICLE_SIREN", "h,b->", car, true) -- toggle
        end
        call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", car, true)
    end

    local function end_unit(u: any, gone: boolean)
        remove_blip(u.blip)
        for _, m in { u.model, u.ped_model } do
            if m ~= nil then
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", m)
            end
        end
        if gone or not u.ready or u.car == nil or u.ped == nil or not valid(u.car) or not valid(u.ped) then
            delete(u.ped)
            delete(u.car)
        else
            call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", u.car, false)
            V.ai("release", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", u.ped, u.car, 12.0, C.STYLE_NORMAL, false)
            V.keep_driver(u.ped, false)
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(u.ped))
            call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", handle_buf(u.car))
        end
    end

    -- a unit on its way: waits `delay` s (the ETA), then spawns behind the scene and drives up
    local function new_unit(sc: any, role: string)
        local ems = role == "ems"
        local u: any = {
            role = role, phase = "wait", t = 0, delay = if ems then C.SCENE_EMS_DELAY_S else C.SCENE_TOW_DELAY_S,
            model = if ems then C.EMS_MODEL else C.TOW_MODEL,
            ped_model = if ems then C.MEDIC_PED else C.TOW_PED,
            task_t = 99,
        }
        sc.units[role] = u
        hint("DISPATCH", string.format("%s est en route, environ %d secondes.",
            if ems then "An ambulance" else "A tow truck", u.delay), 6)
        V.say({ "j_enroute" })
        return u
    end

    -- A unit that cannot be sent is a failure, said out loud (2026-12-14: the old "fake" finish removed the cars after a delay as if
    -- a truck had come, which hid that nothing was ever spawned). Nothing is towed / treated, the request can be made again.
    local function fail_unit(sc: any, u: any, text: string)
        log(string.format("scene: %s unit FAILED in phase '%s' after %.1f s: %s", u.role, tostring(u.phase), u.t, text))
        end_unit(u, true)
        u.car, u.ped = nil, nil
        u.phase = "failed"
        if sc.units[u.role] == u then
            sc.units[u.role] = nil -- the menu offers it again
        end
        hint("DISPATCH", string.format("Aucun %s n'a pu etre envoye (%s). Reessayez dans un instant.",
            if u.role == "tow" then "tow truck" else "ambulance", text), 6)
    end

    local function tow_away(sc: any)
        for _, a in sc.actors do
            if a.car ~= nil and valid(a.car) then
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", a.car, false)
                delete(a.car)
                a.car = nil
            end
        end
        sc.towed = true
        hint("DISPATCH", if sc.service then "La voiture a ete remorquee." else "Les deux voitures ont ete remorquees.", 4)
    end

    local function treat(sc: any)
        if sc.service then
            sc.heal()
            return
        end
        for _, a in sc.actors do
            if a.injured then
                a.treated = true
            end
        end
        sc.ems_done = true
        hint("PARAMEDICAUX", "Le conducteur blesse a ete soigne sur place.", 5)
    end

    local function update_unit(sc: any, u: any, me: string, dt: number)
        u.t += dt
        if u.phase == "wait" then
            if u.t < u.delay then
                return
            end
            -- on a road close to the PLAYER: the game's nearby lists (where the new vehicle is picked up) only reach 50-66 m
            local sx, sy, sz, sh, how = V.unit_spot(me)
            if sx == nil then
                fail_unit(sc, u, tostring(how))
                return
            end
            u.x, u.y, u.z, u.h = sx :: number, sy :: number, sz :: number, sh :: number
            u.known = {}
            for _, v in M.nearby_vehicles(me) do
                u.known[v] = true
            end
            for _, p in V.nearby_peds(me) do
                u.known[p] = true
            end
            call("STREAMING::REQUEST_MODEL", "u64->", u.model)
            call("STREAMING::REQUEST_MODEL", "u64->", u.ped_model)
            u.phase, u.t = "load", 0
            local mx, my = pos(me)
            log(string.format("scene: %s unit: spawn spot %s, %.0f m from you, models requested (%s / %s)", u.role, tostring(how),
                if mx ~= nil then math.sqrt((u.x - (mx :: number)) ^ 2 + (u.y - (my :: number)) ^ 2) else -1, u.model, u.ped_model))
            return
        end
        if u.phase == "load" then
            local ok_l, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", u.model)
            local ok_p, ped_loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", u.ped_model)
            if ok_l and loaded == true and ok_p and ped_loaded == true then
                local ok, taken = pcall(vise.native.call, "VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", u.model, u.x, u.y, u.z, u.h)
                if ok and taken == 0 then
                    return
                end
                if ok and taken == 1 then
                    u.phase, u.t = "find_car", 0
                    log(string.format("scene: %s unit: models loaded, vehicle request taken by the game", u.role))
                    return
                end
                fail_unit(sc, u, "the game refused the vehicle (" .. tostring(if ok then taken else "error") .. ")")
            elseif u.t > 8 then
                fail_unit(sc, u, string.format("model did not load (vehicle %s, driver %s)", tostring(ok_l and loaded), tostring(ok_p and ped_loaded)))
            end
            return
        end
        if u.phase == "find_car" then
            local cars = M.nearby_vehicles(me)
            local car = find_near(cars, u.model, u.x, u.y, 30, true, u.known)
            if car ~= nil then
                u.car = car
                V.stage_unit_vehicle(car, true)
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
                for _, ped in V.nearby_peds(me) do
                    u.known[ped] = true
                end
                local cx, cy, cz = pos(car)
                if cx ~= nil then
                    u.x, u.y, u.z = cx :: number, cy :: number, cz :: number -- it may have snapped to a lane
                end
                local ok, taken = pcall(vise.native.call, "VISE::_CREATE_PED", "u64,v3,f32->i32", u.ped_model, u.x + 2.5, u.y, u.z + 0.3, 0.0)
                if ok and taken == 1 then
                    u.phase, u.t = "find_ped", 0
                    log(string.format("scene: %s unit: vehicle found after the request, driver requested", u.role))
                else
                    fail_unit(sc, u, "the game refused the driver (" .. tostring(if ok then taken else "error") .. ")")
                end
            elseif u.t > 10 then
                fail_unit(sc, u, string.format("vehicle not found within 30 m of the spawn spot (list: %d cars, model anywhere in it: %s)",
                    #cars, tostring(find_near(cars, u.model, 0, 0, 1e9, false, u.known) ~= nil)))
            end
            return
        end
        if u.phase == "find_ped" then
            local peds = V.nearby_peds(me)
            local ped = find_near(peds, u.ped_model, u.x, u.y, 40, false, u.known)
            if ped ~= nil and vehicle_of(ped) == nil then
                u.ped = ped
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
                V.keep_driver(ped, true)
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, u.car, -1)
                u.phase, u.t = "seat", 0
            elseif u.t > 10 then
                fail_unit(sc, u, string.format("driver not found within 40 m of the vehicle (list: %d people)", #peds))
            end
            return
        end
        if u.phase == "done" or u.phase == "failed" then
            return
        end
        if u.ped == nil or u.car == nil or not valid(u.ped) or not valid(u.car) or is_dead(u.ped) then
            fail_unit(sc, u, "unit lost")
            return
        end
        if u.phase == "seat" then
            if driver_of(u.car) == u.ped then
                V.show_spawned_ped(u.ped)
                V.stage_unit_vehicle(u.car, false)
                call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", u.car, true, true, false)
                if u.role == "ems" then
                    lights_on(u.car)
                end
                u.blip = follow_blip(u.car, C.COLOR_WHITE)
                u.ready, u.phase, u.t, u.task_t, u.log_t = true, "drive", 0, 99, 0
                log(string.format("scene: %s unit: driver confirmed, driving to the scene", u.role))
            elseif u.t > 2.5 then
                fail_unit(sc, u, "le conducteur n'a pas pris le volant")
            end
            return
        end
        local tx, ty, tz = sc.x - sc.fx * 12, sc.y - sc.fy * 12, sc.z
        if u.phase == "drive" then
            local d = math.huge
            local cx, cy = pos(u.car)
            if cx ~= nil then
                d = math.sqrt(((cx :: number) - tx) ^ 2 + ((cy :: number) - ty) ^ 2)
            end
            if d <= 25 then
                call("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", u.car, 8.0, 5, false, false)
                call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", u.car, true)
                u.phase, u.t = "work", 0
                log(string.format("scene: %s unit: arrived, %.0f m from the target", u.role, d))
                hint("RADIO", if u.role == "ems" then "Les ambulanciers sont sur place." else "La depanneuse est sur place.", 4)
                return
            end
            u.log_t = (u.log_t or 0) + dt
            if u.log_t >= 10 then
                u.log_t = 0
                log(string.format("scene: %s unit: %.0f m to go, %.0f s on the way, speed %.1f m/s", u.role, d, u.t, M.speed(u.car)))
            end
            if u.t > 120 then
                fail_unit(sc, u, string.format("could not reach the scene in 120 s, %.0f m short", d))
                return
            end
            u.task_t += dt
            if u.task_t >= 5 then
                u.task_t = 0
                V.ai("pull", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
                    u.ped, u.car, tx, ty, tz, 20.0, 1, 0, C.STYLE_NORMAL, 6.0, 12.0)
            end
            return
        end
        if u.phase == "work" then
            local work = if u.role == "tow" then C.SCENE_TOW_WORK_S else C.SCENE_EMS_WORK_S
            if u.t >= work then
                if u.role == "tow" then
                    tow_away(sc)
                else
                    treat(sc)
                end
                log("scene: " .. u.role .. " unit: job done, leaving")
                end_unit(u, false)
                u.phase = "done"
                u.car, u.ped = nil, nil
            end
        end
    end

    -- ---------------------------------------------------------------------
    -- The scene
    -- ---------------------------------------------------------------------
    C.SCENE_BLAME = {
        "He braked out of nowhere!",
        "The light was green for me, I swear.",
        "She cut me off, I had no time to react.",
        "I didn't even see them.",
    }

    local function new_actor(car: string, ped: string, at_fault: boolean): any
        local rec = make_record({ contraband = 0.05, warrant = 0.06 })
        if at_fault then
            if rand() < 0.28 then
                rec.bac = math.floor((0.09 + rand() * 0.09) * 100 + 0.5) / 100
                rec.dui = true
            end
            if rand() < 0.15 then
                rec.license = "Suspended"
            end
            rec.honest = rand() < 0.25
            rec.nervous = rand() < 0.7
        else
            rec.bac, rec.dui = 0.0, false
            rec.honest, rec.nervous = true, false
        end
        return { car = car, ped = ped, rec = rec, at_fault = at_fault, injured = false, treated = false,
            cited = false, out = false, told = false, examined = false }
    end

    function V.begin_scene(me: string, kind: any, _place: any?): boolean
        if V.scene ~= nil then
            return false
        end
        local mine = vehicle_of(me)
        local cands: { any } = {}
        for _, h in M.nearby_vehicles(me) do
            if h ~= mine and valid(h) and (V.backup == nil or h ~= (V.backup :: any).car) then
                local drv = driver_of(h)
                if drv ~= nil and drv ~= me and not is_cop_quiet(drv) then
                    local d = dist_between(me, h)
                    if d >= 8 and d <= 95 then
                        table.insert(cands, { h = h, drv = drv, d = d })
                    end
                end
            end
        end
        if #cands < 2 then
            log(string.format("scene: only %d usable cars near, no accident", #cands))
            return false
        end
        table.sort(cands, function(a: any, b: any): boolean return a.d < b.d end)
        local A, B = cands[1], cands[2]
        local ax, ay, az = pos(A.h)
        local ok_f, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", A.h)
        if ax == nil or not ok_f or type(fx) ~= "number" or type(fy) ~= "number" then
            return false
        end
        local f_x, f_y = fx :: number, fy :: number
        local heading = math.deg(math.atan2(-f_x, f_y))
        for _, c in { A, B } do
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", c.h, true, true)
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", c.drv, true, true)
            V.keep_driver(c.drv, true)
        end
        -- car B ends up against the back of car A, a little turned and to the right
        local bx = (ax :: number) - f_x * 6.2 + f_y * 0.4
        local by = (ay :: number) - f_y * 6.2 - f_x * 0.4
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", B.h, bx, by, (az :: number) + 0.3, false, false, false, 0.0)
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", B.h, heading + 7)
        -- not frozen yet (2026-12-13: a car frozen at the old height hung in the air): both cars drop onto their wheels
        -- first, settle() freezes them 0.6 s later
        for _, c in { A, B } do
            call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", c.h, false, true, true)
            call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", c.h, true)
            call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", c.h, false, 0, false)
        end
        call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", A.h, 250.0)
        call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", B.h, 400.0)

        local rear = rand() < 0.7 -- B hit A from behind, else A backed into B
        local fault_i = if rear then 2 else 1
        local actors = {
            new_actor(A.h, A.drv, fault_i == 1),
            new_actor(B.h, B.drv, fault_i == 2),
        }
        -- somebody may be hurt, more likely the driver who is not at fault
        local hurt = if rand() < 0.65 then (if rand() < 0.7 then 3 - fault_i else fault_i) else 0
        if hurt > 0 then
            actors[hurt].injured = true
        end
        V.scene = {
            kind = kind, actors = actors, rear = rear, fault_i = fault_i, t = 0, phase = "settle",
            x = ax :: number, y = ay :: number, z = az :: number, fx = f_x, fy = f_y, heading = heading,
            units = {}, towed = false, ems_done = false, blip = follow_blip(A.h, C.COLOR_RED), mistakes = 0,
        }
        log(string.format("scene: accident staged, %s, fault %d, hurt %d", if rear then "rear-end" else "reversed", fault_i, hurt))
        hint("ACCIDENT DE LA CIRCULATION", "Deux voitures sont entrees en collision. Parlez aux deux conducteurs.", 7)
        return true
    end

    local function actor_label(sc: any, i: number): string
        return sc.actors[i].rec.name
    end

    -- drivers get out through the door a moment after the cars were put in place
    -- (TASK_LEAVE_ANY_VEHICLE, group "leave"); anyone still inside after 5 s is warped out
    local function settle(sc: any)
        for _, a in sc.actors do
            if a.car ~= nil and valid(a.car) then
                call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", a.car, false, 0, false)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", a.car, true)
            end
            if valid(a.ped) and not is_dead(a.ped) then
                V.keep_driver(a.ped, true)
                if not V.ai("leave", "TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", a.ped, 0, 0) then
                    call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", a.ped)
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", a.ped, false, false)
                end
            end
        end
        sc.phase, sc.t = "exiting", 0
    end

    local function finish_exit(sc: any)
        for _, a in sc.actors do
            if valid(a.ped) and not is_dead(a.ped) then
                if vehicle_of(a.ped) ~= nil then
                    call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", a.ped)
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", a.ped, false, false)
                    V.keep_driver(a.ped, true)
                end
                a.out = true
            end
            if a.car ~= nil and valid(a.car) then
                call("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", a.car, 0, false, false)
            end
        end
        sc.phase = "active"
    end

    -- the scene ends: persons and cars are handed back to the game (frozen cars must be unfrozen!)
    function V.clear_scene(gone: boolean, why: string?)
        local sc = V.scene
        if sc == nil then
            return
        end
        V.scene, V.scene_near = nil, nil
        remove_blip(sc.blip)
        for _, a in sc.actors do
            if a.car ~= nil and valid(a.car) then
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", a.car, false)
                call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", a.car, false)
                call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", handle_buf(a.car))
            end
            release_ped(a.ped)
        end
        for _, u in sc.units do
            if u.phase ~= "done" and u.phase ~= "failed" and u.phase ~= "fake" and u.phase ~= "wait" then
                end_unit(u, gone)
            end
        end
        log("scene: cleared (" .. tostring(why) .. ")")
        if why ~= nil then
            hint("DISPATCH", why, 5)
        end
    end

    -- the player says the scene is done: rate what was done
    local function finish(sc: any)
        local fa = sc.actors[sc.fault_i]
        local xpv, notes = 30, {}
        if fa.cited then
            xpv += 40
            table.insert(notes, "right driver cited")
        else
            local wrong = false
            for i, a in sc.actors do
                if i ~= sc.fault_i and a.cited then
                    wrong = true
                end
            end
            if wrong then
                xpv -= 60
                table.insert(notes, "wrong driver cited")
            else
                V.change_rep(-2, "pas de citation lors d'un accident")
                table.insert(notes, "nobody cited")
            end
        end
        for _, a in sc.actors do
            if a.injured and not a.treated then
                xpv -= 50
                V.change_rep(-6, "laisse une personne blessee sans ambulance")
                table.insert(notes, "injured driver not treated")
                break
            elseif a.injured then
                xpv += 30
            end
        end
        if sc.towed then
            xpv += 20
        end
        log("scene: finished, " .. table.concat(notes, ", ") .. string.format(", %d XP", xpv))
        add_xp(xpv, "scene d'accident degagee")
        V.clear_scene(false, "Scene degagee. La depeche vous remercie, officier.")
        V.say({ "j_clear" })
    end

    local function cite(sc: any, i: number)
        local a = sc.actors[i]
        if a.cited then
            hint("CONTRAVENTION", a.rec.name .. " a deja une citation.", 4)
            return
        end
        a.cited = true
        local right = i == sc.fault_i
        V.note("ticket", right, right and a.examined)
        hint("CONTRAVENTION", string.format("%s : non-controle du vehicule ($%d).%s", a.rec.name, C.SCENE_FINE,
            if right then "" else " (the other driver was at fault)"), 6)
    end

    local function story(sc: any, i: number): string
        local a = sc.actors[i]
        local other = sc.actors[3 - i]
        local text: string
        if a.at_fault then
            text = if a.rec.honest then "J'ai regarde mon telephone pendant une seconde. C'est ma faute."
                else pick(C.SCENE_BLAME)
        elseif sc.rear then
            text = "J'ai ete arrete pour la lumiere et " .. other.rec.name .. " est entre directement dans mon dos."
        else
            text = other.rec.name .. " soudainement recule dans ma voiture. Je ne pouvais pas m'ecarter."
        end
        if a.injured then
            text ..= " (holds their neck)"
        end
        if a.rec.bac >= 0.05 and a.at_fault then
            text ..= " (smells of alcohol)"
        end
        return text
    end

    local function open_scene_menu(i: number)
        local sc = V.scene
        if sc == nil or V.talk_open then
            return
        end
        local a = sc.actors[i]
        local rows = {
            "Que s'est-il passe ?",
            "Demander le permis et les papiers",
            "Test d'alcoolemie",
            "Test de depistage",
            "Verifiez les blessures",
            "Examinez la scene",
            { text = "Envoyez une ambulance", enabled = sc.units.ems == nil and not sc.ems_done },
            { text = "Demander une depanneuse", enabled = sc.units.tow == nil and not sc.towed },
            { text = string.format("Verbaliser le conducteur ($%d)", C.SCENE_FINE), enabled = not a.cited },
            { text = "Arreter pour conduite en etat d'ivresse", enabled = a.rec.bac >= C.LEGAL_BAC and not a.arrested },
            "Cloturer l'intervention",
        }
        local ok, err = GameUI.menu(rows, {
            on_select = function(index: number)
                V.talk_open = false
                local cur = V.scene
                if cur == nil or cur ~= sc then
                    return
                end
                if index == 1 then
                    a.told = true
                    hint(string.upper(a.rec.name), story(sc, i), 9)
                elseif index == 2 then
                    a.rec.checked = true
                    hint("VERIFICATION D'IDENTITE", V.id_text(a.rec), 12)
                    V.show_license(a.rec)
                    V.radio_id(a.rec)
                elseif index == 3 then
                    V.breath_test(a.rec)
                elseif index == 4 then
                    V.drug_test(a.rec)
                elseif index == 5 then
                    if a.injured then
                        hint("BLESSURES", a.rec.name .. " a des douleurs au cou et une coupure a la tete. Il faut une ambulance.", 7)
                    else
                        hint("BLESSURES", a.rec.name .. " dit qu'ils ne sont pas blesses.", 5)
                    end
                elseif index == 6 then
                    for _, x in sc.actors do
                        x.examined = true
                    end
                    local n1, n2 = actor_label(sc, 1), actor_label(sc, 2)
                    if sc.rear then
                        hint("LA SCENE", string.format("L'avant du %s est ecrase et les traces de derapage se terminent derriere la voiture du %s. %s a frappe %s par derriere.",
                            n2, n1, n2, n1), 10)
                    else
                        hint("LA SCENE", string.format("L'arriere du %s est ecrase contre l'avant du %s et il n'y a aucune trace de derapage. %s sauvegarde dans %s.",
                            n1, n2, n1, n2), 10)
                    end
                elseif index == 7 then
                    new_unit(sc, "ems")
                elseif index == 8 then
                    new_unit(sc, "tow")
                elseif index == 9 then
                    cite(sc, i)
                elseif index == 10 then
                    a.arrested = true
                    V.note("arrest", a.rec.breath_tested == true)
                    add_xp(if a.rec.breath_tested then 80 else 20, "Arrestation pour conduite en etat d'ebriete lors d'un accident")
                    hint("ARRESTATION", a.rec.name .. " est emporte par transport.", 5)
                    release_ped(a.ped)
                    delete(a.ped)
                    a.ped = nil
                    V.scene_near = nil
                elseif index == 11 then
                    finish(sc)
                end
            end,
            on_cancel = function()
                V.talk_open = false
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("scene menu: " .. tostring(err))
        end
    end

    -- ---------------------------------------------------------------------
    -- Services on request (menu "Request backup"): an ambulance comes to the officer, a tow truck takes the car of the
    -- current stop or of the last arrest. They reuse the scene units (same spawn, drive, work and leave steps) with a
    -- small scene of their own (V.services); one of each at a time.
    -- ---------------------------------------------------------------------
    V.services = {} :: { any }
    V.last_arrest_car = nil :: string?

    local function service_active(role: string): boolean
        for _, sv in V.services do
            if sv.units[role] ~= nil then
                return true
            end
        end
        return false
    end

    function V.request_service(me: string, role: string)
        if V.scene ~= nil then
            hint("DISPATCH", "Utilisez le menu scene lors de l'accident : parlez a un conducteur.", 5)
            return
        end
        if service_active(role) then
            hint("DISPATCH", if role == "ems" then "Une ambulance est deja en route." else "Une depanneuse est deja en route.", 4)
            return
        end
        local x, y, z = pos(me)
        if x == nil then
            return
        end
        local target = nil :: string?
        if role == "tow" then
            local st = M.stop()
            if st ~= nil and not st.foot and st.vehicle ~= nil and valid(st.vehicle) then
                target = st.vehicle
            elseif V.last_arrest_car ~= nil and valid(V.last_arrest_car) and driver_of(V.last_arrest_car) == nil
                and dist_between(me, V.last_arrest_car) < 150 then
                target = V.last_arrest_car
            end
            if target == nil then
                hint("DISPATCH", "Pas de voiture a remorquer : arretez un conducteur ou arretez-le d'abord.", 5)
                return
            end
            x, y, z = pos(target)
            if x == nil then
                return
            end
        end
        local src = if target ~= nil then target else (vehicle_of(me) or me)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", src)
        if not ok or type(fx) ~= "number" or type(fy) ~= "number" then
            fx, fy = 0, 1
        end
        local sv: any = {
            service = true, t = 0, units = {}, towed = false, ems_done = false,
            x = x :: number, y = y :: number, z = z :: number, fx = fx :: number, fy = fy :: number,
            heading = math.atan2(-(fx :: number), fy :: number),
            actors = if target ~= nil then { { car = target } } else {},
            heal = function()
                local ok_max, max_hp = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", me)
                if ok_max and type(max_hp) == "number" and max_hp > 0 then
                    call("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", me, max_hp,
                        "0x0000000000000000", "0x0000000000000000", false, false)
                end
                hint("PARAMEDICAUX", "Vous avez ete rafistole sur place.", 5)
            end,
        }
        table.insert(V.services, sv)
        new_unit(sv, role)
        log("service: " .. role .. " requested")
    end

    function V.update_services(me: string, dt: number)
        local keep = {}
        for _, sv in V.services do
            local live = false
            for _, u in sv.units do
                update_unit(sv, u, me, dt)
                if u.phase ~= "done" and u.phase ~= "failed" then
                    live = true
                end
            end
            if live then
                table.insert(keep, sv)
            end
        end
        V.services = keep
    end

    function V.clear_services(gone: boolean)
        for _, sv in V.services do
            for _, u in sv.units do
                if u.phase ~= "done" and u.phase ~= "failed" and u.phase ~= "fake" and u.phase ~= "wait" then
                    end_unit(u, gone)
                end
            end
        end
        V.services = {}
    end

    -- Alt+B, LB + D-pad Down in the field, or the F4 service menu.
    function V.open_backup_menu(me: string)
        if V.cop_menu_open or GameUI.is_menu_open() then
            return
        end
        log("backup: menu requested")
        local ok, err = GameUI.menu({
            "Renforts de police",
            "Ambulance",
            "Depanneuse",
        }, {
            on_select = function(index: number)
                V.talk_open = false
                if index == 1 then
                    V.want_police_backup = true
                elseif index == 2 then
                    V.want_service = "ems"
                elseif index == 3 then
                    V.want_service = "tow"
                end
            end,
            on_cancel = function()
                V.talk_open = false
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("backup menu: " .. tostring(err))
        end
    end

    -- the stop key next to a driver of the scene
    function V.open_scene_talk()
        local sc = V.scene
        local near = V.scene_near
        if sc == nil or near == nil then
            return false
        end
        for i, a in sc.actors do
            if a == near then
                open_scene_menu(i)
                return true
            end
        end
        return false
    end

    -- the HUD block of an active scene
    function V.scene_hud(h: any, me: string)
        local sc = V.scene
        if sc == nil then
            return
        end
        h.head = "ACCIDENT DE LA CIRCULATION"
        local parts = {}
        local function unit_text(role: string, name: string, done: boolean)
            local u = sc.units[role]
            if done then
                table.insert(parts, name .. " DONE")
            elseif u ~= nil then
                table.insert(parts, name .. (if u.phase == "work" then " ON SCENE" else " EN ROUTE"))
            end
        end
        unit_text("ems", "AMBULANCE", sc.ems_done)
        unit_text("tow", "TOW", sc.towed)
        local px, py = pos(me)
        local dm = if px ~= nil then math.sqrt(((px :: number) - sc.x) ^ 2 + ((py :: number) - sc.y) ^ 2) else 0
        h.sub = if #parts > 0 then table.concat(parts, "  ·  ") else nil
        h.dist = V.fmt_dist(dm)
        if V.scene_near ~= nil then
            local near: any = V.scene_near
            h.status = "Parlez a " .. near.rec.name
            h.prompt = { key = "stop", label = "Parler au conducteur" }
        else
            h.status = "Approchez-vous des conducteurs a cote des voitures"
        end
        h.prompt2 = { key = "finish", label = "Quitter l'appel" }
    end

    function V.update_scene(me: string, dt: number)
        if V.want_service ~= nil then
            local role = V.want_service
            V.want_service = nil
            V.request_service(me, role)
        end
        V.update_services(me, dt)
        local sc = V.scene
        if sc == nil then
            return
        end
        sc.t += dt
        if sc.phase == "settle" then
            if sc.t >= 0.6 then
                settle(sc)
            end
            return
        end
        if sc.phase == "exiting" then
            local all_out = true
            for _, a in sc.actors do
                if valid(a.ped) and not is_dead(a.ped) and vehicle_of(a.ped) ~= nil then
                    all_out = false
                end
            end
            if all_out or sc.t > 5 then
                finish_exit(sc)
            end
            return
        end
        if sc.t > C.SCENE_MAX_S then
            V.clear_scene(false, "L'accident a ete gere par une autre unite.")
            return
        end
        local mx, my = pos(me)
        if mx ~= nil and math.sqrt(((mx :: number) - sc.x) ^ 2 + ((my :: number) - sc.y) ^ 2) > C.SCENE_ABANDON_M and sc.t > 30 then
            V.clear_scene(false, "Vous avez quitte l'accident. Une autre unite a pris le relais.")
            V.change_rep(-3, "a quitte une scene d'accident")
            return
        end
        for _, u in sc.units do
            update_unit(sc, u, me, dt)
        end
        -- which driver is the player next to (on foot)
        local near = nil
        if vehicle_of(me) == nil then
            local best = C.SCENE_TALK_M
            for _, a in sc.actors do
                if a.ped ~= nil and valid(a.ped) and not is_dead(a.ped) then
                    local d = dist_between(me, a.ped)
                    if d <= best then
                        best, near = d, a
                    end
                end
            end
        end
        V.scene_near = near
    end
end

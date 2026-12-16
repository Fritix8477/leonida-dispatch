-- Multi-suspect dispatch calls. Queue one game spawn and one weapon request
-- at a time, then start the combat tasks once the whole scene is ready.
return function(M: any)
    local V = M.V
    local call, hint, log = M.call, M.hint, M.log
    local pos, valid, is_dead = M.pos, M.valid, M.is_dead
    local pool = require("leonida_patrol_pool")
    local cleanup_pending: any = nil

    local function spawned_near(me: string, pending: any): string?
        local best, score = nil, 7 ^ 2
        for _, ped in V.nearby_peds(me) do
            if ped ~= me and not pending.known[ped] and valid(ped) then
                local x, y, z = pos(ped)
                if x ~= nil and math.abs((z :: number) - pending.z) < 3 then
                    local d2 = ((x :: number) - pending.x) ^ 2 + ((y :: number) - pending.y) ^ 2
                    if d2 < score then
                        local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
                        if ok and model == pending.model then
                            best, score = ped, d2
                        end
                    end
                end
            end
        end
        return best
    end

    local function erase(ped: string)
        if valid(ped) then
            V.keep_driver(ped, false)
            V.delete_entity(ped)
        end
    end

    function V.clear_shootout(me: string?, reason: string?, unloading: boolean?)
        local scene = V.shootout
        if scene == nil then
            return
        end
        V.shootout = nil
        local pending = scene.pending
        if pending ~= nil and pending.phase ~= "arm" then
            call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pending.model)
            if pending.phase == "find" and me ~= nil then
                local ped = spawned_near(me, pending)
                if ped ~= nil then
                    erase(ped)
                elseif not unloading then
                    pending.timer = 3
                    cleanup_pending = pending
                end
            end
        end
        for _, actor in scene.actors do
            erase(actor.ped)
        end
        if reason ~= nil then
            hint("DISPATCH", reason, 6)
        end
        if not unloading then
            M.next_call()
        end
    end

    local function find_spots(place: any, count: number): { any }
        local spots = {}
        local lead = M.rand() * math.pi * 2
        for i = 0, 15 do
            local angle = lead + i * math.pi / 4
            local radius = if i < 8 then 10 else 16
            local x, y = place.x + math.cos(angle) * radius, place.y + math.sin(angle) * radius
            local z = V.ground_z(x, y, place.z)
            if z ~= nil and math.abs(z - place.z) <= 2.5 then
                local gap = true
                for _, other in spots do
                    if (x - other.x) ^ 2 + (y - other.y) ^ 2 < 5 ^ 2 then
                        gap = false
                        break
                    end
                end
                if gap then
                    table.insert(spots, { x = x, y = y, z = z + 0.4, h = angle + math.pi })
                    if #spots == count then
                        break
                    end
                end
            end
        end
        return spots
    end

    function V.begin_shootout(me: string, kind: any, place: any): boolean
        if V.shootout ~= nil or cleanup_pending ~= nil or V.native_give == nil or is_dead(me) then
            return false
        end
        local count = kind.shootout[1] + kind.shootout[2]
        local spots = find_spots(place, count)
        if #spots < count then
            log("shootout: no usable ground near " .. tostring(place.name))
            return false
        end
        V.shootout = { kind = kind, place = place, spots = spots, actors = {}, elapsed = 0, phase = "prepare", left = count }
        hint("DISPATCH", "Sur place. Plusieurs suspects armes ont ete signales.", 6)
        return true
    end

    local function update_prepare(me: string, s: any, dt: number): boolean
        local i = #s.actors + 1
        local pending = s.pending
        if pending == nil then
            local spot = s.spots[i]
            local model = "0x" .. M.pick(pool.peds_m)
            call("STREAMING::REQUEST_MODEL", "u64->", model)
            s.pending = { x = spot.x, y = spot.y, z = spot.z, h = spot.h, model = model, phase = "load", timer = 0 }
            return true
        end
        pending.timer += dt
        if pending.phase == "arm" then
            if pending.armed ~= nil then
                if not pending.armed then
                    return false
                end
                s.pending = nil
                if #s.actors == #s.spots then
                    s.phase, s.elapsed, s.check = "fight", 0, 0
                    for _, actor in s.actors do
                        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", actor.ped, false)
                    end
                    hint("DISPATCH", "Coups de feu sur place. Securisez le secteur.", 6)
                end
            elseif pending.timer > 6 then
                return false
            end
        elseif pending.phase == "load" then
            local ok, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", pending.model)
            if ok and loaded == true then
                pending.known = {}
                for _, ped in V.nearby_peds(me) do
                    pending.known[ped] = true
                end
                local accepted, taken = call("VISE::_CREATE_PED", "u64,v3,f32->i32",
                    pending.model, pending.x, pending.y, pending.z, pending.h)
                if not accepted or (taken ~= 0 and taken ~= 1) then
                    return false
                end
                if taken == 1 then
                    pending.phase, pending.timer = "find", 0
                end
            end
            if pending.timer > 6 then
                return false
            end
        else
            local ped = spawned_near(me, pending)
            if ped ~= nil then
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pending.model)
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
                V.keep_driver(ped, true)
                table.insert(s.actors, { ped = ped, team = if i <= s.kind.shootout[1] then 1 else 2 })
                pending.phase, pending.timer = "arm", 0
                local weapon = if s.kind.long_gun and i == 1 then "smg" else "pistol"
                if not V.native_give(ped, weapon, { timeout = 5, on_done = function(has) pending.armed = has end }) then
                    return false
                end
            elseif pending.timer > 4 then
                return false
            end
        end
        return true
    end

    function V.update_shootout(me: string, dt: number)
        if cleanup_pending ~= nil then
            local ped = spawned_near(me, cleanup_pending)
            cleanup_pending.timer -= dt
            if ped ~= nil then erase(ped) end
            if ped ~= nil or cleanup_pending.timer <= 0 then cleanup_pending = nil end
        end
        local s = V.shootout
        if s == nil then
            return
        end
        s.elapsed += dt
        if is_dead(me) or s.elapsed > 145 or M.place_dist(me, s.place) > 160 then
            V.clear_shootout(me, "Intervention interrompue. Le central reprend le secteur.")
            return
        end
        if s.phase == "prepare" then
            if not update_prepare(me, s, dt) then
                V.clear_shootout(me, "Impossible de poursuivre cette intervention. Appel clos.")
            end
            return
        end
        s.check -= dt
        if s.check > 0 then
            return
        end
        s.check = 1.0
        local alive = {}
        for _, actor in s.actors do
            if valid(actor.ped) and not is_dead(actor.ped) then
                table.insert(alive, actor)
            end
        end
        s.left = #alive
        if s.left == 0 then
            M.add_xp(80, "secteur securise")
            V.clear_shootout(me, "Code 4. Le secteur est securise.")
            return
        end
        for _, actor in alive do
            if actor.target == nil or not valid(actor.target) or is_dead(actor.target) or s.elapsed >= actor.refresh then
                local target, best = me, math.huge
                for _, other in alive do
                    if other.team ~= actor.team then
                        local d = M.dist_between(actor.ped, other.ped)
                        if d < best then target, best = other.ped, d end
                    end
                end
                if not V.ai("combat", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", actor.ped, target, 0, 16, 6000, 0) then
                    V.clear_shootout(me, "Combat indisponible sur cette session. Appel clos.")
                    return
                end
                actor.target, actor.refresh = target, s.elapsed + 6
            end
        end
    end
end

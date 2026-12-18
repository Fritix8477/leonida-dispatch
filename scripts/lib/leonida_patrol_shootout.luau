-- Multi-suspect dispatch calls. Queue one spawn and one weapon request at a time.
-- Armed actors can engage the officer while the rest of the scene is still being prepared.
return function(M: any)
    local V = M.V
    local call, hint, log = M.call, M.hint, M.log
    local pos, valid, is_dead = M.pos, M.valid, M.is_dead
    local pool = require("leonida_patrol_pool")

    local close_distance = 32
    local max_prepare_time = 40
    local hostile_group = 0xC9FFCC0C -- joaat("lp_shootout_hostiles")
    local cleanup_pending: any = nil

    local function spawned_near(me: string, pending: any): string?
        local best, score = nil, math.huge
        for _, ped in V.nearby_peds(me) do
            if ped ~= me and not pending.known[ped] and valid(ped) then
                local x, y, z = pos(ped)
                if x ~= nil and y ~= nil and z ~= nil then
                    local horizontal = (x - pending.x) ^ 2 + (y - pending.y) ^ 2
                    local distance = horizontal + (z - pending.z) ^ 2
                    if horizontal < 10 ^ 2 and distance < score then
                        local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
                        if ok and type(model) == "string" and string.upper(model) == string.upper(pending.model) then
                            best, score = ped, distance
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

    local function release_model(pending: any)
        if pending.model_held then
            call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pending.model)
            pending.model_held = false
        end
    end

    local function discard_pending(s: any, me: string?, unloading: boolean?)
        local pending = s.pending
        s.pending = nil
        if pending == nil then
            return
        end
        release_model(pending)
        if pending.ped ~= nil then
            erase(pending.ped)
        elseif pending.phase == "find" and me ~= nil then
            local ped = spawned_near(me, pending)
            if ped ~= nil then
                erase(ped)
            elseif not unloading then
                cleanup_pending = pending
                pending.timer, pending.poll = 2.5, 0
            end
        end
    end

    function V.clear_shootout(me: string?, reason: string?, unloading: boolean?)
        local s = V.shootout
        if s == nil then
            return
        end
        V.shootout = nil
        discard_pending(s, me, unloading)
        if s.phase == "search" then
            M.remove_blip(s.search_blip)
        end
        for _, actor in s.actors do
            if actor.old_group ~= nil and valid(actor.ped) then
                call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", actor.ped, actor.old_group)
            end
            erase(actor.ped)
        end
        if s.hostile_group ~= nil then
            call("PED::REMOVE_RELATIONSHIP_GROUP", "u32->", s.hostile_group)
        end
        if reason ~= nil then
            hint("DISPATCH", reason, 6)
        end
        if not unloading then
            M.next_call()
        end
    end

    local function find_spots(me: string, place: any, street: number): { any }
        local spots = {}
        local lead = M.rand() * math.pi * 2
        for i = 0, 31 do
            local ring = math.floor(i / 8)
            local angle = lead + (i % 8) * math.pi / 4 + ring * math.pi / 12
            local radius = 10 + ring * 6
            local x, y = place.x + math.cos(angle) * radius, place.y + math.sin(angle) * radius
            local z = V.foot_ground_z(x, y, street)
            if z ~= nil then
                local gap = true
                for _, other in spots do
                    if (x - other.x) ^ 2 + (y - other.y) ^ 2 < 5 ^ 2 then
                        gap = false
                        break
                    end
                end
                if gap then
                    table.insert(spots, { x = x, y = y, z = z + 0.8, h = angle + math.pi })
                end
            end
        end
        local mx, my = pos(me)
        if mx ~= nil and my ~= nil then
            table.sort(spots, function(a, b)
                return (a.x - mx) ^ 2 + (a.y - my) ^ 2 < (b.x - mx) ^ 2 + (b.y - my) ^ 2
            end)
        end
        return spots
    end

    function V.begin_shootout(me: string, kind: any, place: any): boolean
        if V.shootout ~= nil or cleanup_pending ~= nil or V.native_give == nil or is_dead(me) then
            return false
        end
        local street = V.foot_street_z(me, place)
        if street == nil then
            return false
        end
        local planned = kind.shootout[1] + kind.shootout[2]
        local spots = find_spots(me, place, street)
        local count = math.min(planned, #spots)
        if count == 0 then
            log("shootout: no usable ground near " .. tostring(place.name))
            return false
        end
        local team_two = if kind.shootout[2] == 0 or count == 1 then 0
            else math.clamp(math.round(count * kind.shootout[2] / planned), 1, count - 1)
        local swat = V.duty_mode == "swat"
        local reserve = if swat then math.min(2, math.max(0, #spots - count)) else 0
        V.shootout = { kind = kind, place = place, spots = spots, actors = {}, elapsed = 0, phase = "prepare",
            left = count, team_two = team_two, goal = count, attempt = 0, prep_time = 0, prep_done = false,
            swat = swat, reserve = reserve }
        log(string.format("shootout: %s, staging %d of %d actors", kind.id, count, planned))
        hint("DISPATCH", "Plusieurs suspects armes ont ete signales. Approchez du secteur.", 6)
        return true
    end

    local function request_weapon(pending: any, weapon: string): boolean
        pending.weapon, pending.armed, pending.timer = weapon, nil, 0
        return V.native_give(pending.ped, weapon, { timeout = 5, on_done = function(has) pending.armed = has end })
    end

    local function retry_actor(me: string, s: any, why: string)
        log(string.format("shootout: %s, point %d: %s; trying another spot", s.kind.id, s.attempt, why))
        discard_pending(s, me)
    end

    local function add_armed_actor(s: any, pending: any)
        local i = #s.actors + 1
        local team_two_count = math.min(math.floor(i / 2), s.team_two)
        local team = if i % 2 == 0 and i / 2 <= s.team_two then 2 else 1
        local order = if team == 2 then team_two_count else i - team_two_count
        local ok, health = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", pending.ped)
        table.insert(s.actors, { ped = pending.ped, team = team, joins = (order - 1) * 2,
            focus_player = s.reinforcements == true or s.team_two == 0 or i % 4 ~= 0, weapon = pending.weapon,
            health = if ok and type(health) == "number" and health > 0 then health else nil })
        if s.swat then
            s.search_point = { x = pending.x, y = pending.y, z = pending.z }
            if s.first_search_point == nil then
                s.first_search_point = s.search_point
            end
        end
        s.pending = nil
    end

    local function update_prepare(me: string, s: any, dt: number)
        if s.prep_done then
            return
        end
        s.prep_time += dt
        if s.prep_time >= max_prepare_time or #s.actors == s.goal then
            discard_pending(s, me)
            s.prep_done = true
            return
        end
        if cleanup_pending ~= nil then
            return
        end
        local pending = s.pending
        if pending == nil then
            if #s.spots == 0 then
                s.prep_done = true
                return
            end
            local mx, my = pos(me)
            if mx == nil or my == nil then
                return
            end
            s.spot_poll = (s.spot_poll or 0) - dt
            if s.spot_poll > 0 then
                return
            end
            s.spot_poll = 0.2
            local index = nil
            for i, spot in s.spots do
                local distance = (spot.x - mx) ^ 2 + (spot.y - my) ^ 2
                if distance >= 12 ^ 2 and distance <= 54 ^ 2
                    and (distance >= 28 ^ 2 or not V.spawn_in_view(spot.x, spot.y, spot.z)) then
                    index = i
                    break
                end
            end
            if index == nil then
                return -- keep these spots for when the officer has approached
            end
            local spot = table.remove(s.spots, index)
            s.attempt += 1
            local model = "0x" .. M.pick(pool.peds_m)
            local requested = call("STREAMING::REQUEST_MODEL", "u64->", model)
            if requested then
                s.pending = { x = spot.x, y = spot.y, z = spot.z, h = spot.h, model = model,
                    phase = "load", timer = 0, poll = 0, model_held = true }
            else
                log("shootout: model request failed at attempt " .. tostring(s.attempt))
            end
            return
        end
        pending.timer += dt
        if pending.phase == "arm" then
            if not valid(pending.ped) or is_dead(pending.ped) then
                retry_actor(me, s, "ped disappeared before arming")
            elseif pending.armed == true then
                if V.ped_on_spawn_level(pending.ped, pending.x, pending.y, pending.z) then
                    add_armed_actor(s, pending)
                else
                    retry_actor(me, s, "ped moved away from the verified street level")
                end
            elseif pending.armed == false then
                if pending.weapon == "pistol" or not request_weapon(pending, "pistol") then
                    retry_actor(me, s, "weapon unavailable")
                end
            elseif pending.timer > 6 then
                retry_actor(me, s, "weapon request timed out")
            end
            return
        end
        pending.poll -= dt
        if pending.poll > 0 then
            return
        end
        pending.poll = 0.10
        if pending.phase == "load" then
            local mx, my = pos(me)
            if mx ~= nil and my ~= nil then
                local distance = (pending.x - mx) ^ 2 + (pending.y - my) ^ 2
                if distance < 12 ^ 2 or (distance < 28 ^ 2 and V.spawn_in_view(pending.x, pending.y, pending.z)) then
                    retry_actor(me, s, "officer approached the spawn point")
                    return
                end
            end
            if pending.timer > 6 then
                retry_actor(me, s, "model load or create queue timed out")
                return
            end
            local ok, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", pending.model)
            if not ok or loaded ~= true then
                return
            end
            pending.known = {}
            for _, ped in V.nearby_peds(me) do
                pending.known[ped] = true
            end
            local accepted, taken
            if V.create_ped ~= nil then
                accepted, taken = pcall(V.create_ped, pending.model, pending.x, pending.y, pending.z, pending.h)
            else
                accepted, taken = call("VISE::_CREATE_PED", "u64,v3,f32->i32", pending.model, pending.x, pending.y, pending.z, pending.h)
            end
            if not accepted or (taken ~= 0 and taken ~= 1) then
                retry_actor(me, s, "create queue rejected the ped")
            elseif taken == 1 then
                pending.phase, pending.timer, pending.poll = "find", 0, 0
            end
            return
        end
        local ped = spawned_near(me, pending)
        if ped == nil then
            if pending.timer > 4 then
                retry_actor(me, s, "spawned ped was not found in the nearby list")
            end
            return
        end
        pending.phase, pending.ped = "arm", ped
        release_model(pending)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        if not V.place_spawned_ped(ped, pending.x, pending.y, pending.z) then
            retry_actor(me, s, "could not place ped on verified ground")
            return
        end
        V.show_spawned_ped(ped)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
        V.keep_driver(ped, true)
        local weapons = s.kind.weapons
        local weapon = if weapons ~= nil then weapons[#s.actors % #weapons + 1] else "pistol"
        if s.reinforcements then
            weapon = if #s.actors == s.first_wave_count then "rifle" else "smg"
        elseif s.swat and #s.actors == 0 then
            weapon = "rifle"
        end
        if not request_weapon(pending, weapon) and (weapon == "pistol" or not request_weapon(pending, "pistol")) then
            retry_actor(me, s, "weapon request rejected")
        end
    end

    local function relationship_of(ped: string): number?
        local ok, group = call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", ped)
        return if ok and type(group) == "number" and group ~= 0 then group % 0x100000000 else nil
    end

    local function make_hostile(s: any, me: string)
        local officer_group = relationship_of(me)
        if officer_group == nil then
            return
        end
        local out = buffer.create(16)
        local ok, added = call("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", hostile_group, out)
        if not ok or added ~= true then
            return
        end
        local group = buffer.readu32(out, 0)
        s.hostile_group = if group ~= 0 then group else hostile_group
        call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 5, s.hostile_group, officer_group)
    end

    local function release_actor(s: any, actor: any)
        local ped = actor.ped
        V.show_spawned_ped(ped)
        V.keep_driver(ped, false)
        call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 7, true) -- always fight
        call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 8, false) -- always flee
        call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 43, true) -- do not flee from combat
        if actor.focus_player and s.hostile_group ~= nil then
            actor.old_group = relationship_of(ped)
            if actor.old_group ~= nil then
                call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, s.hostile_group)
            end
        end
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
        actor.released = true
    end

    local function in_range(me: string, s: any, distance: number): boolean
        if distance <= close_distance then
            return true
        end
        for _, actor in s.actors do
            if valid(actor.ped) and M.dist_between(me, actor.ped) <= 16 then
                return true
            end
        end
        return false
    end

    local function update_casualty(actor: any): boolean
        local ped = actor.ped
        if actor.neutralized or not valid(ped) or is_dead(ped) then
            return true
        end
        local ok_fatal, fatal = call("PED::IS_PED_FATALLY_INJURED", "h->b", ped)
        local ok_writhe, writhe = call("TASK::IS_PED_IN_WRITHE", "h->b", ped)
        if (ok_fatal and fatal == true) or (ok_writhe and writhe == true) then
            actor.neutralized = true
            return true
        end
        local ok_ragdoll, ragdoll = call("PED::IS_PED_RAGDOLL", "h->b", ped)
        if ok_ragdoll and ragdoll == true and actor.health ~= nil then
            local ok_hp, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
            if ok_hp and type(hp) == "number" and hp <= actor.health * 0.25 then
                actor.down_checks = (actor.down_checks or 0) + 1
                actor.neutralized = actor.down_checks >= 2
                return actor.neutralized
            end
        end
        actor.down_checks = 0
        return false
    end

    function V.check_shootout_scene(me: string): boolean
        local s = V.shootout
        if s == nil or s.phase ~= "search" then
            return false
        end
        local point = s.search_point
        local _, _, z = pos(me)
        if is_dead(me) or M.vehicle_of(me) ~= nil or z == nil or math.abs(z - point.z) > 3
            or M.place_dist(me, point) > 6 then
            hint("DISPATCH", "Rejoignez le repere a pied pour terminer la verification.", 4)
            return true
        end
        if s.next_search_point ~= nil then
            M.remove_blip(s.search_blip)
            s.search_point, s.next_search_point = s.next_search_point, nil
            s.search_blip = M.mark_search(s.search_point)
            s.search_stage = 2
            hint("DISPATCH", "Armes saisies. Verifiez le second point du perimetre.", 6)
            return true
        end
        M.add_xp(130, "intervention SWAT terminee")
        V.clear_shootout(me, "Armes saisies. Code 4, le secteur est securise.")
        return true
    end

    function V.update_shootout(me: string, dt: number)
        local late = cleanup_pending
        if late ~= nil then
            late.timer -= dt
            late.poll -= dt
            if late.poll <= 0 then
                late.poll = 0.15
                local ped = spawned_near(me, late)
                if ped ~= nil then
                    erase(ped)
                    cleanup_pending = nil
                elseif late.timer <= 0 then
                    cleanup_pending = nil
                end
            end
        end
        local s = V.shootout
        if s == nil then
            return
        end
        s.elapsed += dt
        local distance = M.place_dist(me, s.place)
        local time_limit = if s.phase == "search" then 90 else 145
        if is_dead(me) or s.elapsed > time_limit or distance > 160 then
            V.clear_shootout(me, "Intervention interrompue. Le central reprend le secteur.")
            return
        end
        if s.phase == "search" then
            return
        end
        update_prepare(me, s, dt)
        if s.phase ~= "fight" then
            if #s.actors == 0 then
                if s.prep_done then
                    V.clear_shootout(me, "Aucun suspect arme n'a pu etre place. Appel clos.")
                end
                return
            end
            if s.phase == "prepare" then
                s.phase = "ready"
                if not in_range(me, s, distance) then
                    hint("DISPATCH", "Suspects armes reperes. Approchez-vous de la scene.", 5)
                end
            end
            if not in_range(me, s, distance) then
                return
            end
            s.phase, s.elapsed, s.check = "fight", 0, 0
            make_hostile(s, me)
            log(string.format("shootout: fight started %.0f m from the scene, %d armed", distance, #s.actors))
            hint("DISPATCH", "Coups de feu sur place. Les suspects vous prennent pour cible.", 6)
        end
        s.check -= dt
        if s.check > 0 then
            return
        end
        s.check = 1.0
        local remaining, team_active = {}, {}
        s.left = 0
        for _, actor in s.actors do
            if update_casualty(actor) then
                if actor.neutralized and not actor.released then
                    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", actor.ped, false)
                    actor.released = true
                end
            else
                s.left += 1
                if (actor.down_checks or 0) == 0 then
                    table.insert(remaining, actor)
                    if actor.released then
                        team_active[actor.team] = true
                    end
                end
            end
        end
        if s.prep_done then
            if s.reserve > 0 and #s.spots > 0 and (s.left <= 1 or s.elapsed >= 22) then
                s.first_wave_count = #s.actors
                s.goal, s.reserve = #s.actors + s.reserve, 0
                s.prep_done, s.prep_time, s.reinforcements = false, 0, true
                hint("DISPATCH", "De nouveaux suspects armes approchent. Restez attentif.", 6)
            elseif s.left == 0 then
                if s.swat and s.search_point ~= nil then
                    s.phase, s.elapsed = "search", 0
                    s.search_stage = 1
                    local first, last = s.first_search_point, s.search_point
                    if (first.x - last.x) ^ 2 + (first.y - last.y) ^ 2 >= 12 ^ 2 then
                        if M.place_dist(me, first) < M.place_dist(me, last) then
                            s.search_point, s.next_search_point = first, last
                        else
                            s.next_search_point = first
                        end
                    end
                    s.search_blip = M.mark_search(s.search_point)
                    hint("DISPATCH", "Menace neutralisee. Rejoignez le repere et saisissez les armes.", 7)
                else
                    M.add_xp(80, "secteur securise")
                    V.clear_shootout(me, "Code 4. Le secteur est securise.")
                end
                return
            end
        end
        local active = {}
        for _, actor in remaining do
            if not actor.released and (s.elapsed >= actor.joins or not team_active[actor.team]) then
                release_actor(s, actor)
                team_active[actor.team] = true
            end
            if actor.released then
                table.insert(active, actor)
            end
        end
        for _, actor in active do
            local target = me
            if not actor.focus_player then
                local best = math.huge
                for _, other in active do
                    if other.team ~= actor.team then
                        local d = M.dist_between(actor.ped, other.ped)
                        if d < best then target, best = other.ped, d end
                    end
                end
            end
            if actor.target ~= target then
                V.ai("shootout", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", actor.ped, target, 0, 16, 6000, 0)
                actor.target, actor.refresh = target, s.elapsed + 2
            elseif s.elapsed >= actor.refresh then
                local ok, fighting = call("PED::IS_PED_IN_COMBAT", "h,h->b", actor.ped, target)
                if not ok or fighting ~= true then
                    if V.native_arm ~= nil then
                        V.native_arm(actor.ped, actor.weapon)
                    end
                    V.ai("shootout", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", actor.ped, target, 0, 16, 6000, 0)
                end
                actor.refresh = s.elapsed + 2
            end
        end
    end
end

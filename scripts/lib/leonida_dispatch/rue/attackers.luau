-- Leonida Dispatch: somebody of the game's own world attacks the officer (shots out of a passing car, a fight on the
-- street): they become a suspect like any other, so the chase, the fight, the cuffs and the arrest count.
-- Who attacks, and whether the officer started it, is up to the Rust plugin (plugins-source/leonida_rs/src/attack.rs); without it this is
-- off. In Luau: it only names the people around and strings existing parts together (stops, mates, V.attack).
-- Left alone: people a script of the game has made (story, random events), officers, animals, everybody the mod uses.
-- shortcut: only one attacker at a time becomes THE suspect, the rest of a group follows when that one is dealt with.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid = M.log, M.hint, M.call, M.valid
    local vehicle_of, driver_of = M.vehicle_of, M.driver_of

    C.ATTACK_LIST_S = 0.5 -- in turns: the people around, the drivers around
    C.ATTACK_SEND = 6 -- people named per tick
    C.ATTACK_FAR_M = 120

    local IN_CAR = V.add_kind({ id = "attack_car", title = "Assault on an officer", flee = 1, warrant = 0.35, contraband = 0.4 })
    local ON_FOOT = V.add_kind({ id = "attack_foot", title = "Assault on an officer", on_foot = true, warrant = 0.35 })

    local ready, watching = false, false
    local names: { string }, turn, t = {}, 0, 0.0
    local seen: any = nil -- { h, gun }: what the plugin told last
    local told: { [string]: boolean } = {} -- in the log already
    local hexes: { [string]: string }, hexes_n = {}, 0

    vise.events.on("lp.rs.pong", function(list: any)
        if not ready and string.find(tostring(list), "%f[%w_]attack%f[^%w_]") then
            ready = true
            log("attackers: rust plugin ready")
        end
    end)
    vise.events.on("lp.rs.attack.seen", function(text: any)
        local who, how = string.match(tostring(text), "^(%x+) (%a+)$")
        local h = V.unhex(who)
        if h ~= nil then
            seen = { h = h, gun = how == "shot" }
        end
    end)

    local function hex(h: string): string -- V.hex is slow, and it is the same people again and again
        if hexes[h] == nil then
            if hexes_n >= 300 then
                hexes, hexes_n = {}, 0
            end
            hexes[h], hexes_n = V.hex(h), hexes_n + 1
        end
        return hexes[h]
    end

    -- why this one is none of ours, nil = they are
    local function not_ours(me: string, h: string): string?
        if not valid(h) or M.is_dead(h) or M.dist_between(me, h) > C.ATTACK_FAR_M then
            return "gone"
        elseif not V.is_free(h) then
            return "the mod uses them"
        elseif M.is_cop_quiet(h) then
            return "an officer"
        end
        local ok_m, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
        if ok_m and type(model) == "string" and C.ANIMAL_MODELS[string.upper(string.sub(model, 3))] then
            return "an animal"
        end
        local ok, script = call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", h)
        return if ok and script == true then "a script of the game has them" else nil
    end

    local function armed(r: any)
        r.attacked, r.armed = true, true
        r.carry = { text = "a loaded handgun with no permit", arrest = true }
    end

    -- true = they are the suspect now
    function V.attacked_by(me: string, h: string, gun: boolean): boolean
        local busy = V.busy()
        local why = if busy ~= nil and busy ~= "offer" and busy ~= "respond" then "busy: " .. busy else not_ours(me, h)
        if not told[h] then
            told[h] = true
            local _, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
            log(string.format("attackers: somebody %s, %s, model %s", if gun then "shoots at the officer" else "hits the officer",
                why or "now a suspect", tostring(model)))
        end
        if why ~= nil then
            return false
        end
        if busy == "respond" then
            V.job_call("finish", me) -- the call is open again
        elseif busy == "offer" then
            V.drop_offer()
        end

        local car = vehicle_of(h)
        local drv = if car ~= nil then driver_of(car) else nil
        if car ~= nil and drv ~= nil and car ~= vehicle_of(me) and not V.is_cycle(car) and (drv == h or not_ours(me, drv) == nil) then
            hint("SHOTS FIRED", "They are shooting at you from the car!", 6)
            M.begin_stop(IN_CAR, car, drv, "locate")
            local s = M.stop()
            s.record.attacked = true -- the one at the wheel is part of it
            if drv == h then
                armed(s.record)
            else
                V.mates_add({ h }, s)
                for _, m in V.mates do
                    if m.driver == h then
                        armed(m.record)
                    end
                end
            end
            M.start_pursuit(s, me)
            return true
        end

        V.foot_found(me, ON_FOOT, h, true)
        local s = M.stop()
        s.mind, s.foot_flee = nil, false
        s.record.attacked = true
        if gun then
            armed(s.record)
        end
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
        V.keep_driver(h, true)
        if not V.attack(s, me, gun, nil, gun) then
            V.foot_contact(s, me)
        end
        return true
    end

    local function stop_watching()
        names, seen = {}, nil
        if watching then
            watching = false
            vise.events.emit("lp.rs.attack.off")
        end
    end

    function V.update_attackers(me: string, dt: number)
        if not ready or not V.world_on then
            stop_watching()
            return
        end
        local a = seen
        seen = nil
        if a ~= nil and V.attacked_by(me, a.h, a.gun) then
            return
        end
        if #names > 0 then
            local part = { hex(me) }
            for _ = 1, math.min(C.ATTACK_SEND, #names) do
                table.insert(part, hex(table.remove(names) :: string))
            end
            watching = true
            vise.events.emit("lp.rs.attack.watch", table.concat(part, " "))
            return
        end
        t += dt
        if t < C.ATTACK_LIST_S then
            return
        end
        t, turn = 0.0, 1 - turn
        if turn == 1 then
            names = V.nearby_peds(me)
        else -- somebody at the wheel is not always in the list of people
            for _, car in M.nearby_vehicles(me) do
                local drv = driver_of(car)
                if drv ~= nil and drv ~= me then
                    table.insert(names, drv)
                end
            end
        end
    end
    V.system({ name = "attackers", order = 185, tick = V.update_attackers, off = function(_reason: string)
        stop_watching()
        told = {}
    end })
end

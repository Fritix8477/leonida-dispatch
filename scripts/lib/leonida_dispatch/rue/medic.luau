-- Leonida Dispatch: who the ambulance's medic looks at, and what they say. The medic's work itself (walk, examine, treat,
-- revive, back into the car) runs in the Rust plugin (plugins-source/leonida_rs/src/medic.rs); this part needs the mod's own people
-- (suspect, prisoners, partner, backup) and the notices. Without the plugin the ambulance treats you as before.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid = M.log, M.hint, M.call, M.valid
    local dist_between, vehicle_of, is_dead, clock = M.dist_between, M.vehicle_of, M.is_dead, M.clock

    C.MEDIC_RANGE_M = 40 -- patients around you
    C.MEDIC_MAX = 8
    C.MEDIC_CALM_S = 8 -- no shot of yours for this long: the medic gets out
    C.MEDIC_WAIT_S = 180 -- a scene that never gets safe: the ambulance leaves
    C.MEDIC_MAX_S = 300 -- a job without an end (no answer from the plugin): the ambulance leaves
    C.MEDIC_TEXT = {
        fine = "Nothing serious here, just shaken up.",
        light = "Minor injuries, treated on the spot.",
        bad = "That was a bad one, but they're stable now.",
        down = "They're stable, but they can't get up yet.",
        revived = "We have a pulse, they're back!",
        dead = "There is nothing we can do for this one.",
    }

    local ready = false
    local job = nil :: any -- { u, me, sc, state }
    local watched = nil :: string? -- the suspect of the running stop
    local testing = nil :: string?
    V.fallen = {} :: { [string]: number } -- when somebody was first seen dead

    vise.events.on("lp.rs.pong", function(names: any)
        if not ready and string.find(tostring(names), "%f[%w_]medic%f[^%w_]") then
            ready = true
            vise.events.emit("lp.rs.medic.stop") -- a job from before a reload
            log("medic: rust plugin ready")
        end
    end)

    vise.events.on("lp.rs.medic.report", function(text: any)
        local who, what = string.match(tostring(text), "^(%S+) (%a+)$")
        if who == nil then
            return
        end
        local ped = V.unhex(who)
        if ped ~= nil and ped == testing then
            testing = nil
            hint("TEST", if what == "revived" then "Revive works." else "Revive did not work.", 5)
            return
        end
        if job == nil then
            return
        end
        if what == "done" then
            job.state = "done"
        elseif job.sc.service and C.MEDIC_TEXT[what] ~= nil then
            for _, s in V.suspects() do
                if what == "dead" and s.fallen ~= nil and s.driver == ped then
                    s.fallen.over = true
                end
            end
            if ped == job.me and what ~= "dead" then
                hint("PARAMEDICS", if what == "fine" then "You're fine, nothing to patch up." else "You were patched up at the scene.", 5)
            else
                hint("PARAMEDICS", C.MEDIC_TEXT[what], 5)
            end
        end
    end)

    local function note_dead(h: string)
        V.fallen[h] = V.fallen[h] or clock()
    end

    -- the dead near you, seen now: their time starts here if it did not before
    local function dead_near(me: string): { string }
        local list = {}
        for _, h in V.nearby_peds(me) do
            if is_dead(h) and dist_between(me, h) <= C.MEDIC_RANGE_M and V.is_person(me, h) then
                note_dead(h)
                table.insert(list, h)
            end
        end
        return list
    end

    local function hurt(h: string): boolean
        local ok, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
        local ok_max, max_hp = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", h)
        return ok and ok_max and type(hp) == "number" and type(max_hp) == "number" and max_hp > 0 and hp / max_hp < 0.98
    end

    -- everybody who is hurt counts, the suspect too; an unhurt suspect only in cuffs
    function V.medic_patients(me: string, sc: any): { string }
        local list: { string }, seen: { [string]: boolean } = {}, {}
        local function add(h: string?)
            if h ~= nil and not seen[h] and #list < C.MEDIC_MAX and valid(h) and dist_between(me, h) <= C.MEDIC_RANGE_M then
                seen[h] = true
                table.insert(list, h)
            end
        end
        if not sc.service then -- accident scene: its injured drivers
            for _, a in sc.actors do
                if a.injured then
                    add(a.ped)
                end
            end
            return list
        end
        add(me)
        for _, h in dead_near(me) do
            add(h)
        end
        for h in V.fallen do
            if valid(h) and is_dead(h) then
                add(h) -- the nearby list may leave out the dead
            end
        end
        local s = M.stop()
        local held = s ~= nil and (s.cuffed or valid(s.driver) and hurt(s.driver))
        if held then
            add(s.driver)
        end
        local free = if s ~= nil and not held then s.driver else nil
        for _, m in V.mates do
            if m.cuffed or valid(m.driver) and hurt(m.driver) then
                add(m.driver)
            end
        end
        for _, p in M.prisoners() do
            add(p.ped)
        end
        if V.partner ~= nil then
            add(V.partner.ped)
        end
        for _, b in V.backups do
            if b.ped ~= nil and valid(b.ped) and vehicle_of(b.ped) == nil then
                add(b.ped)
            end
        end
        for _, h in V.nearby_peds(me) do
            if h ~= free and not is_dead(h) and vehicle_of(h) == nil and hurt(h) and V.is_person(me, h) then
                add(h)
            end
        end
        return list
    end

    local function safe(): boolean
        for _, s in V.suspects() do
            if s.armed ~= nil and not s.armed.unarmed and not s.cuffed and valid(s.driver) and not is_dead(s.driver) then
                return false
            end
        end
        return (V.last_shot == nil or clock() - V.last_shot > C.MEDIC_CALM_S)
    end

    -- each tick while the ambulance stands at the scene: "off" = no plugin, "busy", "done"
    function V.medic_step(me: string, sc: any, u: any): string
        if not ready then
            return "off"
        end
        if job == nil or job.u ~= u then
            if not safe() then
                if u.t > C.MEDIC_WAIT_S then
                    log("medic: the scene never got safe")
                    return "done"
                end
                if not u.told then
                    u.told = true
                    hint("PARAMEDICS", "We wait until the scene is safe.", 5)
                end
                return "busy"
            end
            local parts = {}
            for _, h in V.medic_patients(me, sc) do
                local age = if V.fallen[h] ~= nil then clock() - V.fallen[h] else -1
                table.insert(parts, string.format("%s:%.0f:%d", V.hex(h), age, math.floor(M.rand() * 100)))
            end
            -- the seconds and rolls are in the log: a revival that fails can be checked
            log(string.format("medic: %d patients: %s", #parts, table.concat(parts, " ")))
            job = { u = u, me = me, sc = sc, state = "busy" }
            vise.events.emit("lp.rs.medic.start", V.hex(u.ped) .. " " .. V.hex(u.car) .. " " .. V.hex(me) .. " " .. table.concat(parts, " "))
        end
        return if u.t > C.MEDIC_WAIT_S + C.MEDIC_MAX_S then "done" else job.state
    end

    function V.medic_stop(u: any)
        if job ~= nil and job.u == u then
            job = nil
            vise.events.emit("lp.rs.medic.stop")
        end
    end

    function V.update_medic(me: string)
        for _, m in V.mates do
            if valid(m.driver) and is_dead(m.driver) then
                note_dead(m.driver)
            end
        end
        local s = M.stop()
        if s ~= nil then
            watched = s.driver
        end
        if watched ~= nil and not valid(watched) then
            watched = nil
        elseif watched ~= nil and is_dead(watched) then
            note_dead(watched)
            watched = nil
        end
        for h in V.fallen do
            if not valid(h) or not is_dead(h) then
                V.fallen[h] = nil
            end
        end
        if V.want_dead_scan then
            V.want_dead_scan = nil
            dead_near(me)
        end
        if V.revive_test_want then
            V.revive_test_want = false
            local best, best_d = nil :: string?, 15.0
            dead_near(me)
            for h in V.fallen do
                local d = dist_between(me, h)
                if d < best_d then
                    best, best_d = h, d
                end
            end
            if not ready then
                hint("TEST", "leonida_rs.asi is too old: restart the game.", 5)
            elseif best == nil then
                hint("TEST", "No dead person within 15 m.", 4)
            else
                testing = best
                log(string.format("medic: revive test, dead person %.1f m away", best_d))
                vise.events.emit("lp.rs.medic.revive", V.hex(best))
            end
        end
    end
end

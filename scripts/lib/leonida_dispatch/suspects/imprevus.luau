-- Leonida Dispatch: random turns of events. A suspect who stopped after a chase may drive off again, shoot or run; a
-- person on foot may attack; dispatch passes on news about a car; the driver at fault may leave an accident on foot.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, valid, rand = M.log, M.hint, M.valid, M.rand

    -- after a chase: weights. Never the same twice in a row; a car that no longer runs cannot leave.
    C.SURPRISE = { { "restart", 0.28 }, { "shoot", 0.22 }, { "run", 0.25 }, { "yield", 0.25 } }
    C.SURPRISE_NEAR_M = 30

    local GUN = { text = "une arme de poing chargee", arrest = true }

    local function arm(r: any)
        r.armed, r.shoots = true, true -- armed.luau does the rest: a sign first, then he gets out and fires
        r.carry = r.carry or GUN
    end

    -- the chase just ended; `runs`: the car can still drive
    function V.after_pursuit(s: any, runs: boolean)
        s.surprise, s.compliant, s.mood_done = nil, false, true -- he has just fled: only this draw decides now
        local what, total = "yield", 0
        if s.stype ~= "coward" then
            local function open(id: string): boolean return id ~= V.last_surprise and (id ~= "restart" or runs) end
            for _, o in C.SURPRISE do total += if open(o[1]) then o[2] else 0 end
            local roll = rand() * total
            for _, o in C.SURPRISE do
                if open(o[1]) then
                    what = o[1]
                    roll -= o[2]
                    if roll < 0 then break end
                end
            end
        end
        V.last_surprise = what
        log("surprise: " .. what)
        if what == "shoot" then
            arm(s.record)
            s.armed, s.armed_done = nil, true -- until his turn comes
        end
        if what ~= "yield" then s.surprise = { what = what, t = 2 + rand() * 3, runs = runs } end
    end

    -- A gun pointed at him or an order does not make this person give up: he is about to react, or already does.
    -- Until FR.3.50 it did, and everybody surrendered.
    local BUSY = { pursuit = true, foot_chase = true, armed_exit = true, armed_fight = true, armed_run = true }
    function V.defies(s: any): boolean
        if s == nil or s.cuffed then return false end
        if s.surprise ~= nil then
            s.surprise.t = math.min(s.surprise.t, 1) -- the gun hurries him
            return true
        end
        if s.sign_until ~= nil and M.clock() < s.sign_until then return true end -- rue/brain.luau showed what is coming
        return BUSY[s.stage] == true or (s.armed ~= nil and s.armed.sure == true and not s.driver_out)
    end

    -- first contact with a person on foot
    function V.foot_surprise(s: any)
        if s.surprised or s.compliant then return end
        s.surprised = true
        local gun = V.is_armed(s.record)
        local chance = if gun then 0.45 elseif s.record.crime == "disturbance" or s.record.crime == "drunk" then 0.2 else 0
        if rand() < chance then
            s.surprise = { what = if gun then "gun" else "fists", t = 2 + rand() * 4 }
            log("surprise: on foot, " .. s.surprise.what)
        end
    end

    -- every tick of a stopped suspect; true = he is gone again. Handcuffs or an open door end it.
    function V.update_surprise(s: any, me: string, dt: number, d: number): boolean
        local e = s.surprise
        if e == nil then return false end
        if s.compliant or s.cuffed or s.driver_out or not valid(s.driver) or M.is_dead(s.driver) then
            s.surprise = nil
            return false
        end
        if V.talk_open or d > C.SURPRISE_NEAR_M then return false end
        e.t -= dt
        if e.t > 0 then return false end
        if e.what == "run" and d < 4 and e.runs then e.what = "restart" end -- on foot he would be caught at once
        log("surprise: now " .. e.what)
        s.surprise = nil
        M.remove_prompt(s.prompt)
        s.prompt = nil
        if e.what == "restart" then
            s.max_v, s.boxed_timer, s.lost_timer, s.held, s.armed = 0, 0, 0, false, nil
            hint("PURSUIT", "Le suspect redemarre ! La poursuite reprend.", 6)
            M.release_vehicle(s.vehicle)
            M.start_pursuit(s, me)
            if s.kind.join_pursuit then V.air_support_want = true end
        elseif e.what == "run" then
            V.bail_out(s, me)
        elseif e.what == "shoot" then
            s.armed_done = false
            s.armed = { fight = true, exited = false, warned = false, wait = 0, t = 0, sure = true } -- a sign first, then he fires
        else
            s.armed_done = false
            s.armed = { fight = true, fists = e.what == "fists", unarmed = e.what == "fists", exited = true, warned = true, wait = 0, t = 0 }
        end
        return true
    end

    -- news on the way to a car that has none of its own (kind.twists)
    local TWISTS = {
        { text = "Mise a jour : le conducteur refuse de s'arreter. Attendez-vous a une fuite.", mood = "flee_early" },
        { text = "Mise a jour : un temoin a vu une arme dans la voiture.", record = { armed = true, carry = GUN } },
        { text = "Mise a jour : le conducteur est recherche.", record = { warrant = true, warrant_for = "Vol a main armee" } },
    }
    function V.any_twist(s: any): any
        if s.foot or s.kind == C.SELF_STOP or s.kind.start_pursuit or s.kind.high_risk then return nil end
        s.any_twist = s.any_twist or { TWISTS[math.floor(rand() * #TWISTS) % #TWISTS + 1] }
        return s.any_twist
    end

    -- an accident: the driver at fault runs when the officer walks up. The scene ends, a chase on foot begins.
    function V.scene_surprise(sc: any, me: string)
        local a = sc.actors[sc.fault_i]
        if sc.surprised or M.vehicle_of(me) ~= nil or a.ped == nil or not valid(a.ped) or M.is_dead(a.ped)
            or M.dist_between(me, a.ped) > 10 then
            return
        end
        sc.surprised = true
        if M.stop() ~= nil or rand() >= (if a.rec.dui then 0.4 else 0.15) then return end
        local ped = a.ped
        a.ped = nil -- not handed back with the scene
        log("surprise: the driver at fault runs")
        V.clear_scene(false, "Le conducteur en tort s'enfuit a pied ! Une autre unite s'occupe de l'accident.")
        local kind = table.clone(V.kind_by_id("hitrun"))
        kind.on_foot, kind.crime, kind.arrest_chance = true, "disturbance", 1
        V.force_mood = "flee_early"
        V.foot_found(me, kind, ped)
        local s = M.stop()
        if s ~= nil then
            a.rec.crime, a.rec.crime_arrest, a.rec.dui = "disturbance", true, false -- the same person as before
            s.record = a.rec
        end
    end
end

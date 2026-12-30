-- Random turns: what a suspect does after a chase, on foot and at an accident.
local T = require("vise_test")

local function world()
    local w = { d = 10, rolls = {}, log = {}, given = {}, seat = {}, gone = {}, near = true }
    local C = { STAGE_NEXT = {}, STAGE_TEXT = {}, SELF_STOP = { id = "self" } }
    local V = { ai = function(_, name) w.task = name; return true end, keep_driver = function() end, order_out = function() w.out = true end,
        foot_flee_start = function() return true end, foot_flee_tick = function() end, foot_got_away = function() return false end,
        native_give = function(ped, id, o) w.given[ped] = id; if o.on_done then o.on_done(true) end; return true end,
        kind_by_id = function(id) return { id = id, title = "Delit de fuite" } end,
        reset_rate = function() end, close_talk = function() end, run_moves = function() return false end, run_tick = function() return false end, end_run = function() end,
        enter = function(s, stage, timer) s.stage, s.timer = stage, timer or 0 end }
    local M = { C = C, V = V, log = function(t) table.insert(w.log, t) end, hint = function(_, t) w.said = t end,
        call = function(name) return true, if name == "ENTITY::GET_ENTITY_HEALTH" then 200 else true end,
        valid = function(h) return not w.gone[h] end, is_dead = function() return false end,
        dist_between = function() return w.d end, vehicle_of = function(h) return w.seat[h] end,
        clock = function() return 0 end, rand = function() return table.remove(w.rolls, 1) or 0.99 end, pick = function(l) return l[1] end,
        add_xp = function() end, clear_stop = function() w.stop = nil end, stop = function() return w.stop end,
        start_pursuit = function(s) s.stage = "pursuit" end, release_vehicle = function() w.released = true end, remove_prompt = function() end }
    w.M = M
    require("leonida_dispatch/suspects/armed")(M)
    require("leonida_dispatch/suspects/imprevus")(M)
    function w.suspect(extra)
        local s = { stage = "stopped", timer = 0, ai_timer = 0, driver = "man", vehicle = "car", kind = { id = "pursuit" }, record = { name = "X", evaded = true }, max_v = 30 }
        for k, v in extra or {} do s[k] = v end
        w.stop = s
        return s
    end
    -- the same order as update_stop in the main script
    function w.run(s, seconds)
        for _ = 1, seconds * 10 do
            if not V.update_armed(s, "me", 0.1, w.d) and s.stage == "stopped" then V.update_surprise(s, "me", 0.1, w.d) end
            if s.leaving == nil and s.stage == "armed_exit" then s.timer = 7 end
        end
    end
    return w, V
end

local function what(s) return if s.surprise ~= nil then s.surprise.what else "yield" end

T.test("surprise: after a chase he drives off, shoots, runs or gives up, never the same twice in a row", function()
    local w, V = world()
    local seen = { yield = 0, restart = 0, run = 0, shoot = 0 }
    for i = 0, 99 do
        local s = w.suspect()
        w.rolls, V.last_surprise = { i / 100 + 0.005 }, nil
        V.after_pursuit(s, true)
        seen[what(s)] += 1
    end
    T.equal(seen, { restart = 28, shoot = 22, run = 25, yield = 25 })
    local last
    for i = 0, 399 do -- one night of chases
        local s = w.suspect()
        w.rolls = { (i * 0.377) % 1 }
        V.after_pursuit(s, i % 5 ~= 0)
        T.truthy(what(s) ~= last, "twice in a row: " .. what(s))
        T.truthy(i % 5 ~= 0 or what(s) ~= "restart", "a dead engine")
        last = what(s)
    end
    local coward = w.suspect({ stype = "coward" })
    V.after_pursuit(coward, true)
    T.equal(what(coward), "yield")
end)

-- Fritix, 30/12: "a chaque fois il s'arrete, et leve les mains". The gun he pointed cancelled every reaction.
T.test("surprise: a gun pointed at him does not cancel what he is about to do", function()
    for _, case in { { 0.1, "pursuit" }, { 0.4, "armed_fight" }, { 0.6, "armed_run" }, { 0.9, "stopped" } } do
        local w, V = world()
        w.seat.man = "car"
        V.persona_of = function() return "panicked" end -- the first to raise his hands
        V.say, V.type_stays_in = function() end, function() return false end
        local aim = table.clone(w.M)
        aim.call = function(name)
            if name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then return true, 0, 1, 0 end
            return true, true
        end
        aim.pos = function(h) return 0, if h == "man" then w.d else 0, 0 end
        aim.rand = function() return 0 end -- he always would
        require("leonida_dispatch/controles/command")(aim)
        local s = w.suspect({ mood = "flee_late" })
        w.rolls = { case[1] }
        V.after_pursuit(s, true)
        T.equal(s.mood_done, true)
        for i = 1, 80 do
            V.update_command("me", 0.1) -- the gun stays on him, and he is told to show his hands
            if i == 8 then V.want_command = true end
            w.run(s, 0.1)
            if s.stage ~= "stopped" and s.stage ~= "armed_exit" then break end
        end
        T.equal(s.stage, case[2])
        T.equal(s.compliant == true, case[2] == "stopped", case[2])
    end
end)

T.test("surprise: he waits for you, an open conversation holds him, handcuffs end it", function()
    local w, V = world()
    local s = w.suspect()
    w.rolls = { 0.1, 0 }
    V.after_pursuit(s, true)
    w.d = 80
    w.run(s, 10)
    T.equal(s.stage, "stopped")
    w.d, V.talk_open = 4, true
    w.run(s, 10)
    T.equal(s.stage, "stopped")
    V.talk_open = false
    w.run(s, 4)
    T.equal(s.stage, "pursuit")
    T.truthy(w.released)
    T.equal(s.max_v, 0)
    local held = w.suspect()
    V.last_surprise, w.rolls = nil, { 0.1, 0 }
    V.after_pursuit(held, true)
    held.cuffed = true
    w.run(held, 10)
    T.equal(held.stage, "stopped")
end)

T.test("surprise: he shoots with a real pistol, or gets out and runs; right next to you he drives off instead", function()
    local w, V = world()
    local s = w.suspect()
    w.rolls = { 0.4, 0 }
    V.after_pursuit(s, true)
    w.run(s, 10)
    T.equal(s.stage, "armed_fight")
    T.equal(w.given.man, "pistol")
    T.truthy(V.is_armed(s.record))
    for _, case in { { 10, "armed_run" }, { 2, "pursuit" } } do
        local runner = w.suspect({ driver = "other" })
        w.d, V.last_surprise, w.rolls = case[1], nil, { 0.6, 0 }
        V.after_pursuit(runner, true)
        w.run(runner, 5)
        T.equal(runner.stage, case[2])
        T.equal(w.given.other, nil)
    end
end)

T.test("surprise: on foot, a drunk hits with his fists and tires, an armed one draws", function()
    local w, V = world()
    local drunk = w.suspect({ foot = true, vehicle = "man", record = { name = "X", crime = "drunk" } })
    w.rolls = { 0.1, 0 }
    V.foot_surprise(drunk)
    w.run(drunk, 4)
    T.equal(drunk.stage, "armed_fight")
    T.equal(w.given.man, nil)
    w.run(drunk, 26)
    T.equal(drunk.stage, "stopped")
    local armed = w.suspect({ foot = true, driver = "gunman", vehicle = "gunman", record = { name = "Y", crime = "disturbance",
        carry = { text = "une arme de poing chargee sans permis" } } })
    w.rolls = { 0.4, 0 }
    V.foot_surprise(armed)
    w.run(armed, 4)
    T.equal(armed.stage, "armed_fight")
    T.equal(w.given.gunman, "pistol")
    local quiet = w.suspect({ foot = true, record = { name = "Z", crime = "theft" } })
    w.rolls = { 0 }
    V.foot_surprise(quiet)
    T.equal(quiet.surprise, nil)
end)

T.test("surprise: the driver at fault leaves the accident on foot, the scene ends with him", function()
    local w, V = world()
    local rec = { name = "X", dui = true }
    local sc = { fault_i = 1, actors = { { ped = "man", rec = rec }, { ped = "other", rec = {} } } }
    V.scene = sc
    V.clear_scene = function() V.scene = nil; w.handed = sc.actors[1].ped end
    V.foot_found = function(_, kind, ped) w.stop = { driver = ped, kind = kind, record = {} } end
    w.rolls = { 0.3 }
    V.scene_surprise(sc, "me")
    T.equal(V.scene, nil)
    T.equal(w.handed, nil)
    T.equal(w.stop.driver, "man")
    T.equal(w.stop.record, rec)
    T.truthy(rec.crime_arrest)
end)

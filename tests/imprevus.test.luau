-- Random turns: what a suspect does after a chase, on foot and at an accident.
local T = require("vise_test")

local function world()
    local w = { d = 10, rolls = {}, log = {}, given = {}, seat = {}, gone = {}, near = true }
    local C = { STAGE_NEXT = {}, STAGE_TEXT = {}, SELF_STOP = { id = "self" } }
    local V = { ai = function(_, name) w.task = name; return true end, keep_driver = function() end, order_out = function() w.out = true end,
        foot_flee_start = function() return true end, foot_flee_tick = function() end, foot_got_away = function() return false end,
        native_give = function(ped, id, o) w.given[ped] = id; if o.on_done then o.on_done(true) end; return true end,
        kind_by_id = function(id) return { id = id, title = "Delit de fuite" } end }
    local M = { C = C, V = V, log = function(t) table.insert(w.log, t) end, hint = function(_, t) w.said = t end,
        call = function(name) return true, if name == "ENTITY::GET_ENTITY_HEALTH" then 200 else true end,
        valid = function(h) return not w.gone[h] end, is_dead = function() return false end,
        dist_between = function() return w.d end, vehicle_of = function(h) return w.seat[h] end,
        rand = function() return table.remove(w.rolls, 1) or 0.99 end, pick = function(l) return l[1] end,
        add_xp = function() end, clear_stop = function() w.stop = nil end, stop = function() return w.stop end,
        start_pursuit = function(s) s.stage = "pursuit" end, release_vehicle = function() w.released = true end, remove_prompt = function() end }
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

T.test("surprise: most suspects give up after a chase, the others drive off, shoot or run", function()
    local w, V = world()
    local seen = { none = 0, restart = 0, run = 0, shoot = 0 }
    for i = 0, 99 do
        local s = w.suspect()
        w.rolls = { i / 100 + 0.005 }
        V.after_pursuit(s, true)
        local what = if s.record.shoots then "shoot" elseif s.surprise ~= nil then s.surprise.what else "none"
        seen[what] += 1
    end
    T.equal(seen.restart, 28)
    T.equal(seen.shoot, 20)
    T.equal(seen.run, 17)
    T.equal(seen.none, 35)
end)

T.test("surprise: he drives off again at most twice, never with a dead engine or with his hands up", function()
    local w, V = world()
    local s = w.suspect()
    for n = 1, 2 do
        s.stage, w.rolls = "stopped", { 0.1, 0 }
        V.after_pursuit(s, true)
        w.run(s, 5)
        T.equal(s.stage, "pursuit")
        T.equal(s.restarts, n)
        T.truthy(w.released)
        T.equal(s.max_v, 0)
    end
    s.stage, w.rolls = "stopped", { 0.1, 0 }
    V.after_pursuit(s, true)
    T.equal(s.surprise, nil)
    local broken = w.suspect()
    w.rolls = { 0.1, 0 }
    V.after_pursuit(broken, false)
    T.equal(broken.surprise, nil)
    local calm = w.suspect()
    w.rolls = { 0.1, 0 }
    V.after_pursuit(calm, true)
    calm.compliant = true -- you held him at gunpoint
    w.run(calm, 10)
    T.equal(calm.stage, "stopped")
end)

T.test("surprise: he waits for you, and an open conversation holds him", function()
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
end)

T.test("surprise: he shoots with a real pistol, or gets out and runs", function()
    local w, V = world()
    local s = w.suspect()
    w.rolls = { 0.4, 0, 0 }
    V.after_pursuit(s, true)
    w.run(s, 10)
    T.equal(s.stage, "armed_fight")
    T.equal(w.given.man, "pistol")
    T.truthy(V.is_armed(s.record))
    local runner = w.suspect({ driver = "other" })
    w.rolls = { 0.6, 0 }
    V.after_pursuit(runner, true)
    w.run(runner, 5)
    T.equal(runner.stage, "armed_run")
    T.equal(w.given.other, nil)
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

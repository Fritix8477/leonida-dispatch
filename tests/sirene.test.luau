-- The siren and light keys of the main tick (gyrophares/lights.luau, V.tick_siren).
local T = require("vise_test")
local CAR = T.handle(0xCA)

local function world()
    local V: any = { bar = nil, l3_taps = 0, learn_car = function() end, is_police_car = function() return true end }
    local C: any = {}
    local calls: { any }, hints: { string } = {}, {}
    local car: string? = CAR
    local M: any = {
        C = C, V = V, log = function() end, valid = function() return true end, dist_between = function() return 0 end,
        vehicle_of = function() return car end, is_dead = function() return false end,
        hint = function(_, text) table.insert(hints, text) end, pos = function() return 0, 0, 0 end,
        handle_buf = function() return buffer.create(8) end, lap = function() end, now_s = function() return 100 end,
        call = function(name: string, _: string, ...: any)
            table.insert(calls, { name, ... })
            return true, true
        end,
    }
    require("leonida_dispatch/gyrophares/lights")(M)
    V.engine_start = function() end
    return V, calls, hints, function(c: string?) car = c end
end

local function last(calls: { any }, name: string): any
    for i = #calls, 1, -1 do
        if calls[i][1] == name then return calls[i] end
    end
    return nil
end

T.test("sirene: one press turns lights and siren on, the next one only mutes the siren", function()
    local V, calls, hints = world()
    V.want_siren = true
    for _ = 1, 20 do V.tick_siren("0x1", 0.1) end
    T.equal(V.bar.sound, true)
    T.equal(V.siren_sound, true)
    T.equal(V.lights_veh, CAR)
    T.equal(V.siren_job, nil)
    T.equal(last(calls, "VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS")[3], false)
    T.equal(#hints, 1)
    V.want_siren = true
    V.tick_siren("0x1", 0.1)
    T.equal(V.bar.sound, false)
    T.equal(V.lights_veh, CAR) -- the bar stays on
    T.equal(last(calls, "VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS")[3], true)
end)

T.test("sirene: avec le reglage, les feux allument aussi la sirene, puis eteignent tout", function()
    T.fake("VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE", "b", true)
    local V = world()
    V.siren_with_lights = true
    V.want_lights = true
    for _ = 1, 20 do V.tick_siren("0x1", 0.1) end
    T.equal({ V.bar.pattern > 0, V.bar.sound }, { true, true })
    V.want_lights = true
    V.tick_siren("0x1", 0.1)
    T.equal({ V.bar.pattern, V.bar.sound, V.lights_veh }, { 0, false, nil })
    V.l3_taps, V.l3_timer, V.bar = 1, 0, nil -- L3 : le jeu vient d'allumer les feux
    V.tick_siren("0x1", 0.1)
    T.equal({ V.lights_veh, V.siren_sound }, { CAR, true })
    V.want_lights = true
    V.tick_siren("0x1", 0.1)
    T.equal({ V.lights_veh, V.siren_sound }, { nil, false }, "allumes par L3, eteints par l'autre bouton")
    V.siren_with_lights = false
    V.want_lights = true
    V.tick_siren("0x1", 0.1)
    T.equal({ V.bar.pattern > 0, V.bar.sound }, { true, false }, "sans le reglage, rien ne change")
end)

T.test("sirene: on foot a press only explains what to do", function()
    local V, calls, hints, seat = world()
    seat(nil)
    V.want_siren = true
    V.tick_siren("0x1", 0.1)
    T.equal(#hints, 1)
    T.equal(V.siren_job, nil)
    T.equal(#calls, 0)
end)

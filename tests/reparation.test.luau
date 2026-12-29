-- Reparation rapide de la radio (carriere/locker.luau) : cent dollars, seulement si une voiture est reparee.
local T = require("vise_test")

T.test("reparation: 100 $ pour la voiture, rien sans voiture ni argent", function()
    local C: any, V: any, sent, hints = {}, {}, {}, {}
    local car: string? = "aa"
    V.hex = function(h) return h end
    V.is_police_car = function() return false end
    vise.events.on("lp.rs.locker.repair", function(h) table.insert(sent, h) end)
    require("leonida_dispatch/carriere/locker")({ C = C, V = V, GameUI = {}, log = function() end,
        hint = function(_, text) table.insert(hints, text) end, call = function() return false end,
        pos = function() return 0, 0, 0 end, valid = function() return true end, driver_of = function() end,
        dist_between = function() return 0 end, vehicle_of = function() return car end,
        nearby_vehicles = function() return {} end })
    V.pay = 250
    V.quick_repair("me")
    T.equal({ V.pay, #sent }, { 250, 0 }, "sans le plugin, rien n'est preleve")
    vise.events.emit("lp.rs.pong", "locker")
    V.quick_repair("me")
    T.equal({ V.pay, sent[1] }, { 150, "aa" })
    car = nil
    V.quick_repair("me")
    T.equal({ V.pay, #sent }, { 150, 1 }, "pas de voiture, pas de depense")
    car = "bb"
    V.quick_repair("me")
    V.quick_repair("me")
    T.equal({ V.pay, #sent }, { 50, 2 }, "il reste 50 $ : refuse")
    T.equal(#hints, 5)
end)

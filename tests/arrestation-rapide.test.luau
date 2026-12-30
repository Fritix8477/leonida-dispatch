-- @sans-script-principal
-- Arme pointee a moins de 3 m d'une personne a pied : le bouton d'ordre l'arrete. Plus loin ou en voiture, il donne l'ordre.
local T = require("vise_test")

local function world()
    local w: any = { d = 2, cuffed = 0, said = 0, in_car = false }
    local C: any, V: any = {}, { ai_off = {}, talk_open = false }
    w.V = V
    w.s = { stage = "stopped", driver = "ped", foot = true, record = { name = "Ana Ray" } }
    V.ai = function() return true end
    V.cuff = function(s) w.cuffed += 1; s.cuffed = true end
    V.say = function() w.said += 1 end
    V.type_stays_in = function() return false end
    V.persona_of = function() return "polite" end
    V.defies = function(s) return s ~= nil and s.surprise ~= nil end
    require("leonida_dispatch/controles/command")({ C = C, V = V, log = function() end, hint = function() end,
        call = function(name)
            if name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then return true, 0, 1, 0 end
            return true, true
        end,
        pos = function(h) return 0, if h == "ped" then w.d else 0, 0 end, valid = function(h) return h ~= nil end,
        is_dead = function() return false end, vehicle_of = function(h) return if h == "ped" and w.in_car then "car" else nil end,
        dist_between = function() return w.d end, rand = function() return 0 end, stop = function() return w.s end })
    function w.run(n) for _ = 1, n do V.update_command("me", 0.1) end end
    function w.press() V.want_command = true; w.run(1) end
    return w
end

T.test("arrestation rapide: a moins de 3 m, une seule pression menotte", function()
    local w = world()
    w.run(6)
    T.equal(w.V.command_prompt().label, "Arreter")
    w.press()
    T.equal({ w.cuffed, w.said }, { 1, 0 })
    w.run(1)
    T.truthy(w.V.command_prompt().label ~= "Arreter", "deja menotte : le bouton redonne des ordres")
end)

T.test("arrestation rapide: plus loin ou au volant, le bouton donne un ordre", function()
    for _, car in { false, true } do
        local w = world()
        w.d, w.in_car = if car then 2 else 6, car
        w.run(6)
        T.truthy(w.V.command_prompt().label ~= "Arreter")
        w.press()
        T.equal({ w.cuffed, w.said }, { 0, 1 })
    end
end)

T.test("arrestation rapide: l'ordre choisi dans la radio reste un ordre", function()
    local w = world()
    w.run(6)
    w.V.pick_n = 1
    w.press()
    T.equal({ w.cuffed, w.said }, { 0, 1 })
end)

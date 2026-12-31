local T = require("vise_test")

T.test("coffre: une arme du jeu trouvee a la fouille devient une preuve, pas celle que porte le policier", function()
    local C: any, there, held_by = {}, nil, nil
    local V: any = { nearby_peds = function() return { "driver" } end, system = function() end, suspects = function() return {} end }
    require("leonida_dispatch/rue/evidence")({ C = C, V = V, log = function() end, hint = function() end,
        pos = function() return 100, 50, 3 end, valid = function() return true end,
        call = function(name, _, a, b, _, _, model)
            if name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then return true, 0, 1, 0 end
            if name == "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE" then return true, if there ~= nil and model == C.GUN_MODELS[13] and b == 48 then there else nil end
            if name == "ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY" then return true, held_by == b end
            return true, true
        end })
    local r: any = { name = "Test" }
    T.equal({ V.trunk_gun("me", "car", r), r.gun_in_car == nil }, { false, true })
    there, held_by = "gun", "me"
    T.equal(V.trunk_gun("me", "car", r), false, "son arme de service")
    held_by = nil
    T.equal({ V.trunk_gun("me", "car", r), r.gun_in_car, r.gun_secured, #V.dropped_guns }, { true, true, false, 1 })
    T.equal(V.trunk_gun("me", "car", r), false, "une seule fois")
end)

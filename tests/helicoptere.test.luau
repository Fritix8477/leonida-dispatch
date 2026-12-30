-- Soutien aerien et rechargement du script : ni helicoptere, ni pilote, ni repere ne doivent rester dans le monde.
local T = require("vise_test")

local HELI, PILOT = "0x58FC7079F9A30ABA", "0x7D2042290C6283EF"

local function fixture(world: any): any
    local V: any = {
        ground_z = function(_, _, z) return z end, is_on_road = function() return true end, spawn_in_view = function() return false end,
        nearby_peds = function() return world.peds end, show_spawned_ped = function() end, keep_driver = function() end,
        same_session = function() return world.same_game end,
        hex = function(h: string): string return "x" .. h end,
        unhex = function(t: any): string? return if type(t) == "string" then string.sub(t, 2) else nil end,
        ai = function() return true end,
        delete_entity = function(h: string)
            world.at[h], world.model[h] = nil, nil
            table.insert(world.deleted, h)
            for _, list in { world.peds, world.cars } do
                local i = table.find(list, h)
                if i ~= nil then
                    table.remove(list, i)
                end
            end
            return true
        end,
        create_ped = function(_model, x, y, z)
            world.ask_ped = { x, y, z }
            return 1
        end,
    }
    local function call(name: string, _sig: string, ...: any): (boolean, any, any, any)
        local a = { ... }
        if name == "ENTITY::SET_ENTITY_COORDS_NO_OFFSET" then
            world.at[a[1]] = { a[2], a[3], a[4] }
        elseif name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then
            return true, 0, 1, 0
        elseif name == "ENTITY::GET_ENTITY_MODEL" then
            return true, world.model[a[1]]
        elseif name == "STREAMING::HAS_MODEL_LOADED" then
            return true, true
        elseif name == "VISE::_CREATE_VEHICLE" then
            world.ask_car = { a[2], a[3], a[4] }
            return true, 1
        elseif name == "PED::SET_PED_INTO_VEHICLE" then
            world.inside[a[1]] = a[2]
        end
        return true, nil
    end
    require("leonida_dispatch/renforts/air_support")({ V = V, log = vise.log, call = call, hint = function(_, text) world.said = text end,
        pos = function(h: string)
            local p = world.at[h]
            if p ~= nil then
                return p[1], p[2], p[3]
            end
            return nil
        end,
        valid = function(h: any) return h ~= nil and world.at[h] ~= nil end, is_dead = function() return false end,
        vehicle_of = function(p: string) return world.inside[p] end, nearby_vehicles = function() return world.cars end,
        dist_between = function() return 50 end, stop = function() return world.stop end, on_duty = function() return true end,
        says = nil, mark = function() world.blips += 1 return 7 end, remove_blip = function() world.blips -= 1 end })
    return V
end

local function new_world(): any
    return { peds = { "cop" }, cars = { "suspect_car" }, deleted = {}, inside = {}, blips = 0, same_game = true,
        at = { me = { 0, 0, 0 }, suspect_car = { 0, 30, 0 }, cop = { 14, -42, 0 } } :: any,
        model = { cop = PILOT, suspect_car = "0x1" } :: any,
        stop = { stage = "pursuit", vehicle = "suspect_car", driver = "suspect" } }
end

local function appear_ped(w: any)
    w.at.pilot, w.model.pilot = w.ask_ped, PILOT
    table.insert(w.peds, "pilot")
end

local function appear_heli(w: any)
    w.at.heli, w.model.heli = w.ask_car, HELI
    table.insert(w.cars, "heli")
end

local function run(V: any, times: number)
    for _ = 1, times do
        V.update_air_support("me", 0.2)
    end
end

T.test("helicoptere: en vol, le nettoyage retire appareil, pilote et repere", function()
    local w = new_world()
    local V = fixture(w)
    V.air_support_want = true
    run(V, 3)
    appear_heli(w)
    run(V, 4)
    appear_ped(w)
    run(V, 6)
    T.equal(V.air_support.phase, "flight")
    T.equal(w.blips, 1)
    T.equal(vise.storage.get("air_pending"), nil, "plus rien en attente une fois en vol")
    V.clear_air_support("me")
    T.equal(w.blips, 0)
    T.truthy(w.at.heli == nil and w.at.pilot == nil)
    T.truthy(w.at.cop ~= nil and w.at.suspect_car ~= nil, "les autres acteurs restent")
end)

T.test("helicoptere: demande encore en attente au rechargement, la nouvelle version la termine", function()
    local w = new_world()
    local V = fixture(w)
    V.air_support_want = true
    run(V, 3)
    appear_heli(w)
    run(V, 2) -- pilote demande, pas encore apparu
    T.truthy(w.ask_ped ~= nil and w.at.pilot == nil)
    V.clear_air_support("me") -- dernier geste de l'ancienne version
    T.equal(w.at.heli, nil)
    local after = fixture(w) -- la nouvelle version
    appear_ped(w)
    run(after, 4)
    T.equal(w.at.pilot, nil, "le pilote arrive en retard est retire")
    T.truthy(w.at.cop ~= nil, "un policier deja la, au meme modele, reste")
    run(after, 45) -- l'helicoptere, deja retire, n'est plus attendu au bout de 8 s
    T.equal(vise.storage.get("air_pending"), nil)
end)

T.test("helicoptere: une nouvelle partie oublie l'ancienne demande", function()
    local w = new_world()
    vise.storage.set("air_pending", { x = 14, y = -42, z = 0.8, peds = {}, cars = {} })
    w.same_game = false
    local V = fixture(w)
    run(V, 5)
    T.equal(#w.deleted, 0)
    T.equal(vise.storage.get("air_pending"), nil)
end)

T.test("helicoptere: le joueur roule vite, sans route derriere lui : l'equipage est trouve quand meme", function()
    local w = new_world()
    local V = fixture(w)
    V.is_on_road = function() return false end
    -- listes du jeu : 60 m autour du joueur ; la recherche autour d'un point voit le reste
    local function near(x, y, _z, r, what)
        local out = {}
        for _, h in (if what == 1 then w.peds else w.cars) do
            local p = w.at[h]
            if p ~= nil and (p[1] - x) ^ 2 + (p[2] - y) ^ 2 < r * r then table.insert(out, h) end
        end
        return out
    end
    V.entities_near = near
    V.nearby_peds = function() return near(w.at.me[1], w.at.me[2], 0, 60, 1) end
    V.air_support_want = true
    local asked_car, asked_ped = 0, 0
    for i = 1, 60 do
        w.at.me = { 0, i * 9, 0 } -- 45 m/s
        w.at.suspect_car = { 0, i * 9 + 30, 0 }
        V.update_air_support("me", 0.2)
        if w.ask_car ~= nil and w.at.heli == nil then
            asked_car += 1
            if asked_car == 6 then appear_heli(w) end -- 1,2 s plus tard, la ou il etait demande
        elseif w.ask_ped ~= nil and w.at.pilot == nil then
            asked_ped += 1
            if asked_ped == 6 then appear_ped(w) end
        end
        if w.inside.pilot == nil then w.at.heli = w.at.heli and { w.at.heli[1], w.at.heli[2], w.at.heli[3] } end
    end
    T.equal(V.air_support ~= nil and V.air_support.phase, "flight")
    T.equal(w.blips, 1)
end)

T.test("helicoptere: rien n'arrive, trois essais puis le joueur est prevenu", function()
    local w = new_world()
    local V = fixture(w)
    V.air_support_want = true
    for _ = 1, 400 do V.update_air_support("me", 0.2) end
    T.equal(V.air_support, nil)
    T.equal(V.air_support_want, false)
    T.equal(w.said, "Central : aucun helicoptere disponible pour le moment.")
end)

T.test("helicoptere: distance, un appareil qui n'avance pas est ramene puis pilote par le mod", function()
    local w = new_world()
    local V = fixture(w)
    local steered = 0
    V.fly_aircraft = function() steered += 1 end
    V.new_flight = function(x, y, z, h, v) return { x = x, y = y, z = z, h = h, v = v } end
    V.air_support_want = true
    run(V, 3)
    appear_heli(w)
    run(V, 4)
    appear_ped(w)
    run(V, 6)
    for i = 1, 200 do
        w.at.suspect_car = { 0, 30 + i * 6, 0 }
        V.update_air_support("me", 0.2)
    end
    T.truthy(steered > 0)
    T.truthy(w.at.suspect_car[2] - w.at.heli[2] < 400)
end)

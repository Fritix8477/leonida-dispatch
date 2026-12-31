local T = require("vise_test")
-- la voiture d'un appel est creee des que l'appel est accepte, loin du policier, puis reperee et retrouvee

local function world()
    local C: any, frozen, at, roads, blip, route = {}, {}, { me = { 0, 0, 0 } }, {}, nil, nil
    local V: any = { police_models = {}, route = {}, drop_mates = function() end, keep_driver = function() end, board_mates = function(_, j) j.mates = {} end,
        mates_found = function() end, ai = function() end, nearby_peds = function() return {} end, is_cycle = function() return false end,
        create_ped = function() return 1 end, remove_blip = function() end, clear_route = function() end, say = function() end }
    local gone, found, said = {}, nil, {}
    local M: any = setmetatable({ C = C, V = V, log = function(t) table.insert(said, t) end, pick = function(l) return l[1] end, rand = function() return 0.5 end,
        rand_int = function(a) return a end, hint = function() end, stop = function() return nil end, player_ped = function() return "me" end,
        GameUI = { blip = function() return 7 end }, nearby_vehicles = function() return {} end, driver_of = function() end, speed = function() return 0 end,
        pos = function(h) if at[h] == nil then return nil end return table.unpack(at[h]) end, valid = function(h) return at[h] ~= nil end, is_dead = function() return false end,
        vehicle_of = function(h) return if h == "drv" then "car" else nil end, dist_between = function() return 0 end,
        found = function(_, kind, car) found = { kind.id, car } end,
        call = function(name, _, a, b, c, d)
            if name == "STREAMING::HAS_MODEL_LOADED" then return true, true end
            if name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then return true, 0, 1, 0 end
            if name == "ENTITY::FREEZE_ENTITY_POSITION" then frozen[a] = b end
            if name == "ENTITY::SET_ENTITY_COORDS_NO_OFFSET" then at[a] = { b, c, d } end
            if name == "MAP::SET_BLIP_COORDS" then blip = { b, c } end
            if name == "PATH::IS_POINT_ON_ROAD" then return true, false end -- aucune route trouvee a l'ancienne facon
            return true, true
        end }, { __index = function() return function() end end })
    V.registry = function() return {}, function() end end
    V.place_dist = function(_, p) return math.sqrt((p.x - at.me[1]) ^ 2 + (p.y - at.me[2]) ^ 2) end
    V.fmt_dist = tostring
    V.set_route = function(x, y) route = { x, y } end
    V.delete_entity = function(h) gone[h] = true; at[h] = nil end
    V.road_node = function(x, y) -- une route a 40 m du lieu, connue seulement a 20 m autour
        table.insert(roads, { x, y })
        return if math.abs(x - 940) < 20 and math.abs(y) < 20 then { 940, 0, 5, 90 } else nil
    end
    C.CALLOUTS, C.STYLE_NORMAL = {}, 0
    require("leonida_dispatch/suspects/suspect")(M)
    require("leonida_dispatch/rue/dispatch")(M)
    V.ground_z = function() return nil end
    local W: any = { V = V, C = C, at = at, frozen = frozen, gone = gone }
    function W.blip() return blip end
    function W.route() return route end
    function W.found() return found end
    function W.make() -- la voiture tombe pendant qu'on la cherche, puis le conducteur monte
        T.truthy(V.sp ~= nil and V.sp.wait and V.sp.node)
        V.find_new = function(what)
            local h = if what == "car" then "car" else "drv"
            at[h] = { V.sp.x, V.sp.y, V.sp.z - 9 }
            return h
        end
        V.sp.phase = "find_car"
        for _ = 1, 20 do if V.sp ~= nil then V.update_spawn_suspect("me", 0.1) end end
        T.equal(V.sp, nil)
    end
    return W
end

T.test("appel: la voiture est creee sur la route des l'appel accepte, et le repere y va", function()
    local W = world()
    local V, kind = W.V, { id = "fugitive" }
    V.begin_respond("me", kind, { name = "Parc", x = 900, y = 0, z = 5 })
    V.update_respond("me", 0.1)
    T.equal({ V.sp.x, V.sp.y, V.sp.h }, { 940, 0, math.rad(90) }, "a 900 m, sans attendre d'arriver")
    W.make()
    T.equal({ V.pre.car, W.frozen.car, W.at.car[3] }, { "car", true, 5.5 }, "remise sur la route et figee : le sol n'est pas charge")
    V.update_respond("me", 0.1)
    T.equal({ V.respond.place.x, W.blip()[1], W.route()[1], V.respond.place.name }, { 940, 940, 940, "Parc" })
    W.at.me = { 900, 0, 5 } -- arrive : le suspect est la, il part
    V.update_respond("me", 0.1)
    T.equal({ W.found(), V.pre == nil, V.respond == nil, W.frozen.car }, { { "fugitive", "car" }, true, true, false })
end)

T.test("appel: si la voiture disparait en route une autre est creee, et refuser l'appel l'enleve", function()
    local W = world()
    local V = W.V
    V.begin_respond("me", { id = "fugitive" }, { name = "Parc", x = 900, y = 0, z = 5 })
    V.update_respond("me", 0.1)
    W.make()
    V.update_respond("me", 0.1)
    W.at.car = nil
    V.update_respond("me", 0.1)
    T.equal({ V.pre == nil, W.gone.drv }, { true, true })
    V.update_respond("me", 5)
    W.make()
    T.equal(V.pre.car, "car")
    V.give_back_call()
    T.equal({ V.pre == nil, W.gone.car, V.respond == nil }, { true, true, true })
end)

T.test("appel: sans route connue, on redemande en route sans remplir le journal, et un pieton attend le sol", function()
    local W = world()
    local V = W.V
    V.begin_respond("me", { id = "fugitive" }, { name = "Ile", x = 3000, y = 0, z = 5 })
    for _ = 1, 100 do V.update_respond("me", 1) end
    T.equal({ V.sp == nil, V.pre == nil, V.respond ~= nil }, { true, true, true })
    V.begin_respond("me", { id = "purse", on_foot = true }, { name = "Parc", x = 900, y = 0, z = 5 })
    V.update_respond("me", 0.1)
    T.equal(V.sp, nil)
end)

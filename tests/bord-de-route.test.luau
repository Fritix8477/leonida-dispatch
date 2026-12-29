-- @sans-script-principal
-- Controle routier : le conducteur se gare au vrai bord de la route, et comme avant quand le jeu ne le donne pas.
local T = require("vise_test")

local EDGE = "PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING"

-- une voiture a (0, 0) qui roule vers le nord ; `ground` : hauteur du sol selon x
local function world(ground: (number) -> number)
    local C: any, V: any = { STYLE_NORMAL = 1 }, { ai_off = {}, yielding = {} }
    local w: any = { V = V, C = C, v = 10 }
    V.keep_driver = function() end
    V.ground_z = function(x: number) return ground(x) end
    V.ai = function(_, _, _, _, _, x: number, y: number) w.x, w.y = x, y; return true end
    require("leonida_dispatch/controles/bord_de_route")({ C = C, V = V, log = function() end,
        call = function() return true, 0, 1, 0 end, pos = function() return 0, 0, 0 end, speed = function() return w.v end })
    w.s = { vehicle = T.handle(50), driver = T.handle(51) }
    return w
end

local function edge_at(x: number, heading: number)
    T.fake(EDGE, "b", true)
    T.fake_out_buf(EDGE, 4, "v3", x, 20, 0)
    T.fake_out_buf(EDGE, 5, "f32", heading)
end

T.test("bord de route: le jeu ne le connait pas, 4 m a droite comme avant", function()
    T.fake(EDGE, "b", false)
    local w = world(function() return 0 end)
    T.equal(w.V.pull_aside(w.s), true)
    T.equal(w.x, 4)
    T.equal(w.s.pull.ok_right, 2)
end)

T.test("bord de route: trottoir, la voiture s'arrete contre le bord", function()
    edge_at(5, 0)
    T.fake("MISC::IS_POSITION_OCCUPIED", "b", false)
    local w = world(function(x) return if x > 5 then 0.15 else 0 end)
    T.equal(w.V.pull_aside(w.s), true)
    T.near(w.s.pull.tx, 3.9, 0.01) -- une demi-voiture en deca du bord
    T.near(w.s.pull.ok_right, 2.4, 0.01)
end)

T.test("bord de route: accotement plat et libre, elle y monte", function()
    edge_at(5, 0)
    T.fake("MISC::IS_POSITION_OCCUPIED", "b", false)
    local w = world(function() return 0 end)
    w.V.pull_aside(w.s)
    T.near(w.s.pull.tx, 6.4, 0.01)
end)

T.test("bord de route: accotement occupe, elle reste sur la chaussee", function()
    edge_at(5, 0)
    T.fake("MISC::IS_POSITION_OCCUPIED", "b", true)
    local w = world(function() return 0 end)
    w.V.pull_aside(w.s)
    T.near(w.s.pull.tx, 3.9, 0.01)
end)

T.test("bord de route: le bord d'une rue qui croise est refuse", function()
    edge_at(5, 90)
    local w = world(function() return 0 end)
    w.V.pull_aside(w.s)
    T.equal(w.x, 4)
end)

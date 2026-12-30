-- @sans-script-principal
-- Les appels de rue/ : comment ils se terminent, ce que recoit le SWAT, et les petites regles que les relectures ont corrigees.
local T = require("vise_test")

-- a module's M: what the test names, and for the rest a function that does nothing
local function fake(given)
    return setmetatable(given, { __index = function() return function() end end }) :: any
end

local function incidents()
    local V = setmetatable({}, { __index = function(_, k)
        return if type(k) == "string" and string.match(k, "^[a-z_]+$") and k ~= "incident" then function() end else nil end }) :: any
    local C: any = { CALLOUTS = {}, SWAT_CALLOUTS = {} }
    local w: any = { dead = {} }
    local M = fake({ C = C, V = V, pos = function() return 0, 0, 0 end, valid = function(h) return h ~= nil end,
        is_dead = function(h) return w.dead[h] == true end })
    require("leonida_dispatch/rue/incident")(M)
    return V, C, w
end
local function scene(actors, more)
    local e: any = { actors = actors, stage = { x = 0, y = 0, cars = {} }, t = 30, there_t = 30, idle = 6, runs = 0, has_bad = false }
    for k, v in more or {} do e[k] = v end
    return e
end

T.test("appels: une fuite n'est gagnee que si le suspect est pris", function()
    local V = incidents()
    local gone = { { def = {}, bad = true, state = "stop" } }
    T.equal((V.incident_verdict("me", scene(gone, { runs = 1, has_bad = true }))), "ok")
    T.equal((V.incident_verdict("me", scene(gone, { runs = 1, has_bad = true, caught = true }))), "good")
end)

T.test("appels: une poursuite partie loin de la scene se termine selon la prise, pas en abandon", function()
    local V = incidents()
    local function gang() return { { def = {}, bad = true, state = "there" }, { def = {}, bad = true, state = "arrested" } } end
    local far = { x = 900, y = 0, cars = {} }
    T.equal((V.incident_verdict("me", scene(gang(), { stage = far, runs = 1, has_bad = true, caught = true }))), "good")
    T.equal((V.incident_verdict("me", scene(gang(), { stage = far, runs = 1, has_bad = true }))), "ok")
    T.equal((V.incident_verdict("me", scene(gang(), { stage = far, has_bad = true }))), "bad")
    T.equal((V.incident_verdict("me", scene(gang(), { runs = 1, has_bad = true }))), nil) -- one still stands there
end)

T.test("appels: une fete se termine quand l'hote est emmene, et reste ouverte tant qu'il est la", function()
    local V = incidents()
    local host = { def = { topics = {}, kind = {} }, state = "arrested" }
    local guest = { def = {}, state = "there" }
    T.equal((V.incident_verdict("me", scene({ host, guest }))), "good")
    host.state = "gone"
    T.equal((V.incident_verdict("me", scene({ host, guest }))), "ok")
    host.state = "there"
    T.equal((V.incident_verdict("me", scene({ host, guest }))), nil)
end)

T.test("appels: un innocent arrete ne fait pas gagner l'appel", function()
    local V = incidents()
    local a = { def = { topics = {}, kind = {}, suspect = true }, guilty = false, state = "arrested" }
    T.equal((V.incident_verdict("me", scene({ a }))), "ok")
    a.guilty = true
    T.equal((V.incident_verdict("me", scene({ a }))), "good")
end)

T.test("suspects: une arme se reconnait aussi dans les textes anglais", function()
    local V: any = {}
    require("leonida_dispatch/suspects/armed")(fake({ C = { STAGE_NEXT = {}, STAGE_TEXT = {} }, V = V }))
    for text, gun in { ["a loaded handgun"] = true, ["un fusil"] = true, ["une arme de poing chargee"] = true, ["un sachet"] = false } do
        T.equal(V.is_armed({ carry = { text = text } }), gun)
    end
end)

T.test("suspects: viser quelqu'un qui va reagir ne l'arrete pas", function()
    local V: any, now = {}, 10
    require("leonida_dispatch/suspects/imprevus")(fake({ C = {}, V = V, clock = function() return now end }))
    local s = { stage = "stopped", sign_until = 14 }
    T.equal(V.defies(s), true)
    now = 15
    T.equal(V.defies(s), false)
end)

T.test("appels: chacun a sa priorite, et le SWAT recoit otages, forcenes et braquages mais aucune petite affaire", function()
    local V, C = incidents()
    C.CALLOUTS = require("leonida_dispatch/missions/calls")
    local hidden = {}
    V.add_kind = function(k) hidden[k.id] = k end
    V.kind_by_id = function(id)
        for _, k in C.CALLOUTS do if k.id == id then return k end end
        return hidden[id]
    end
    V.run = function(name, f, ...) local ok, err = pcall(f, ...); T.truthy(ok, name .. " " .. tostring(err)); return ok end
    require("leonida_dispatch/rue/incidents")(fake({ C = C, V = V }))
    for _, k in C.CALLOUTS do
        T.truthy(k.prio == 1 or k.prio == 2 or k.prio == 3, tostring(k.id))
    end
    local swat = {}
    for _, k in C.SWAT_CALLOUTS do swat[k.id] = true end
    for _, id in { "hostage", "barricade", "raid", "bankrob", "holdup" } do T.truthy(swat[id], id) end
    for _, id in { "party", "missing", "cabfare", "vandalism", "purse" } do T.truthy(not swat[id], id) end
end)

T.test("manette: a cote de sa voiture, Y ouvre la portiere ; sinon il parle au passant", function()
    local reach = 3 :: number?
    local V: any = { part = false, incident_actor = function() return nil end }
    for _, name in { "job", "system", "topic", "talker", "happening" } do V[name] = function() end end
    require("leonida_dispatch/rue/liens")(fake({ C = { CONTROLS = { accept = { "Y" } }, PATROL_CARS = {} }, V = V, valid = function(h) return h ~= nil end,
        dist_between = function() return 1.5 end, vehicle_of = function() return nil end }))
    V.person_near, V.car_reach = "passant", function() return reach end
    T.equal(V.talk_person("me", nil), nil)
    reach = nil
    T.equal(V.talk_person("me", nil), "passant")
end)

T.test("armes: plusieurs a la fois passent par le canal du plugin, sinon par le fichier", function()
    local V: any = {}
    local given = {}
    vise.events.on("lp.give", function(text) if text ~= nil then table.insert(given, text) end end)
    require("leonida_dispatch/technique/native")(fake({ C = {}, V = V, valid = function() return true end,
        call = function() return true, false end, hex = function() return string.rep("0", 32) end }))
    V.native_give("one", "pistol")
    T.equal({ #given, V.native_seq > 0 }, { 0, true })
    V.give_channel = true
    V.native_give("one", "pistol")
    V.native_give("two", "smg")
    T.wait(2)
    T.equal(#given, 2)
    T.truthy(string.find(given[2], "^2 0+ 9B877501 swap 0 %-$") ~= nil, given[2])
end)

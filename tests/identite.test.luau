-- @sans-script-principal
-- La meme voiture garde le meme conducteur, avec nos contraventions dans son casier.
local T = require("vise_test")

local function world()
    local C: any = { FIRST_NAMES = { "Ana", "Bo", "Cy", "Di" }, LAST_NAMES = { "Ray", "Sol", "Tor", "Uma" },
        CONTRABAND = { { text = "un sachet", arrest = true } } }
    local V: any = { store = { get = function() return nil end, set = function() end }, plate_of = function(h) return "TAG " .. h end }
    local seed = 7
    local function rand() seed = (seed * 16807) % 2147483647; return seed / 2147483647 end
    local function rand_int(a, b) return a + math.floor(rand() * (b - a + 1)) end
    local M: any = { C = C, V = V, MT = { list = function(_, f) return f end }, rand = rand, rand_int = rand_int, pick = function(l) return l[rand_int(1, #l)] end }
    for _, f in { "log", "call", "valid", "pos", "vehicle_of", "is_dead", "speed", "driver_of", "is_cop_quiet", "hint" } do
        M[f] = function() end
    end
    require("leonida_dispatch/suspects/traffic")(M)
    return V, C
end

local SELF = { id = "self", contraband = 0.2 }

T.test("identite: la meme voiture garde nom, papiers, plaque et casier", function()
    local V = world()
    local a = V.record_for("car", { warrant = 0, stolen = false }, true) -- plaque verifiee avant l'arret
    local n = #a.priors
    V.add_prior("car", "Exces de vitesse")
    local b = V.record_for("car", SELF, true)
    T.equal({ b.name, b.age, b.address, b.license, b.plate }, { a.name, a.age, a.address, a.license, "TAG car" })
    T.equal(#b.priors, n + 1)
    T.equal(b.priors[n + 1], "Exces de vitesse (2026)")
    T.equal(b.searched, false, "la fouille est a refaire")
end)

T.test("identite: un second regard ne rend pas la voiture volee, un appel du central si", function()
    local V = world()
    V.record_for("car", { warrant = 0, stolen = false }, true)
    T.equal(V.record_for("car", { warrant = 1, stolen = true }, true).stolen, false)
    local r = V.record_for("car", { id = "stolen", stolen = true, warrant = 1, record = { license = "Suspended" } }, true)
    T.equal({ r.stolen, r.warrant, r.license }, { true, true, "Suspended" })
    T.truthy(r.warrant_for ~= nil and r.owner ~= r.name)
    r = V.record_for("car", SELF, true)
    T.equal({ r.stolen, r.warrant, r.license }, { true, true, "Suspended" }, "et cela reste")
end)

T.test("fouille: l'alcool ouvert ne justifie jamais une arrestation, le reste toujours", function()
    local V, C = world()
    for _, item in C.OPEN_ALCOHOL do T.equal(item.arrest, false) end
    local drunk = 0
    for i = 1, 200 do
        local r = V.record_for("c" .. i, { dui = true, contraband = 0 }, true)
        if r.contraband ~= nil then
            T.equal(r.contraband.arrest, false)
            T.truthy(r.bac >= C.LEGAL_BAC)
            drunk += 1
        end
    end
    T.truthy(drunk > 50 and drunk < 130, tostring(drunk))
end)

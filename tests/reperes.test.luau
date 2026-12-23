-- Postes et garages sur la mini-carte : seulement a proximite, tous sur la grande carte.
local T = require("vise_test")

local function world()
    local w: any = { x = 0, paused = false, made = 0, live = {}, gone = false }
    local V: any = {}
    require("leonida_dispatch/affichage/reperes")({ C = {}, V = V, log = function() end,
        pos = function() return w.x, 0, 0 end,
        call = function(name)
            if name == "MISC::_GET_PAUSE_STATE_FLAGS" then return true, w.paused end
            if w.gone then return false end
            return true, 1000, 0
        end })
    local id: number? = nil
    local function step(x: number, check: boolean?): boolean
        w.x = x
        V.read_places("me")
        id = V.place_blip(id, { x = 1000, y = 0 }, check == true,
            function() w.made += 1; w.live[w.made] = true; return w.made end, function(n) w.live[n] = nil end)
        return id ~= nil
    end
    return w, step
end

local function count(t: any): number
    local n = 0
    for _ in t do n += 1 end
    return n
end

T.test("reperes: visibles pres du joueur, sans clignoter a la limite", function()
    local w, step = world()
    T.equal({ step(0), step(600), step(660), step(640), step(610), step(590) }, { false, false, true, true, true, false })
    T.equal(count(w.live), 0)
    T.equal(w.made, 1)
end)

T.test("reperes: la grande carte montre tout, meme de loin", function()
    local w, step = world()
    T.equal(step(0), false)
    w.paused = true
    T.equal(step(0), true)
    w.paused = false
    T.equal(step(0), false)
    T.equal(count(w.live), 0)
end)

T.test("reperes: une reponse toujours vraie du jeu n'affiche pas tout en permanence", function()
    local w, step = world()
    w.paused = true
    T.equal({ step(0), step(0) }, { false, false })
    T.equal(step(900), true)
end)

T.test("reperes: un repere efface par une sauvegarde chargee revient", function()
    local w, step = world()
    step(900)
    w.gone = true
    T.equal(step(900, true), true)
    T.equal(w.made, 2)
    T.equal(count(w.live), 1)
end)

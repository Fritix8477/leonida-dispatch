-- Postes et garages : sur la mini-carte a moins de 500 m, tous sur la grande carte.
-- Le menu pause arrete le jeu et le mod : les reperes doivent exister des l'appui sur le bouton.
local T = require("vise_test")

local function world()
    local w: any = { x = 0, t = 10, frame = 0, control = false, busy = false, made = 0, live = {}, gone = false }
    local V: any = {}
    require("leonida_dispatch/affichage/reperes")({ C = {}, V = V, log = function() end,
        clock = function() return w.t end,
        pos = function() return w.x, 0, 0 end,
        call = function(name)
            if name == "MISC::GET_FRAME_COUNT" then return true, w.frame end
            if name == "PAD::IS_CONTROL_PRESSED" then return true, w.control end
            if w.gone then return false end
            return true, 1000, 0
        end })
    local id: number? = nil
    -- un tick du mod ; `dt` : temps reel depuis le precedent, `frozen` : le jeu n'a pas avance
    function w.step(x: number, check: boolean?, dt: number?, frozen: boolean?): boolean
        w.x = x
        w.t += dt or 0.02
        if not frozen then w.frame += 1 end
        V.read_places("me", w.busy, math.min(dt or 0.02, 0.1))
        id = V.place_blip(id, { x = 1000, y = 0 }, check == true,
            function() w.made += 1; w.live[w.made] = true; return w.made end, function(n) w.live[n] = nil end)
        return id ~= nil
    end
    return w, w.step
end

local function count(t: any): number
    local n = 0
    for _ in t do n += 1 end
    return n
end

T.test("reperes: visibles a moins de 500 m, sans clignoter a la limite", function()
    local w, step = world()
    T.equal({ step(0), step(490), step(510), step(490), step(460), step(440) }, { false, false, true, true, true, false })
    T.equal(count(w.live), 0)
    T.equal(w.made, 1)
end)

T.test("reperes: tous crees au tick meme de l'appui, puis retires au retour en jeu", function()
    local w, step = world()
    T.equal(step(0), false)
    w.control = true
    T.equal(step(0), true)
    w.control = false
    T.equal(step(0), true) -- le menu met un instant a s'ouvrir
    T.equal(step(0, false, 20), false) -- vingt secondes sans tick : retour du menu
    T.equal(count(w.live), 0)
end)

T.test("reperes: le bouton qui ferme la carte ne les rallume pas", function()
    local w, step = world()
    step(0)
    w.control = true
    step(0)
    T.equal({ step(0, false, 20), step(0), step(0) }, { false, false, false })
    w.control = false
    step(0)
    w.control = true
    T.equal(step(0), true) -- un nouvel appui les remet
end)

T.test("reperes: un appui sans carte, ou qui ferme un menu du mod, ne laisse rien", function()
    local w, step = world()
    step(0)
    w.control = true
    step(0)
    w.control = false
    for _ = 1, 100 do step(0) end
    T.equal(count(w.live), 0)
    w.busy = true
    T.hold("ESCAPE") -- ferme la radio
    T.wait(50)
    T.equal(step(0), false)
    T.release("ESCAPE")
    T.wait(50)
    w.control = true -- mais si le jeu ouvre son menu, ils y sont
    T.equal(step(0), true)
end)

T.test("reperes: jeu fige mais mod encore appele, tout reste affiche", function()
    local w, step = world()
    for _ = 1, 30 do step(0, false, 0.02, true) end
    T.equal(step(0, false, 0.02, true), false) -- un compteur qui n'a jamais bouge ne prouve rien
    for _ = 1, 100 do step(0) end
    for _ = 1, 30 do step(0, false, 0.02, true) end
    T.equal(step(0, false, 0.02, true), true)
    T.equal(step(0), false)
end)

T.test("reperes: un repere efface par une sauvegarde chargee revient", function()
    local w, step = world()
    step(900)
    w.gone = true
    T.equal(step(900, true), true)
    T.equal(w.made, 2)
    T.equal(count(w.live), 1)
end)

T.test("reperes: hors service, le poste le plus proche reste indique", function()
    local V: any = {}
    require("leonida_dispatch/affichage/reperes")({ C = {}, V = V, log = function() end, clock = function() return 1 end,
        pos = function() return 0, 0, 0 end, call = function() return true, 1 end })
    V.read_places("me", false, 0.02)
    local far, further = { x = 3000, y = 0 }, { x = 5000, y = 0 }
    V.place_pin = V.nearest_place({ further, far })
    T.equal(V.place_pin, far)
    local function make() return 7 end
    T.equal(V.place_blip(nil, far, false, make, function() end), 7)
    T.equal(V.place_blip(nil, further, false, make, function() end), nil)
    V.place_pin = nil -- en service
    T.equal(V.place_blip(7, far, false, make, function() end), nil)
end)

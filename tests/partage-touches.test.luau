-- Les touches du jeu restent au joueur : monter en voiture (F), ouvrir un coffre, tourner a gauche sur un clavier QWERTY.
local T = require("vise_test")

local function modules()
    local w: any = { t = 0, pos = {}, car_of = nil, last = nil, blocked = {}, kit = 0, busy = false, radio = false }
    local V: any = { pad = false, radio_active = function() return w.radio end }
    V.UI = { busy = function() return w.busy end, input = { block_game = function() w.kit += 1 end, pressed = function() return true end } }
    local M = { C = {}, V = V, log = function() end, now_s = function() return w.t end,
        valid = function(h) return w.pos[h] ~= nil end,
        pos = function(h) local p = w.pos[h]; if p == nil then return nil end; return p[1], p[2], p[3] end,
        vehicle_of = function() return w.car_of end,
        call = function(name, _, _, h)
            if name == "PLAYER::GET_PLAYERS_LAST_VEHICLE" then return true, w.last end
            w.blocked[h] = true
            return true
        end }
    require("leonida_dispatch/commandes/partage")(M)
    V.share_controls()
    return V, w
end

local ENTER, INTERACT = 0xCEFD9220, 0xF6BB7378

T.test("touches: radio ouverte au clavier, la voiture et les objets restent utilisables", function()
    local V, w = modules()
    w.busy, w.radio = true, true
    V.UI.input.block_game()
    T.equal(w.kit, 0)
    T.equal(w.blocked[ENTER], nil)
    T.equal(w.blocked[INTERACT], nil)
    T.truthy(next(w.blocked) ~= nil) -- les fleches ne sortent pas le telephone
    V.pad = true -- manette : A, B et la croix servent a la radio, comme avant
    V.UI.input.block_game()
    T.equal(w.kit, 1)
    V.pad, w.radio = false, false -- autre menu (garage, achat) : comme avant
    V.UI.input.block_game()
    T.equal(w.kit, 2)
end)

T.test("touches: un bouton coince ne bloque plus le jeu apres la fermeture d'un menu", function()
    local V, w = modules()
    w.busy = true
    V.UI.input.block_game()
    w.busy = false
    V.UI.input.block_game()
    T.equal(w.kit, 2) -- l'appui qui ferme n'arrive pas au jeu
    w.t = 1
    V.UI.input.block_game()
    T.equal(w.kit, 2)
    local wrapped = V.UI.input.block_game
    V.share_controls()
    T.equal(V.UI.input.block_game, wrapped)
end)

T.test("touches: pres de sa voiture, les autres boutons s'effacent", function()
    local V, w = modules()
    w.pos.me, w.pos.car, w.last = { 0, 0, 0 }, { 4, 0, 0 }, "car"
    T.equal(V.car_first("me", 3), true)
    T.equal(V.car_first("me", 1.5), false) -- juste devant l'agent ou la porte
    w.t, w.pos.car = 1, { 5, 0, 0 } -- pas de clignotement a la limite
    T.equal(V.car_first("me", 3), true)
    w.t, w.pos.car = 2, { 9, 0, 0 }
    T.equal(V.car_first("me", 3), false)
    w.t, w.pos.car, w.car_of = 3, { 0, 0, 0 }, "car"
    T.equal(V.car_first("me", 3), false)
    w.t, w.car_of, w.pos.car = 4, nil, nil -- voiture disparue
    T.equal(V.car_first("me", 3), false)
end)

local function lights(saved: { [string]: any }): (string, string, any)
    for _, key in { "keyboard_layout", "language", "keybinds", "layout_checked" } do vise.storage.set(key, saved[key]) end
    local V: any = {}
    require("leonida_dispatch/commandes/controls")({ C = { CONTROLS = {} }, V = V, now_s = function() return 0 end })
    return V.binding_text("lights"), V.binding_text("pattern"), V
end

T.test("touches: les gyrophares suivent le clavier AZERTY ou QWERTY", function()
    T.equal((lights({})), "A") -- francais, sans information : comme avant
    T.equal((lights({ language = "en" })), "Q")
    T.equal((lights({ language = "en", keyboard_layout = "azerty" })), "A")
    T.equal((lights({ language = "fr", keyboard_layout = "qwerty" })), "Q")
    -- ancien reglage par defaut enregistre avec les autres touches : corrige une fois
    local l, p = lights({ keyboard_layout = "qwerty", keybinds = { radio = "F8", lights = "A", pattern = "Shift+A" } })
    T.equal(l, "Q")
    T.equal(p, "Shift+Q")
    T.equal(vise.storage.get("keybinds").radio, "F8")
    -- choix du joueur respecte
    T.equal((lights({ keyboard_layout = "qwerty", layout_checked = true, keybinds = { lights = "A" } })), "A")
    T.equal((lights({ keyboard_layout = "qwerty", keybinds = { lights = "L" } })), "L")
    T.equal((lights({ keyboard_layout = "qwerty", keybinds = { lights = "A", radio = "Q" } })), "A")
end)

T.test("touches: viser et tirer ne pilotent pas la radio, Retour et Entree si", function()
    local V, w = modules()
    w.busy, w.radio = true, true
    local I = V.UI.input
    T.equal({ I.pressed("back"), I.pressed("accept"), I.pressed("up") }, { true, true, true }) -- sans la souris : comme avant
    T.hold("RMB") -- clic droit : le jeu dit aussi "retour"
    T.wait(50)
    T.equal(vise.input.is_down(2), true)
    T.equal({ I.pressed("back"), I.pressed("accept"), I.pressed("up") }, { false, true, true })
    w.radio = false
    T.equal(I.pressed("back"), true, "garage et achats : le clic droit revient toujours en arriere")
    w.radio = true
    T.hold("BACK")
    local hit = 0
    for _ = 1, 5 do
        if I.pressed("back") then hit += 1 end
        vise.wait(0)
    end
    T.equal(hit, 1, "Retour arriere marche en visant")
    T.release("BACK")
    T.release("RMB")
    T.hold("LMB")
    T.wait(50)
    T.equal(I.pressed("accept"), false)
    T.release("LMB")
end)

T.test("touches: telephone en main, la croix et Y sont pour lui ; LB ne le sort pas", function()
    local V, w = modules()
    local open = false
    V.phone_open = function() return open end
    local function hits(): number
        local n = 0
        T.pad_hold("Y")
        for _ = 1, 4 do
            if V.pad_plain("Y") then n += 1 end
            vise.wait(0)
        end
        T.pad_release("Y")
        T.wait(50)
        return n
    end
    T.equal(hits(), 1)
    open = true
    T.equal(hits(), 0)
    open = false
    T.equal(w.blocked[0x4CF871D0], nil)
    T.pad_hold("LB")
    T.wait(50)
    T.equal(hits(), 0, "LB + Y n'est pas Y")
    V.share_controls()
    T.equal(w.blocked[0x4CF871D0], true)
    T.pad_release("LB")
end)

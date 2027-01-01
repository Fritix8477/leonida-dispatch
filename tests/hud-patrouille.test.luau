-- Le HUD de patrouille (affichage/hud_unit.luau) : codes, budget d'images, mode discret, secours sans image.
local T = require("vise_test")

local function fixture(no_picture: boolean?)
    local Draw = require("ui_kit_draw")
    local L = require("leonida_dispatch/langues/locale")
    local w: any = { clock = 100, state = {}, plain = 0 }
    Draw.picture = function(path, name) return if no_picture then nil else { key = path, name = name } end
    L.install_kit({ draw = Draw })
    L.select("fr")
    Draw.use("record")
    Draw.set_screen(3840, 2160)
    local C = { CALLOUT_ACCEPT_S = 20, CONTROLS = { radio = { "F6", "LB + D-pad Down" }, accept = { "Alt+Y", "D-pad Right" },
        decline = { "Alt+N", "LB + D-pad Left" }, finish = { "Alt+X", "LB + D-pad Left" }, talk = { "Alt+R", "Y" } } }
    local V: any = { UI = { draw = Draw, text = Draw.text }, locale = L, pad = true, tick_me = "me" }
    local M = { C = C, V = V, log = function() end, toasts = {}, clock_s = function() return w.clock end,
        show_hud = function() return w.hidden ~= true end, icon_draws = function() return {} end,
        stop = function() return w.state.stop end, offer = function() return w.state.offer end, offer_timer = function() return 13 end,
        valid = function() return true end, pos = function(e) if e == "me" then return 0, 0, 0 end return 120, 200, 0 end }
    require("leonida_dispatch/affichage/hud")(M)
    local plain = V.draw_unit
    V.draw_unit = function() w.plain += 1; plain() end
    require("leonida_dispatch/affichage/hud_unit")(M)
    V.fmt_dist, V.place_dist = function() return "820 FT" end, function() return 250 end
    T.fake("CAMERA::GET_GAMEPLAY_CAM_ROT", "v3", 0, 0, 0.4)
    T.fake("CLOCK::GET_CLOCK_HOURS", "i32", 21)
    T.fake("CLOCK::GET_CLOCK_MINUTES", "i32", 42)
    function w.hud(t: any)
        V.hud = { rank = "Sergent", xp = 1240, next_xp = 2000, pay = 4415, rep = 62, prisoners = 0, status = "Rejoignez le repere jaune",
            head = "EN PATROUILLE", area = "VICE CITY", prompt = { key = "radio", label = "Ouvrir la radio" } }
        for k, v in t do V.hud[k] = v end
        V.hud_state(V.hud, "me")
        return V.hud
    end
    function w.frame(): number
        T.wait(16)
        w.clock += 0.05
        Draw.begin_frame(0.05)
        V.draw_unit()
        return Draw.count()
    end
    return V, w
end

T.test("hud: chaque situation a son code radio", function()
    local V, w = fixture()
    local function code(): string
        local h = w.hud({})
        return h.code .. " " .. h.tone
    end
    T.equal(code(), "10-8 blue")
    V.radio_hold_dispatch = true
    T.equal(code(), "10-6 grey")
    w.state.offer = {}
    T.equal(code(), "13 amber")
    w.state.offer, V.respond = nil, { place = { x = 1, y = 2 } }
    T.equal(code(), "10-51 blue")
    V.respond, w.state.stop = nil, { stage = "pursuit", vehicle = "v" }
    T.equal(code(), "10-80 red")
    w.state.stop.stage = "stopped"
    T.equal(code(), "10-50 blue")
    w.state.stop, V.shootout = nil, { phase = "fight", place = { x = 1, y = 2 } }
    T.equal(code(), "10-32 red")
    V.shootout = { phase = "search", search_point = { x = 1, y = 2 } }
    T.equal(code(), "10-97 blue")
    V.shootout, V.distress_t = nil, 5
    T.equal(code(), "10-78 red")
end)

T.test("hud: reste sous la limite d'images du jeu et garde ses boutons", function()
    local V, w = fixture()
    V.lights_veh, V.backups, V.air_support, V.roadblock = "c", { a = {}, b = {} }, {}, {}
    w.state.stop = { stage = "stopped", vehicle = "v" }
    w.hud({ head = "SUSPECT DE VOL A MAIN ARMEE", status = "Rejoignez un commissariat ou demandez un transport", sub = "Plaque KZT B42",
        dist = "0.75 MI", prompt = { key = "talk", label = "Parler au conducteur" }, prompt2 = { key = "finish", label = "Terminer le controle" } })
    for _ = 1, 20 do
        T.truthy(w.frame() <= 260, "de la place reste pour un message")
    end
    local full = V.unit_bottom
    T.truthy(full > 100)
    V.unit_bottom = nil
    w.hidden = true
    T.equal(w.frame(), 0)
    T.equal(w.plain, 0)
end)

T.test("hud: se replie en patrouille calme et revient des qu'il se passe quelque chose", function()
    local V, w = fixture()
    w.hud({})
    w.frame()
    local open = w.frame()
    w.clock += 13
    for _ = 1, 60 do w.frame() end
    local quiet = w.frame()
    T.truthy(quiet < open / 2, quiet .. " / " .. open)
    V.respond = { place = { x = 1, y = 2 } }
    w.hud({ head = "BRAQUAGE", prompt = { key = "finish", label = "Annuler l'intervention" } })
    for _ = 1, 60 do w.frame() end
    T.truthy(w.frame() > quiet * 2)
    V.respond, V.hud_discreet = nil, false
    w.hud({})
    w.clock += 60
    for _ = 1, 60 do w.frame() end
    T.truthy(w.frame() > quiet * 2, "reglage coupe : toujours deplie")
end)

T.test("hud: sans l'image, l'ancien affichage prend le relais", function()
    local _, w = fixture(true)
    w.hud({})
    T.truthy(w.frame() > 0)
    T.equal(w.plain, 1)
end)

T.test("hud: une erreur de dessin rend la main a l'ancien affichage sans couper la radio", function()
    local V, w = fixture()
    w.hud({})
    w.frame() -- la ligne de grade s'affiche les premieres secondes
    w.clock += 7
    V.hud.units = nil -- jamais le cas en jeu : force une erreur
    T.truthy(w.frame() > 0)
    T.equal(w.plain, 1)
    w.frame()
    T.equal(w.plain, 2)
end)

T.test("hud: taille et coin au choix, tout reste dans l'ecran", function()
    local V, w = fixture()
    local Draw = V.UI.draw
    w.hud({ prompt = { key = "accept", label = "Accepter" }, prompt2 = { key = "decline", label = "Refuser" } })
    local real, box = { image = Draw.image, text = Draw.text }, {}
    Draw.image = function(p, x, y, wide, high, ...)
        box = { math.min(box[1] or x, x), math.min(box[2] or y, y), math.max(box[3] or 0, x + wide), math.max(box[4] or 0, y + high) }
        return real.image(p, x, y, wide, high, ...)
    end
    local mine = Draw.image
    local W, H = Draw.width(), Draw.height()
    local function see(size: number, place: string): { number }
        V.hud_size, V.hud_place, box = size, place, {}
        w.frame()
        T.equal({ w.plain, Draw.image == mine, Draw.text == real.text }, { 0, true, true }, "le dessin est rendu comme avant")
        return box
    end
    local normal = see(1, "right")
    T.truthy(V.unit_bottom ~= nil)
    local wide = normal[3] - normal[1]
    for _, size in V.hud_sizes do
        for _, place in { "right", "left", "low" } do
            local b = see(size, place)
            T.truthy(math.abs((b[3] - b[1]) - wide * size) < 2, place .. " " .. size .. " : largeur")
            T.truthy(b[1] >= 0 and b[2] >= 0 and b[3] <= W + 30 and b[4] <= H, string.format("%s %.2f : %.0f %.0f %.0f %.0f", place, size, b[1], b[2], b[3], b[4]))
            if place == "left" then T.truthy(b[3] < W / 2 and b[1] < 60) end
            if place == "low" then T.truthy(b[2] > H / 2) end
        end
    end
    Draw.image = real.image
end)

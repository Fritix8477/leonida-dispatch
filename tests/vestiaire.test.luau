-- @sans-script-principal
-- Le vestiaire (affichage/screens.luau) : navigation a la manette, un achat par pression, et le dessin en lames.
local T = require("vise_test")

local function world(rows: any)
    local w: any = { keys = {}, drawn = {}, on_duty = true }
    local C: any = { CONTROLS = { ui_ok = { "Enter", "A" }, ui_back = { "Backspace", "B" } }, RANKS = { { name = "Agent" } } }
    local V: any = { pad = true, pay = 200, ui_ready = true, hud_failed = false, armory = { owned = {}, carry = {} } }
    w.V, w.C = V, C
    local draw: any = { count = function() return 0 end, width = function() return 1920 end, height = function() return 1080 end,
        measure = function(s, n) return #s * n * 0.6 end, cap_size = function(n) return n end, font_source = function() return "" end,
        state = {}, has_icon = function() return false end, set_alpha = function() end, clip = function() end,
        picture = function(path) return path end, rect = function() end, round_rect = function() end,
        image = function(path) w.drawn[path] = (w.drawn[path] or 0) + 1 end, text = function() end }
    V.UI = { draw = draw, text = draw.text, busy = function() return V.panel ~= nil end, focus = function() end, unfocus = function() end,
        input = { pressed = function(a) return w.keys[a] == true end } }
    V.block_controls = function() end
    V.locker_rows = function() return rows end
    V.locale = require("leonida_dispatch/langues/locale")
    local M: any = { C = C, V = V, log = function(s) w.log = s end, toasts = {}, clock_s = function() return 0 end,
        on_duty = function() return w.on_duty end, show_hud = function() return true end, icon_draws = function() return {} end,
        get_xp = function() return 0 end, vehicle_of = function() end }
    require("leonida_dispatch/affichage/hud")(M)
    require("leonida_dispatch/affichage/ownui")(M)
    require("leonida_dispatch/affichage/screens")(M)
    V.piece_label = function() return "Police" end
    function w.press(key)
        local p = V.panel
        w.keys[key] = true
        local stays = p.update(p, 0.2)
        w.keys[key] = false
        p.draw(p, true)
        return stays
    end
    return w
end

T.test("vestiaire: la croix choisit, A achete une fois, B ferme", function()
    local w = world({ { id = "armour", text = "Gilet", price = 150, info = "i" }, { id = "heal", text = "Soins", price = 75, info = "i" },
        { id = "off", text = "Terminer", closes = true, info = "i" } })
    T.truthy(w.V.open_panel("locker", 1))
    w.press("down")
    T.truthy(w.press("accept"), "un achat garde le vestiaire ouvert")
    T.equal(w.V.locker_pick, 2)
    w.V.locker_pick = nil
    w.press("none")
    T.equal(w.V.locker_pick, nil, "une pression, un achat")
    w.press("down")
    T.equal(w.press("accept"), false, "terminer le service ferme le vestiaire")
    T.equal(w.press("back"), false)
    T.equal(w.V.panel_off, false, w.log)
end)

T.test("vestiaire: une lame inclinee et une icone par ligne", function()
    local w = world({ { id = "armour", text = "Gilet", price = 150, info = "i" }, { id = "inconnu", text = "?", closes = true, info = "i" } })
    w.V.open_panel("locker", 1)
    w.press("none")
    local art = "leonida_dispatch/vestiaire/"
    T.equal({ w.drawn[art .. "panneau.png"], w.drawn[art .. "lame.png"], w.drawn[art .. "shield.png"], w.drawn[art .. "partner.png"] }, { 1, 2, 1, 1 })
    T.equal(w.V.panel_off, false, w.log)
end)

T.test("vestiaire: trop de texte pour leonida_ui, le jeu dessine et rien ne casse", function()
    local w = world({ { id = "armour", text = string.rep("Gilet ", 800), closes = true, info = "i" } })
    vise.events.emit("lp.ui.pong", {})
    w.V.open_panel("locker", 1)
    w.press("none")
    w.V.ui_flush(0.1)
    T.equal(w.drawn["leonida_dispatch/vestiaire/lame.png"], nil)
    w.press("none")
    w.V.ui_flush(0.1)
    T.equal(w.drawn["leonida_dispatch/vestiaire/lame.png"], 1)
end)

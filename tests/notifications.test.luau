-- Le dessin des notifications (affichage/notifications.luau) : tout message s'affiche, sous la limite d'images, avec ses
-- boutons ; sans l'image du HUD, l'ancienne carte prend le relais.
local T = require("vise_test")

local function fixture(no_picture: boolean?)
    local Draw = require("ui_kit_draw")
    local L = require("leonida_dispatch/langues/locale")
    local w: any = { clock = 100, logs = {} }
    Draw.picture = function(path, name) return if no_picture then nil else { key = path, name = name } end
    L.install_kit({ draw = Draw })
    L.select("fr")
    Draw.use("record")
    Draw.set_screen(3840, 2160)
    local C = { CONTROLS = { accept = { "Alt+Y", "D-pad Right" }, decline = { "Alt+N", "LB + D-pad Left" } } }
    local V: any = { UI = { draw = Draw, text = Draw.text }, locale = L, pad = true, display_toast_title = function(t) return t end }
    local toasts = {}
    local M = { C = C, V = V, log = function(t) table.insert(w.logs, t) end, toasts = toasts, clock_s = function() return w.clock end,
        show_hud = function() return true end, icon_draws = function() return {} end }
    require("leonida_dispatch/affichage/hud")(M)
    require("leonida_dispatch/affichage/hud_unit")(M)
    require("leonida_dispatch/affichage/notifications")(M)
    local skin = V.notify_skin
    V.notify_skin = function(...) w.drawn = skin(...); return w.drawn end
    local prompt = V.draw_prompt
    w.prompts = {}
    V.draw_prompt = function(p, x, y, hb, dry) if not dry then w.prompts[p.key] = true end; return prompt(p, x, y, hb, dry) end
    function w.show(title: string, body: string, seconds: number, buttons: any?): any
        table.clear(toasts)
        local t = { title = title, body = body, lines = L.wrap(L.text(body), 58), born = w.clock, prompt = buttons, expires = w.clock + seconds }
        toasts[1] = t
        return t
    end
    function w.frame(radio: boolean?): number
        T.wait(16)
        w.clock += 0.05
        Draw.begin_frame(0.05)
        w.drawn = nil
        if radio then V.draw_radio_toast() else V.draw_toast() end
        return Draw.count()
    end
    return V, w
end

local OFFER = { key = "accept", label = "Accepter", secondary = { key = "decline", label = "Refuser" } }

T.test("notifications: courtes, longues, dans chaque langue, avec leurs boutons", function()
    local V, w = fixture()
    for _, lang in { "fr", "en", "es", "de", "zh-CN", "ru", "uk", "tr" } do
        V.locale.select(lang)
        w.show("PATROUILLE", "Montez d'abord dans une voiture de police.", 4)
        T.truthy(w.frame() > 5)
        T.equal(w.drawn, true, lang)
        w.show("RADIO", "Vous vous eloignez de l'intervention. Revenez, sinon une autre unite la reprend.", 7)
        T.truthy(w.frame() <= 130)
        T.equal(w.drawn, true, lang)
        w.prompts = {}
        w.show("DISPATCH: BRAQUAGE DE BANQUE", "Plusieurs suspects dans la banque, coups de feu entendus. Pres de Lombank, a 0.6 mi.", 20, OFFER)
        T.truthy(w.frame() <= 200)
        T.equal(w.drawn, true, lang)
        T.truthy(w.prompts.accept and w.prompts.decline, "les deux boutons sont dessines")
        T.truthy(w.frame(true) > 5) -- radio ouverte
    end
end)

T.test("notifications: disparait a l'heure, garde sa place en memoire d'une image a l'autre", function()
    local V, w = fixture()
    local t = w.show("PURSUIT", "Le suspect prend la fuite !", 7)
    w.frame()
    local look = t.look
    w.frame()
    T.equal(t.look, look)
    w.clock = t.expires + 0.1
    T.equal(w.frame(), 0)
end)

T.test("notifications: texte interminable ou image absente, l'ancienne carte s'affiche", function()
    local V, w = fixture()
    w.show("RADIO", string.rep("Un texte beaucoup trop long pour une seule lame. ", 10), 9)
    T.truthy(w.frame() > 100)
    T.equal(w.drawn, false)
    V, w = fixture(true)
    w.show("RADIO", "Bien recu.", 9)
    T.truthy(w.frame() > 5)
    T.equal(w.drawn, false)
end)

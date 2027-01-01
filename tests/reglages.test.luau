-- Reglages demandes par les joueurs : touches Sirene et Retour, taille et place du HUD, salaire en fin de service.
local T = require("vise_test")

local function keys(saved: any)
    local V: any, C: any = {}, { CONTROLS = { siren = { "G", "L3 twice" }, ui_back = { "Backspace", "B" } } }
    vise.storage.set("keybinds", saved)
    require("leonida_dispatch/commandes/controls")({ C = C, V = V, now_s = function() return 100 end })
    return V, C
end

-- une touche n'est « appuyee » que pendant un tick du jeu
local read: (() -> boolean)? = nil
local seen = false
vise.on_tick(function() if read ~= nil and read() then seen = true end end)
local function tap(key: string, fn: () -> boolean): boolean
    read, seen = fn, false
    T.press(key)
    T.wait(60)
    T.release(key)
    T.wait(60)
    read = nil
    return seen
end

T.test("touches: la sirene peut aller sur N, et G reste au jeu", function()
    local V, C = keys({ lights = "L" })
    T.equal(tap("G", V.siren_hit), false, "G : le jeu le fait deja, le mod ne doit pas le refaire")
    T.equal(V.set_binding("siren", "N"), true)
    T.equal({ tap("N", V.siren_hit), C.CONTROLS.siren[1] }, { true, "N" })
    T.equal(V.set_binding("lights", "N"), false, "une touche, une action")
    V.reset_bindings()
    T.equal(V.binding_text("siren"), "G")
end)

T.test("touches: Retour se change, Effacer marche toujours", function()
    local V, C = keys(nil)
    T.equal(V.binding_text("back"), "BACKSPACE")
    T.equal(V.set_binding("back", "Ctrl+C"), true)
    T.equal({ V.binding_text("back"), C.CONTROLS.ui_back[1] }, { "C", "C" }, "une seule touche")
    T.equal({ tap("C", V.back_hit), tap("BACKSPACE", V.back_hit), tap("V", V.back_hit) }, { true, true, false })
    -- les menus du kit de VISE
    local bound: any, n = nil, 0
    V.UI = { busy = function() return false end, input = { block_game = function() end, pressed = function() return false end,
        bind = function(action, list, _, name) bound = { action, list, name }; n += 1 end } }
    require("leonida_dispatch/commandes/partage")({ C = C, V = V, log = function() end, now_s = function() return 1 end,
        call = function() return true end })
    V.share_controls()
    V.share_controls()
    T.equal({ bound, n }, { { "back", { "BACK", "C" }, "C" }, 1 })
    V.reset_bindings()
    V.share_controls()
    T.equal(bound, { "back", { "BACK" }, "Backspace" })
end)

T.test("salaire: BuckMe d'abord, le reste dans le portefeuille, rien si le service a coute", function()
    local V: any, room, sums, told = {}, 100, {}, 0
    require("leonida_dispatch/carriere/locker")({ C = {}, V = V, log = function() end, hint = function() told += 1 end,
        valid = function() return true end,
        call = function(name, _, a, b)
            if name == "VISE::_BANK_CREDIT" then
                if room == nil then return false, "absent" end
                sums.bank = math.min(a, room)
                return true, sums.bank
            end
            sums.cash = b
            return true, 5000
        end })
    local function pay(n: number): any
        sums = {}
        V.pay_salary(n)
        return sums
    end
    T.equal(pay(60), { bank = 60 })
    T.equal(pay(250), { bank = 100, cash = 150 })
    room = nil
    T.equal(pay(80), { cash = 80 }, "vieux VISE : portefeuille")
    T.equal({ pay(0), pay(-40), told }, { {}, {}, 3 })
end)

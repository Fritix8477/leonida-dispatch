-- Le vrai script, voiture arretee : chaque ligne du controle fait sa propre action, au clavier comme a la manette.
local T = require("vise_test")

local CAR, DRIVER = 50, 51

local function hex(h: string): string
    return (h:gsub(".", function(c: string): string return string.format("%02x", string.byte(c)) end))
end

local function resume_stop()
    local saved = T.storage_read("leonida_dispatch")
    saved.on_duty_saved, saved.duty_mode, saved.session_ms, saved.callouts_enabled = true, "patrol", 0, false
    saved.work = { stop = { kind = "self", stage = "stopped", veh = hex(T.handle(CAR)), drv = hex(T.handle(DRIVER)),
        record = { name = "Alice Dupont", age = 29, address = "Key Lento", license = "Valid", registration = "Valid",
            insurance = "Valid", priors = {}, plate = "LP123", owner = "Alice Dupont", bac = 0, drugs = false } } }
    T.storage_seed("leonida_dispatch", saved)
    T.equal(T.reload("leonida_dispatch.luau"), 1)
    T.wait(13000) -- l'interface attend dix secondes a l'ecran
end

-- papiers, plaque, alcoolemie, depistage : la radio reste ouverte et garde la ligne choisie
local function checks(press: (string) -> (), open: () -> (), down: string, accept: string)
    local LINES = { "VERIFICATION DU CONDUCTEUR: ", "VERIFICATION DES PLAQUES: ", "ALCOCOLYSEUR: ", "TEST DE DROGUES: " }
    local before = {}
    for i, line in LINES do before[i] = T.log_count(line) end
    open()
    local function did(): { number }
        local n = {}
        for i, line in LINES do n[i] = T.log_count(line) - before[i] end
        return n
    end
    press(accept)
    T.equal(did(), { 1, 0, 0, 0 })
    press(down); press(accept)
    T.equal(did(), { 1, 1, 0, 0 })
    press(down); press(down); press(accept)
    T.equal(did(), { 1, 1, 1, 0 })
    press(down); press(accept)
    T.equal(did(), { 1, 1, 1, 1 })
    press(accept) -- de nouveau la meme ligne
    T.equal(did(), { 1, 1, 1, 2 })
end

T.test("controle: au clavier, l'identite ne remplace pas les autres actions", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.wait(12000)
    resume_stop()
    checks(function(key) T.press(key); T.wait(300) end, function()
        T.hold("ALT"); T.wait(60); T.press("R"); T.wait(300); T.release("ALT"); T.wait(60)
    end, "DOWN", "RETURN")
end)

T.test("controle: a la manette, l'identite ne remplace pas les autres actions", function()
    resume_stop()
    local function pad(key: string) T.pad_press(key); T.wait(300) end
    checks(pad, function() pad("Y") end, "DPAD_DOWN", "A")
end)

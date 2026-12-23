-- Le vrai script, a la manette : les nouvelles pages de la radio s'ouvrent, agissent et le HUD se dessine sans erreur.
local T = require("vise_test")

T.test("radio: detresse, unites, consignes et GPS a la manette", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    local function pad(key: string, n: number?)
        for _ = 1, n or 1 do
            T.pad_press(key)
            T.wait(150)
        end
    end
    T.wait(12000)
    T.press("F6")
    T.wait(300)
    pad("A", 3) -- Service, prendre son service, patrouille
    T.wait(600)
    -- the mod spaces its saves when the disk is slow: wait for this one
    for _ = 1, 40 do
        if T.storage_read("leonida_dispatch").duty_mode ~= nil then break end
        T.wait(250)
    end
    T.equal(T.storage_read("leonida_dispatch").duty_mode, "patrol")
    pad("DPAD_UP") -- derniere ligne : bilan du service
    pad("A")
    T.logged("radio: page figures")
    pad("B")
    pad("DPAD_UP", 2)
    pad("A")
    T.logged("radio: page shift_orders")
    pad("DPAD_DOWN")
    pad("A") -- suivre la deuxieme consigne
    pad("B")
    pad("B")
    pad("DPAD_UP") -- de Service a Renforts
    pad("A")
    T.logged("radio: page support")
    pad("DPAD_UP")
    pad("A") -- agent en detresse
    T.wait(300)
    T.logged("distress: 10-78")
    pad("DPAD_UP")
    pad("A")
    T.logged("radio: page units")
    pad("B")
    pad("B")
    pad("DPAD_DOWN", 2) -- Vehicule
    pad("A")
    pad("DPAD_UP")
    pad("A")
    T.logged("radio: page routes")
    pad("DPAD_DOWN")
    pad("A")
    T.wait(12000)
    T.equal(T.storage_read("leonida_dispatch").shift_orders.sel, 2)
    T.equal(T.log_count("panel: radio open"), 1)
    T.equal(T.log_count("radio action:"), 0)
    T.equal(T.log_count("panel radio failed"), 0)
    T.equal(T.log_count("hud: part"), 0)
end)

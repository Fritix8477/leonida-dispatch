-- Le vrai script, a la manette : service militaire pris depuis la radio, HUD militaire, police indisponible, retour a la police.
local T = require("vise_test")

T.test("militaire: prise et fin de service a la radio, sans melange avec la police", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -6974.585, -6601.077, 3.103)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    local function pad(key: string, n: number?)
        for _ = 1, n or 1 do
            T.pad_press(key)
            T.wait(150)
        end
    end
    -- sur un disque lent, la sauvegarde espace ses ecritures de 5 s
    local function saved_as(want: boolean)
        for _ = 1, 60 do
            if T.storage_read("leonida_dispatch").mil_on_saved == want then break end
            T.wait(1000)
        end
        T.equal(T.storage_read("leonida_dispatch").mil_on_saved, want)
    end
    T.wait(12000)
    T.press("F6")
    T.wait(300)
    pad("DPAD_DOWN", 3) -- de Service, choisi d'avance, a Service militaire (la ligne d'explication comprise)
    pad("A")
    T.logged("radio: page military")
    pad("A") -- prendre le service militaire
    T.wait(4000)
    T.logged("military: on duty")
    saved_as(true)
    pad("A") -- hangar
    T.logged("radio: page mil_craft")
    pad("B")
    T.press("F6") -- fermer
    T.wait(3000)
    T.equal(T.log_count(": DISPATCH:"), 0)
    T.equal(T.log_count("hud: part"), 0)
    T.equal(T.log_count("plain card from now on"), 0)
    T.equal(T.log_count("military: error"), 0)
    T.press("F6")
    T.wait(300)
    pad("A")
    pad("DPAD_UP") -- derniere ligne : quitter
    pad("A")
    T.wait(4000)
    T.logged("military: off duty")
    saved_as(false)
    T.equal(T.log_count("panel radio failed"), 0)
    T.equal(T.log_count("military: error"), 0)
end)

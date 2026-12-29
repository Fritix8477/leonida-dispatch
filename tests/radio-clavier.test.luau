local T = require("vise_test")

T.test("radio: changer sa touche d'ouverture en jeu sans launcher", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.wait(12000)
    T.press("F6")
    T.wait(300)
    T.press("DOWN")
    T.wait(100)
    T.press("DOWN")
    T.wait(100)
    T.press("RETURN")
    T.wait(100)
    T.press("RETURN")
    T.wait(100)
    T.press("RETURN")
    T.wait(100)
    T.press("F8")
    T.wait(300)
    T.equal(T.storage_read("leonida_dispatch").keybinds.radio, "F8")
    for _ = 1, 3 do
        T.pad_press("B")
        T.wait(150)
    end
    T.press("F8")
    T.wait(350)
    T.truthy(T.log_count("panel: radio open") >= 2)
    T.equal(T.log_count("panel radio failed"), 0)
end)

T.test("radio: ses boutons de manette se changent aussi, et restent apres un rechargement", function()
    local function chord(button: string): number -- ouvertures de la radio, refermee ensuite
        local before = T.log_count("panel: radio open")
        T.pad_hold("LB")
        T.wait(60)
        T.pad_press(button)
        T.wait(400)
        local opened = T.log_count("panel: radio open") - before
        if opened > 0 then
            T.pad_press(button)
            T.wait(400)
        end
        T.pad_release("LB")
        T.wait(60)
        return opened
    end
    T.press("F8") -- refermer celle du test precedent
    T.wait(400)
    T.equal({ chord("DPAD_DOWN"), chord("R3") }, { 1, 0 })
    T.wait(3000)
    local saved = T.storage_read("leonida_dispatch")
    saved.radio_pad = "r3" -- ecrit aussi par le launcher
    T.storage_seed("leonida_dispatch", saved)
    T.reload("leonida_dispatch.luau")
    T.wait(12000)
    T.equal({ chord("DPAD_DOWN"), chord("R3") }, { 0, 1 })
end)

T.test("radio: choisir ses boutons de manette dans les parametres", function()
    local C: any = { CONTROLS = { radio = { "F6", "?" }, duty = { "", "?" }, backup = { "", "?" }, hud = { "", "?" }, stop = { "", "LB + D-pad Up" } } }
    local V: any = {}
    require("leonida_dispatch/commandes/controls")({ C = C, V = V, now_s = function() return 0 end })
    T.equal(V.set_radio_pad("view"), "Commandes enregistrees.")
    T.equal({ C.CONTROLS.radio[2], C.CONTROLS.duty[2], C.CONTROLS.stop[2] }, { "LB + View", "LB + View", "LB + D-pad Up" })
    V.set_radio_pad("inconnu") -- un reglage plus recent : on garde l'ancien
    T.equal(V.radio_pad.id, "view")
end)

-- Prendre son service dans un autre commissariat que Key Lento, sur le vrai script.
local T = require("vise_test")

T.test("commissariats: Vice City propose la prise de service", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -1258, -1411, 5.8)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.fake("MAP::BLIP_ADD_FOR_COORDS", "i32", 77)
    T.fake("MAP::DOES_BLIP_EXIST", "b", true)
    T.wait(12000)
    T.press("F6")
    T.wait(300)
    T.press("RETURN")
    T.wait(150)
    T.press("RETURN")
    T.wait(150)
    T.press("RETURN")
    T.wait(12000) -- ecritures espacees si le disque est lent
    T.equal(T.storage_read("leonida_dispatch").duty_mode, "patrol")
end)

-- reperes poses depuis le debut a moins de 5 m de ce point
local function markers(x: number, y: number): number
    local n = 0
    for _, c in T.calls("MAP::BLIP_ADD_FOR_COORDS", "u32,v3") do
        local px, py = c[2], c[3]
        if type(px) == "table" then px, py = px.x or px[1], px.y or px[2] end
        if math.abs(px - x) < 5 and math.abs(py - y) < 5 then n += 1 end
    end
    return n
end

T.test("commissariats: les reperes viennent pres du poste et de son garage seulement", function()
    T.truthy(markers(-1258, -1412) > 0, "poste de Vice City")
    T.truthy(markers(-1276, -1424) > 0, "garage de Vice City")
    T.equal({ markers(-2770, -6238), markers(-2744, -6240), markers(1366, 2571), markers(-7016, 199) }, { 0, 0, 0, 0 })
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 1366, 2571, 2.8)
    T.wait(2500)
    T.truthy(markers(1366, 2571) > 0, "poste de Vice Beach")
    T.truthy(markers(1361, 2561) > 0, "garage de Vice Beach")
    T.truthy(T.call_count("MAP::REMOVE_BLIP") >= 2, "ceux de Vice City partent")
end)

T.test("commissariats: ouvrir la carte les montre tous, puis ils repartent", function()
    for _ = 1, 2 do -- fermer la radio ; les compteurs du simulateur s'arretent a 64 appels
        T.press("ESCAPE")
        T.wait(500)
    end
    local made = T.call_count("MAP::BLIP_ADD_FOR_COORDS")
    T.press("ESCAPE")
    T.wait(50)
    for _, p in { { -2770, -6238 }, { -2744, -6240 }, { -7016, 199 }, { -1258, -1412 } } do
        T.truthy(markers(p[1], p[2]) > 0, "repere " .. p[1])
    end
    T.truthy(T.call_count("MAP::BLIP_ADD_FOR_COORDS") - made >= 20, "poses a cet appui")
    local before = T.call_count("MAP::REMOVE_BLIP")
    T.wait(3500)
    T.truthy(T.call_count("MAP::REMOVE_BLIP") - before >= 20, "les lointains repartent")
    made = T.call_count("MAP::BLIP_ADD_FOR_COORDS")
    T.pad_press("START") -- la manette aussi
    T.wait(50)
    T.truthy(T.call_count("MAP::BLIP_ADD_FOR_COORDS") - made >= 20, "Start")
end)

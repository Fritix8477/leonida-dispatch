local T = require("vise_test")

T.test("localization: four languages, dynamic values, Chinese glyphs and persistence", function()
    local L = require("leonida_patrol_locale")
    T.truthy(L.select("en"))
    T.equal(L.text("Vehicule vole"), "Stolen vehicle")
    T.equal(L.text("PRISE DE SERVICE"), "GO ON DUTY")
    local plate = L.text("Plaque ABC123 au nom de Alice Nolan. Immatriculation : Valid. Assurance : Valid.")
    T.truthy(string.find(plate, "ABC123", 1, true) ~= nil)
    T.truthy(string.find(plate, "Alice Nolan", 1, true) ~= nil)
    T.truthy(string.find(plate, "Plaque", 1, true) == nil)
    T.truthy(L.select("es"))
    T.equal(L.text("Vehicule vole"), "Vehículo robado")
    T.equal(L.text("Accepter un appel"), "Aceptar un aviso")
    T.truthy(L.select("zh-CN"))
    T.equal(L.text("Vehicule vole"), "被盗车辆")
    T.equal(L.text("Accepter un appel"), "接受警情")
    local lines = L.wrap("警务指挥中心与任务", 6)
    T.equal(#lines, 3)
    T.equal(table.concat(lines), "警务指挥中心与任务")
    local glyphs = require("leonida_patrol_locale_glyphs").glyphs
    for _, ch in L.characters(L.text("Vehicule vole")) do T.truthy(glyphs[ch[2]] ~= nil) end
    T.equal(L.text("Nolan 123"), "Nolan 123")
    T.truthy(L.select("fr"))
    T.equal(L.text("Vehicule vole"), "Véhicule volé")
    T.equal(vise.storage.get("language"), "fr")
    T.equal(L.select("unknown"), false)
    T.equal(L.current(), "fr")
end)

T.test("localization: radio selects Spanish and keeps controller navigation", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    local function pad(key)
        T.pad_press(key)
        T.wait(150)
    end
    T.wait(12000)
    T.press("F6")
    T.wait(300)
    pad("DPAD_DOWN")
    pad("DPAD_DOWN") -- settings
    pad("A")
    pad("DPAD_DOWN") -- languages
    pad("A")
    pad("DPAD_DOWN")
    pad("DPAD_DOWN") -- Spanish
    pad("A")
    T.wait(1500)
    T.equal(T.storage_read("leonida_patrol").language, "es")
    pad("B")
    pad("B")
    pad("DPAD_UP")
    pad("DPAD_UP") -- service
    pad("A")
    pad("A")
    pad("A")
    T.wait(400)
    T.equal(T.storage_read("leonida_patrol").duty_mode, "patrol")
    T.equal(T.log_count("panel radio failed"), 0)
end)

T.test("localization: Chinese glyphs draw through the mod atlas with correct UV coordinates", function()
    local L = require("leonida_patrol_locale")
    local font = require("leonida_patrol_locale_font")(L)
    local drawn = 0
    local draw = {
        backend = function() return "record" end,
        picture = function(path) T.truthy(string.find(path, "atlas_", 1, true) ~= nil); return {} end,
        image = function(_, _, _, w, h, _, uv)
            T.truthy(w > 0 and h > 0)
            T.truthy(uv[1] >= 0 and uv[2] >= 0 and uv[3] <= 1 and uv[4] <= 1)
            drawn += 1
        end,
    }
    local width, height = font.draw(draw, "警务指挥中心", 20, 20, { size = 24 })
    T.truthy(width > 0 and height > 0)
    T.equal(drawn, 6)
    T.equal(font.measure("警务指挥中心", 24, 0), width)
end)

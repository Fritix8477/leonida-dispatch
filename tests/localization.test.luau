local T = require("vise_test")

T.test("localization: every language, dynamic values, glyphs and persistence", function()
    local L = require("leonida_dispatch/langues/locale")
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
    T.truthy(L.select("de"))
    T.equal(L.text("Vehicule vole"), "Gestohlenes Fahrzeug")
    T.equal(L.text("Accepter un appel"), "Einsatz annehmen")
    T.truthy(L.select("zh-CN"))
    T.equal(L.text("Vehicule vole"), "被盗车辆")
    T.equal(L.text("Accepter un appel"), "接受警情")
    local lines = L.wrap("警务指挥中心与任务", 6)
    T.equal(#lines, 3)
    T.equal(table.concat(lines), "警务指挥中心与任务")
    local glyphs = require("leonida_dispatch/langues/locale_glyphs").glyphs
    for _, ch in L.characters(L.text("Vehicule vole")) do T.truthy(glyphs[ch[2]] ~= nil) end
    T.equal(L.text("Nolan 123"), "Nolan 123")
    T.equal(L.needs_images(), true)
    for id, wanted in { ru = "Принять вызов", uk = "Прийняти виклик", tr = "Bir çağrı kabul et" } do
        T.truthy(L.select(id))
        T.equal(L.needs_images(), true)
        local text = L.text("Accepter un appel")
        T.equal(text, wanted)
        for _, ch in L.characters(text .. L.text("PRISE DE SERVICE")) do T.truthy(glyphs[ch[2]] ~= nil, id) end
    end
    T.truthy(L.select("fr"))
    T.equal(L.needs_images(), false)
    T.equal(L.text("Vehicule vole"), "Véhicule volé")
    -- what people say comes in quotes: it stayed English until FR.3.51
    T.equal(L.text('"Stay back! I mean it!"'), '"Reculez ! Je suis sérieux !"')
    T.equal(vise.storage.get("language"), "fr")
    T.equal(L.select("unknown"), false)
    T.equal(L.current(), "fr")
end)

T.test("localization: everything said in a call is translated", function()
    local L = require("leonida_dispatch/langues/locale")
    local quiet = setmetatable({}, { __index = function() return function() end end }) :: any
    local kinds, C = {}, { CALLOUTS = {}, SWAT_CALLOUTS = {} }
    quiet.add_incident = function(k) table.insert(kinds, k) end
    quiet.run = function(_, f, ...) f(...); return true end
    require("leonida_dispatch/rue/incidents")(setmetatable({ C = C, V = quiet }, { __index = function() return function() end end }) :: any)
    T.truthy(#kinds > 20, #kinds .. " calls")
    T.truthy(L.select("fr"))
    local left = {}
    local function look(text)
        for _, s in if type(text) == "table" then text else { text } do
            if string.find(s, "^@") == nil and L.text('"' .. s .. '"') == '"' .. s .. '"' then table.insert(left, s) end
        end
    end
    for _, k in kinds do
        look({ k.incident.goal, k.incident.win, k.incident.saved, k.incident.evidence })
        for _, t in k.incident.turns or {} do look(t.text) end
        for _, d in k.incident.cast do
            look(d.ask); look(d.lines); look(d.lies); look(d.clue)
            for _, t in d.topics or {} do look(t.label); look(t.says); look(t.no); look(t.lie) end
        end
    end
    T.equal(table.concat(left, " | "), "")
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
    pad("DPAD_DOWN")
    pad("DPAD_DOWN") -- languages
    pad("A")
    pad("DPAD_DOWN")
    pad("DPAD_DOWN") -- Spanish
    pad("A")
    T.wait(1500)
    T.equal(T.storage_read("leonida_dispatch").language, "es")
    pad("B")
    pad("DPAD_DOWN")
    pad("DPAD_DOWN")
    pad("DPAD_DOWN") -- voice language
    pad("A")
    pad("DPAD_DOWN")
    pad("DPAD_DOWN") -- "same as the texts", French, English
    pad("A")
    T.wait(12000)
    T.equal(T.storage_read("leonida_dispatch").voice_language, "en")
    T.equal(T.storage_read("leonida_dispatch").language, "es")
    pad("B")
    pad("B")
    pad("DPAD_UP")
    pad("DPAD_UP") -- service
    pad("A")
    pad("A")
    pad("A")
    T.wait(400)
    T.equal(T.storage_read("leonida_dispatch").duty_mode, "patrol")
    T.equal(T.log_count("panel radio failed"), 0)
end)

T.test("localization: Chinese glyphs draw through the mod atlas with correct UV coordinates", function()
    local L = require("leonida_dispatch/langues/locale")
    local font = require("leonida_dispatch/langues/locale_font")(L)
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

T.test("localization: messages that used to stay in English or had the wrong meaning", function()
    local L = require("leonida_dispatch/langues/locale")
    T.truthy(L.select("fr"))
    T.equal(L.text("Subject has an active warrant (parole violation). Use caution."),
        "Mandat d'arrêt actif (parole violation). Soyez prudent.")
    T.equal(L.text("No warrants, but the license is suspended."), "Aucun mandat. Statut du permis : Suspendu.")
    T.equal(L.text("TOW EN ROUTE"), "DÉPANNEUSE EN ROUTE")
    T.equal(L.text("Marco Boone renfloue et court ! Poursuivez-les a pied."),
        "Marco Boone abandonne la voiture et s'enfuit ! Poursuivez-le à pied.")
    T.equal(L.text("Repondez a Ocean Beach, 1.2 km loin. Marque en jaune sur votre carte."),
        "Rendez-vous à Ocean Beach, à 1.2 km. L'endroit est marqué en jaune sur votre carte.")
    T.truthy(L.select("en"))
    T.equal(L.text("Repondez a Ocean Beach, 1.2 km loin. Marque en jaune sur votre carte."),
        "Head to Ocean Beach, 1.2 km away. It is marked in yellow on your map.")
    T.truthy(L.select("fr"))
end)

T.test("localization: texts that stayed in French in every other language", function()
    local L = require("leonida_dispatch/langues/locale")
    T.truthy(L.select("de"))
    -- pieces joined by the interface are translated one by one
    T.equal(L.text("CITOYEN  ·  VEHICULE"), L.text("CITOYEN") .. "  ·  " .. L.text("VEHICULE"))
    T.truthy(L.text("VEHICULE") ~= "VEHICULE")
    -- a partner's line keeps the name and translates the words
    local line = L.text("Alice Nolan : Non, officier.")
    T.truthy(string.find(line, "Alice Nolan", 1, true) ~= nil)
    T.truthy(string.find(line, "Non, officier", 1, true) == nil)
    for _, source in { "le nord-ouest", "l'est", "Hors garage", "Aviateur", "opioids" } do
        T.truthy(L.text(source) ~= source, source)
    end
    L.select("fr")
end)

T.test("localization: a message made of several texts is translated whole", function()
    local L = require("leonida_dispatch/langues/locale")
    for _, item in L.languages do
        if item.id ~= "fr" then
            T.truthy(L.select(item.id))
            local text = L.text("-50 XP · -$50 : arrestation injustifiee, Alice Nolan n'avait rien fait pour le justifier")
            T.truthy(string.find(text, "Alice Nolan", 1, true) ~= nil, item.id)
            T.truthy(string.find(text, "50", 1, true) ~= nil, item.id)
            T.truthy(string.find(text, "injustifi", 1, true) == nil or item.id == "es", item.id)
            T.truthy(string.find(text, "n'avait", 1, true) == nil, item.id)
        end
    end
    L.select("fr")
end)

T.test("localization: the list of citations is translated with its prices", function()
    local L = require("leonida_dispatch/langues/locale")
    T.truthy(L.select("en"))
    T.equal(L.text("Exces de vitesse ($180)"), "Speeding ($180)")
    T.equal(L.text("Conduite desordonnee ($300)"), "Disorderly conduct ($300)")
    for _, item in L.languages do
        T.truthy(L.select(item.id))
        for _, row in { "Passer un feu rouge", "Permis de conduire expire", "Conteneur ouvert", "Flaner" } do
            T.equal(L.text(row .. " ($120)"), L.text(row) .. " ($120)")
            T.truthy(L.text(row) ~= row or item.id == "fr", item.id .. ": " .. row)
        end
    end
    L.select("fr")
end)

T.test("localization: every language has the same messages and keeps names and numbers", function()
    local L = require("leonida_dispatch/langues/locale")
    local count = {}
    for _, item in L.languages do
        local n = 0
        for _ in item.load().exact do n += 1 end
        count[item.id] = n
        T.truthy(L.select(item.id))
        local text = L.text("Plaque KZT B42 transmise au central.")
        T.truthy(string.find(text, "KZT B42", 1, true) ~= nil, item.id)
    end
    T.truthy(count.de ~= nil)
    for id, n in count do T.equal(n, count.fr, id) end
    L.select("fr")
end)

-- Les services du central (radio/central.luau) : plaques, avis de recherche, consignes, detresse, GPS.
local T = require("vise_test")

local function fixture()
    local C = { STYLE_NORMAL = 1, COLOR_RED = 1, BACKUP_TASKS = { "assist", "swat", "chase" } }
    local w: any = { duty = true, clock = 1000, hints = {}, xp = 0, notes = {}, blips = {}, freed = {}, units = {}, says = {},
        gone = {}, where = { me = { 0, 0, 0 }, near = { 0, 30, 0 }, far = { 0, 200, 0 } } }
    local V: any = { radar = { tgt = nil }, backups = {}, tick_me = "me", duty_mode = "patrol", rep = 50, voice_enabled = false,
        shift = { secs = 600, xp = 120, pay = 80, arrests = 1, citations = 2, warnings = 0, pursuits = 0, cases_ok = 1, mistakes = 0 } }
    local next_blip = 0
    local function blip()
        next_blip += 1
        w.blips[next_blip] = true
        return next_blip
    end
    function V.note(event) table.insert(w.notes, event) end
    function V.plate_of(h) return if h == "far" then "KZT B42" else "ABC D12" end
    function V.plate_text(r) return "Plaque " .. r.plate end
    function V.say(ids) table.insert(w.says, ids) end
    function V.voice_pick(id) return id .. "_1" end
    function V.area_of() return "vice_city" end
    function V.is_cycle() return false end
    function V.is_police_car() return false end
    function V.keep_driver() end
    function V.end_event() end
    function V.ai() return true end
    function V.set_route(x, y) V.route = { x = x, y = y } end
    function V.clear_route() V.route = nil end
    function V.fmt_dist(m) return tostring(math.floor(m)) .. " M" end
    function V.place_dist(_, p) return math.sqrt(p.x * p.x + p.y * p.y) end
    function V.job_on() return false end -- aucune scene rejointe
    function V.unit_refusal() return nil end
    function V.request_backup(_, task) table.insert(w.units, task) end
    function V.release_backup(_, _, b) V.backups[b.task] = nil end
    function V.clear_air_support() V.air_support = nil end
    T.fake("ENTITY::GET_ENTITY_HEALTH", "i32", 200)
    T.fake("ENTITY::GET_ENTITY_MAX_HEALTH", "i32", 200)
    local M = { C = C, V = V, log = function() end, hint = function(_, text) table.insert(w.hints, text) end,
        call = function(name)
            if name == "ENTITY::GET_ENTITY_HEALTH" then return true, w.hp or 200 end
            if name == "ENTITY::GET_ENTITY_MAX_HEALTH" then return true, 200 end
            if name == "ENTITY::GET_ENTITY_MODEL" then return true, "0x01A1AE9AB2380F78" end
            return true
        end,
        valid = function(h) return w.where[h] ~= nil or (h ~= nil and string.sub(h, 1, 4) == "drv_" and not w.gone[h]) end,
        pos = function(h) local p = w.where[h]; if p then return p[1], p[2], p[3] end return nil end,
        is_dead = function() return false end, rand = function() return w.rand or 0.5 end, rand_int = function(a) return a end,
        pick = function(t) return t[1] end, driver_of = function(h) return "drv_" .. h end,
        vehicle_of = function() return if w.on_foot then nil else "mine" end,
        dist_between = function(a, b)
            local p, q = w.where[a], w.where[b]
            return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2)
        end,
        nearby_vehicles = function() return { "near", "far" } end, is_cop_quiet = function() return false end,
        add_xp = function(n) w.xp += n end, free = function(car) table.insert(w.freed, car) end,
        follow_blip = blip, move_blip = function() end, point_blip = blip,
        remove_blip = function(id) if id ~= nil then w.blips[id] = nil end end,
        clock = function() return w.clock end, on_duty = function() return w.duty end, stop = function() return w.stop end,
        offer = function() return nil end, stations = function() return { { x = 900, y = 0, z = 1 }, { x = 100, y = 0, z = 1 } } end,
        station_name = function(s) return "Poste " .. s.x end }
    V.record_for = function(car, kind)
        return { stolen = kind.stolen == true, warrant = false, registration = "Valid", insurance = "Valid", plate = V.plate_of(car) }
    end
    require("leonida_dispatch/radio/central")(M)
    return V, w, C
end

local function row(label, id, description, enabled, value, badge)
    return { label = label, id = id, description = description, enabled = enabled ~= false, value = value, badge = badge }
end

local function count(t: any): number
    local n = 0
    for _ in t do n += 1 end
    return n
end

T.test("plaques: la fiche demandee par radio est celle du controle qui suit", function()
    local V, w = fixture()
    local _, note = V.central_action("plate_check", nil, "me")
    T.equal(note, "Placez-vous derriere un vehicule.")
    V.radar.tgt = { h = "near", plate = "ABC D12" }
    w.rand = 0.01 -- fichier : vehicule vole
    V.central_action("plate_check", nil, "me")
    V.update_central("me", 5)
    T.equal(count(w.blips), 1, "le vehicule signale est marque")
    local self_stop = { id = "self", title = "Controle routier", flee = 0.1 }
    local kind = V.known_kind(self_stop, "near")
    T.equal(kind.title, "Vehicule vole")
    T.equal(kind.id, "self", "la reprise apres rechargement retrouve le type")
    T.equal(self_stop.flee, 0.1, "le type d'origine reste intact")
    local rec = V.known_record(kind, "near")
    T.equal(rec.stolen, true)
    T.equal(rec.plate, "ABC D12")
    T.equal(V.known_record({ id = "stolen" }, "near"), nil, "un appel du central garde sa propre fiche")
    T.equal(V.known_record(self_stop, "far"), nil)
    w.stop = { vehicle = "near" }
    V.update_central("me", 0.1)
    T.equal(count(w.blips), 0, "le controle a son propre repere")
    local pages = V.central_rows("plates", { duty = true }, row)
    T.equal(#pages, 2)
    T.equal(pages[2].badge, "VOLE")
end)

T.test("avis de recherche: reperage, controle, abandon et fin de service nettoient tout", function()
    local V, w = fixture()
    V.central_action("bolo", nil, "me")
    T.truthy(V.bolo ~= nil)
    T.equal(V.bolo.car, "far", "jamais la voiture juste devant le joueur")
    T.truthy(V.route ~= nil)
    T.equal(count(w.blips), 1)
    V.update_central("me", 0.1)
    T.equal(V.bolo.found, false)
    w.where.far = { 0, 15, 0 }
    V.update_central("me", 0.1)
    T.equal(V.bolo.found, true)
    T.equal(V.route, nil)
    T.equal(count(w.blips), 1)
    T.equal(V.known_kind({ id = "self", title = "x" }, "far").title, "Vehicule vole")
    w.stop = { vehicle = "far" }
    V.update_central("me", 0.1)
    T.equal(V.bolo, nil)
    T.equal(w.xp, 130, "60 de prime et 70 pour la consigne correspondante")
    T.equal(count(w.blips), 0)
    T.equal(#w.freed, 0, "le conducteur appartient au controle")
    w.stop, w.where.far = nil, { 0, 200, 0 }
    V.central_action("bolo", nil, "me")
    V.central_action("bolo", nil, "me") -- la meme ligne abandonne
    T.equal(V.bolo, nil)
    T.equal(#w.freed, 1)
    V.central_action("bolo", nil, "me")
    V.central_off()
    T.equal(V.bolo, nil)
    T.equal(#w.freed, 2)
    T.equal(count(w.blips), 0)
    V.duty_mode = "swat"
    V.central_action("bolo", nil, "me")
    T.equal(V.bolo, nil, "le SWAT garde ses missions a haut risque")
end)

T.test("consignes: progression, prime, renouvellement et variantes SWAT", function()
    local V, w = fixture()
    V.note("duty", true)
    T.truthy(V.shift_order() ~= nil)
    local first = V.shift_order().text
    for _ = 1, 4 do
        for _, e in { "ticket", "arrest", "booked", "pursuit", "plate", "bolo" } do
            V.note(e, true)
        end
    end
    T.truthy(w.xp >= 100 + 120, "trois primes et la prime du service")
    local before = w.xp
    V.note("duty", true)
    V.note("ticket", false)
    V.note("arrest", false)
    V.note("release", "bad")
    T.equal(w.xp, before, "une faute ne remplit rien")
    T.equal(V.shift_order().done, 0)
    T.truthy(first ~= nil)
    V.duty_mode = "swat"
    T.equal(V.shift_order().text, "Securiser une fusillade")
    V.note("secured")
    T.equal(w.xp, before + 70)
    T.equal(V.shift_order().text, "Securiser 2 fusillades")
    T.equal(V.shift_order().done, 1)
    w.duty = false
    T.equal(V.shift_order(), nil)
end)

T.test("detresse: renforts adaptes, ambulance si blesse, delai entre deux demandes", function()
    local V, w = fixture()
    V.central_action("distress", nil, "me")
    T.equal(table.concat(w.units, ","), "assist,assist")
    T.equal(V.want_service, nil)
    T.truthy(V.distress_t > 0)
    V.central_action("distress", nil, "me")
    T.equal(#w.units, 2, "pas de deuxieme vague")
    w.clock += 181
    w.hp = 90
    V.shootout = { phase = "fight" }
    V.central_action("distress", nil, "me")
    T.equal(table.concat(w.units, ","), "assist,assist,assist,assist,swat")
    T.equal(V.want_service, "ems")
    w.clock += 181
    V.shootout, w.stop = nil, { stage = "pursuit", vehicle = "near" }
    V.central_action("distress", nil, "me")
    T.equal(V.want_unit, "chase")
    T.equal(V.air_support_want, true)
end)

T.test("unites et GPS: liberer une seule unite, poste le plus proche d'abord", function()
    local V = fixture()
    V.backups.assist = { task = "assist", unit = "2-Adam-12", car = "near" }
    V.backups.swat = { task = "swat", unit = "3-Lincoln-7", car = "far" }
    local list = V.central_rows("units", { duty = true }, row)
    T.equal(#list, 2)
    T.equal(list[1].badge, "30 M")
    V.central_action("unit_release", "assist", "me")
    T.equal(V.backups.assist, nil)
    T.truthy(V.backups.swat ~= nil)
    local routes = V.central_rows("routes", { duty = true }, row)
    T.equal(routes[1].enabled, false)
    T.equal(routes[2].label, "Poste 100")
    V.central_action("route", routes[2].value, "me")
    T.equal(V.route.x, 100)
    V.central_action("route", "clear", "me")
    T.equal(V.route, nil)
    T.equal(V.central_action("unit", "assist", "me"), false, "les autres actions restent au script principal")
end)

T.test("conseil: la premiere ligne de la radio suit la situation", function()
    local V = fixture()
    local function advice(s)
        s.duty, s.prisoners = true, s.prisoners or 0
        local list = {}
        V.central_rows("root", s, row, list)
        return list[1].id, list[1].value
    end
    T.equal(advice({ offer = true }), "accept")
    local id, value = advice({ pursuit = true, busy = true })
    T.equal(id .. value, "unitchase")
    V.unit_refusal = function() return "non" end
    T.equal(advice({ pursuit = true, busy = true }), "air")
    V.air_support = {}
    T.equal(advice({ pursuit = true, busy = true }), "roadblock")
    T.equal(advice({ prisoners = 1 }), "transport")
    T.equal(advice({}), "callout")
    V.radar.tgt = { h = "near", plate = "ABC D12" }
    T.equal(advice({ in_car = true }), "plate_check")
    local off = {}
    V.central_rows("root", { duty = false }, row, off)
    T.equal(#off, 0, "hors service, la radio garde ses lignes habituelles")
end)

T.test("traductions: les phrases du central et du HUD existent dans les quatre langues", function()
    local L = require("leonida_dispatch/langues/locale")
    local dynamic = {
        ["Plaque KZT B42 : vehicule signale vole. Interceptez-le."] = { fr = "Plaque KZT B42 : véhicule signalé volé. Interceptez-le.",
            en = "Plate KZT B42: vehicle reported stolen. Stop it.", es = "Matrícula KZT B42: vehículo robado. Deténgalo." },
        ["Plaque KZT B42 : rien a signaler."] = { fr = "Plaque KZT B42 : rien à signaler.", en = "Plate KZT B42: nothing to report." },
        ["Plaque KZT B42 transmise au central."] = { en = "Plate KZT B42 sent to dispatch." },
        ["Vehicule vole signale : Vapid Dominator, plaque KZT B42."] = { en = "Stolen vehicle reported: Vapid Dominator, plate KZT B42." },
        ["Prime : 40 XP. Validez pour la suivre sur le HUD."] = { en = "Bonus: 40 XP. Confirm to follow it on the HUD." },
        ["2-Adam-12 : validez pour liberer cette unite."] = { en = "2-Adam-12: confirm to release this unit." },
        ["CONSIGNES DE PATROUILLE"] = { en = "PATROL ORDERS", es = "ÓRDENES DE PATRULLA" },
        ["DISPONIBLE"] = { en = "AVAILABLE" }, ["UNITE 1-4"] = { fr = "UNITÉ 1-4" }, ["DETENU A BORD"] = { fr = "DÉTENU À BORD" },
    }
    for _, language in { "fr", "en", "es", "de", "zh-CN", "ru", "uk", "tr" } do
        T.truthy(L.select(language))
        for source, wanted in dynamic do
            local text = L.text(source)
            if wanted[language] ~= nil then
                T.equal(text, wanted[language])
            end
            if L.needs_images() then
                T.truthy(text ~= source, source)
            end
        end
    end
    L.select("fr")
end)

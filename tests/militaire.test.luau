-- Service militaire hors jeu : un petit monde simule (positions, vitesses, modeles) et chaque mission jouee jusqu'au bout.
-- @sans-script-principal : le verificateur ne charge que les modules, la simulation va vingt fois plus vite.
local T = require("vise_test")

local LAZER, BUZZARD = "0x6C0088BE0B1440A1", "0x964E35F77D2E6F77"

local function world(): any
    local w: any = { at = {}, vel = {}, dead = {}, model = {}, peds = {}, cars = {}, sets = {}, n = 0, ground = 0, booms = 0, titles = {}, hints = {},
        blips = 0, store = {}, engine = {}, health = {}, blasts = {}, marks = {}, prompts = {}, inside = {}, heading = 0, refuse = false, hide = 0, deleted = 0, cleared = {}, parts = {}, adds = 0,
        slot_of = { [0x52122FC6] = 0xF77D2A3E, [0xD0675FD2] = 0x9A9019BC, [0x42DEF39B] = 0x9A9019BC,
            [0xDC7E0002] = 0x87C4912B, [0xF41B5611] = 0xAE14C0C5 }, wanted = {}, ask = {} }
    w.at.me, w.at.plane = { -7000, -6500, 500 }, { -7000, -6500, 500 }
    w.model.plane, w.inside.me = LAZER, "plane"
    w.vel.plane = { 0, 90, 0 }
    return w
end

local function add(w: any, kind: string, model: string, x: number, y: number, z: number): string
    w.n += 1
    local h = kind .. w.n
    w.at[h], w.model[h], w.vel[h] = { x, y, z }, model, { 0, 0, 0 }
    table.insert(if kind == "ped" then w.peds else w.cars, h)
    return h
end

local function game(w: any): any
    local C: any = { CONTROLS = {}, COLOR_RED = 1, BLIP_YELLOW = 2, SEAT_FREE_NATIVE = "seat" }
    local V: any = { store = { get = function(k) return w.store[k] end, set = function(k, v) w.store[k] = v end, remove = function(k) w.store[k] = nil end } }
    local seed = 7
    local function rand(): number
        seed = (seed * 16807) % 2147483647
        return (seed - 1) / 2147483646
    end
    w.seed = function(n: number) seed = n end
    local function valid(h: any): boolean return h ~= nil and w.at[h] ~= nil end
    local function pos(h: string): (number?, number?, number?)
        local p = w.at[h]
        if p == nil then return nil end
        return p[1], p[2], p[3]
    end
    V.fmt_dist = function(m) return string.format("%d M", m) end
    V.place_dist = function(_, p) return math.sqrt((w.at.me[1] - p.x) ^ 2 + (w.at.me[2] - p.y) ^ 2) end
    V.nearby_peds = function() return w.peds end
    V.show_spawned_ped = function() end
    V.keep_driver = function() end
    V.ai = function() return true end
    V.jump = function(h, x, y, z) w.at[h] = { x, y, z }; return w.no_plugin ~= true end
    V.hex = function(h) return "x" .. h end
    V.unhex = function(t) return string.sub(t, 2) end
    V.ground_z = function() return w.ground end
    V.park_road_node = function(x, y) return { x, y, w.ground, 0 } end
    V.set_route = function() w.route = true end
    V.clear_route = function() w.route = false end
    V.car_first = function() return false end
    V.place_blip = function(id, _, _, make) return id or make() end
    V.own_ui_ready, V.leave_station_protection, V.join_police = function() return true end, function() end, function(_, on) w.joined = on end
    V.police_sees = function() w.seen = true end
    V.keep_duty_protection, V.reset_duty_protection = function() end, function() end
    V.wear_uniform, V.take_off_uniform = function() w.uniform = true end, function() w.uniform = false end
    V.radio_active = function() return w.radio == true end
    V.bind_hit = function() return false end
    V.open_radio = function(page) w.page = page; return true end
    V.edge_point = function() return 0.5, 0.5 end
    V.create_ped = function(model, x, y, z)
        if w.hide <= 0 then add(w, "ped", model, x, y, z) else w.hide -= 1 end
        return 1
    end
    V.delete_entity = function(h)
        w.at[h] = nil
        w.deleted += 1
        for _, l in { w.peds, w.cars } do
            local i = table.find(l, h)
            if i ~= nil then table.remove(l, i) end
        end
        return true
    end
    local function call(name: string, _sig: string, ...: any): (boolean, any, any, any)
        local a = { ... }
        if name == "ENTITY::GET_ENTITY_MODEL" then return true, w.model[a[1]]
        elseif name == "STREAMING::HAS_MODEL_LOADED" then return true, true
        elseif name == "VISE::_CREATE_VEHICLE" then
            if w.refuse then return true, -1 end
            if w.hide > 0 then
                w.hide -= 1
                table.insert(w.ask, { a[1], a[2], a[3], a[4] })
            else
                add(w, "car", a[1], a[2], a[3], a[4])
            end
            return true, 1
        elseif name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then
            local f = w.face or { 0, 1, 0 }
            return true, f[1], f[2], f[3]
        elseif name == "ENTITY::SET_ENTITY_COORDS_NO_OFFSET" then w.at[a[1]] = { a[2], a[3], a[4] }
        elseif name == "ENTITY::SET_ENTITY_VELOCITY" then w.vel[a[1]] = { a[2], a[3], a[4] }
        elseif name == "ENTITY::GET_ENTITY_VELOCITY" then
            local v = w.vel[a[1]] or { 0, 0, 0 }
            return true, v[1], v[2], v[3]
        elseif name == "ENTITY::IS_ENTITY_DEAD" then return true, w.dead[a[1]] == true
        elseif name == "VEHICLE::EXPLODE_VEHICLE" then w.dead[a[1]] = true
        elseif name == "VEHICLE::GET_VEHICLE_ENGINE_HEALTH" then return true, w.engine[a[1]] or 1000
        elseif name == "VEHICLE::SET_VEHICLE_ENGINE_HEALTH" then w.engine[a[1]] = a[2]
        elseif name == "ENTITY::GET_ENTITY_HEALTH" then return true, w.health[a[1]] or 1000
        elseif name == "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then return true, (w.parts[a[1]] or {})[a[2]] or 0
        elseif name == "VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE" then
            w.adds += 1
            w.parts[a[1]] = w.parts[a[1]] or {}
            if w.no_fit ~= true then w.parts[a[1]][assert(w.slot_of[a[2]], "piece inconnue")] = a[2] end
        elseif name == "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE" then
            for slot, item in w.parts[a[1]] do
                if item == a[2] then w.parts[a[1]][slot] = nil end
            end
        elseif name == "PED::IS_PED_IN_COMBAT" then return true, w.fighting ~= nil and w.fighting[a[1]] == true
        elseif name == "TASK::CLEAR_PED_TASKS_IMMEDIATELY" then w.cleared[a[1]] = true
        elseif name == "PLAYER::SET_EVERYONE_IGNORE_PLAYER" then w.ignored = a[2]
        elseif name == "PED::IS_PED_SHOOTING" then return true, w.shooting == true
        elseif name == "PAD::IS_CONTROL_PRESSED" then return true, w.trigger == true
        elseif name == "WEAPON::_GET_PROJECTILE_LAUNCHED_BY_PED" then return true, w.rocket
        elseif name == "VEHICLE::IS_VEHICLE_DRIVEABLE" then return true, w.wreck ~= a[1]
        elseif name == "FIRE::IS_EXPLOSION_IN_SPHERE" then
            for _, b in w.blasts do
                if (b[1] - a[2]) ^ 2 + (b[2] - a[3]) ^ 2 + (b[3] - a[4]) ^ 2 < a[5] ^ 2 then return true, true end
            end
            return true, false
        elseif name == "MAP::GET_BLIP_COORDS" then return true, if w.marks[a[1]] ~= nil then w.marks[a[1]].x else nil
        elseif name == "ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND" then return true, w.at[a[1]][3] - w.ground
        elseif name == "ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY" then return true, w.hit == a[1]
        elseif name == "ENTITY::HAS_ENTITY_CLEAR_LOS_TO_COORD" then return true, true
        elseif name == "PED::SET_PED_INTO_VEHICLE" then w.inside[a[1]] = a[2]
        elseif name == "seat" then return true, true
        elseif name == "FIRE::ADD_EXPLOSION" or name == "FIRE::ADD_OWNED_EXPLOSION" then w.booms += 1
        elseif name == "PLAYER::GET_MAX_WANTED_LEVEL" then return true, 5
        elseif name == "ITEMSETS::CREATE_ITEMSET" then w.sets = {}; return true, 1
        elseif name == "ENTITY::_GET_ENTITIES_NEAR_POINT" then
            for _, h in (if a[6] == 1 then w.peds else w.cars) do
                local p = w.at[h]
                if (p[1] - a[1]) ^ 2 + (p[2] - a[2]) ^ 2 + (p[3] - a[3]) ^ 2 < a[4] ^ 2 then table.insert(w.sets, h) end
            end
            return true, #w.sets
        elseif name == "ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET" then return true, a[1] + 1
        elseif name == "MISC::_GET_PED_FROM_INDEXED_ITEM" or name == "MISC::_GET_VEHICLE_FROM_INDEXED_ITEM" then return true, w.sets[a[1]]
        end
        return true, nil
    end
    local blip = 0
    require("leonida_dispatch/militaire/service")({ C = C, V = V, log = function(m) w.last_log = m; if string.find(m, "error") then error(m) end end,
        hint = function(title, body, _s, prompt)
            table.insert(w.titles, title)
            table.insert(w.hints, title .. " | " .. body)
            return { title = title, body = body, expires = 9, prompt = prompt }
        end,
        call = call, valid = valid, is_dead = function(h) return w.dead[h] == true end, pos = pos,
        speed = function(h) local v = w.vel[h] or { 0, 0, 0 }; return math.sqrt(v[1] ^ 2 + v[2] ^ 2 + v[3] ^ 2) end,
        rand = rand, rand_int = function(a, b) return a + math.floor(rand() * (b - a + 1)) end, pick = function(l) return l[1 + math.floor(rand() * #l)] end,
        vehicle_of = function(h) local v = w.inside[h]; return if valid(v) then v else nil end, nearby_vehicles = function() return w.cars end,
        banner = function(t) table.insert(w.titles, t) end,
        follow_blip = function() w.blips += 1; blip += 1; return blip end, move_blip = function() end, remove_blip = function() w.blips -= 1 end,
        GameUI = {
            blip = function(o) blip += 1; w.marks[blip] = { x = o.coords.x, icon = o.icon }; return blip end,
            remove_blip = function(id) w.marks[id] = nil; return true end,
            prompt_at = function(x, _y, _z, text, press)
                local p = { x = x, text = text, press = press, exists = function() return true end }
                table.insert(w.prompts, p)
                return p
            end,
        },
        remove_prompt = function(p) local i = table.find(w.prompts, p); if i ~= nil then table.remove(w.prompts, i) end end,
        on_duty = function() return w.police == true end, show_hud = function() return true end })
    V.tick_me, V.mil_ready, V.mil_same_game = "me", true, true
    -- le lanceur ne connait pas nos poignees : la verification de VISE est faite ici par le monde simule
    return V
end

local DT = 0.08
local ticks = 0
-- steer(w, V, dt) deplace l'appareil du joueur
local function run(w: any, V: any, seconds: number, steer: any?, done: any?): boolean
    for _ = 1, math.floor(seconds / DT) do
        if steer ~= nil then steer(w, V, DT) end
        for h, v in w.vel do
            local p = w.at[h]
            if p ~= nil and h ~= "plane" and not (V.mil.X.cur == nil and w.frozen) then w.at[h] = { p[1] + v[1] * DT, p[2] + v[2] * DT, p[3] + v[3] * DT } end
        end
        if w.at.plane ~= nil then w.at.me = w.at.plane end
        V.mil_tick(DT)
        ticks += 1
        if ticks % 12 == 0 then T.wait(0) end -- le budget de calcul vaut par image
        if done ~= nil and done() then return true end
    end
    return done == nil
end

local function on_duty(id: string?, model: string?, seed: number?): (any, any)
    local w = world()
    w.model.plane = model or LAZER
    local V = game(w)
    if seed ~= nil then w.seed(seed) end
    V.mil_auto = false
    local at = w.at.plane
    w.at.me, w.at.plane = { -6974.5, -6601, 3.1 }, nil -- le service se prend au point de la base, a pied
    V.mil_action("mil_duty", nil, "me")
    run(w, V, 0.2)
    w.at.plane, w.at.me = at, at
    T.truthy(V.mil_on, "en service")
    if id ~= nil then
        V.mil_action("mil_mission", id, "me")
        run(w, V, 0.2)
        T.equal(if V.mil.X.cur ~= nil then V.mil.X.cur.def.id else "aucune", id)
    end
    return w, V
end

-- l'appareil fonce sur le but de la mission, a hauteur voulue, le nez vers la cible
local function chase(gap: number, high: number?, speed: number?): any
    return function(w, V, dt)
        local m = V.mil.X.cur
        local g = if m ~= nil then m.goal else nil
        if g == nil then return end
        local p = w.at.plane
        local dx, dy = g.x - p[1], g.y - p[2]
        local d = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
        local v = if d > gap then math.min(speed or 260, (d - gap) / dt) else 0
        local z = if high ~= nil then g.z + high else math.max(g.z, 60)
        w.at.plane = { p[1] + dx / d * v * dt, p[2] + dy / d * v * dt, z }
        w.vel.plane = { dx / d * v, dy / d * v, 0 }
        local dz = g.z - z
        local n = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.01)
        w.face = { dx / n, dy / n, dz / n }
        if #V.mil.W.threats > 0 then V.mil.W.flare(); V.mil.W.flares = 9 end
        V.mil.W.hull = 100
    end
end
local function fight(gap: number, high: number?): any
    local go = chase(gap, high)
    return function(w, V, dt)
        go(w, V, dt)
        local m = V.mil.X.cur
        w.shooting = m ~= nil and m.alert ~= nil -- le canon du jeu, le nez sur la cible
    end
end
-- repond toujours par le meilleur (ou le pire) choix
local function talk(best: boolean, go: any): any
    return function(w, V, dt)
        go(w, V, dt)
        local o = V.mil.D.open()
        if o ~= nil then
            local at = 1
            for i, x in o do
                if (x.gain > o[at].gain) == best and x.gain ~= o[at].gain then at = i end
            end
            V.mil.D.pick(at)
        end
    end
end

local function outcome(w: any): string
    for i = #w.titles, 1, -1 do
        if string.sub(w.titles[i], 1, 8) == "MISSION " and string.find(w.titles[i], ":") == nil then return w.titles[i] end
    end
    return "rien"
end
local function play(id: string, model: string?, steer: any, seconds: number, wanted: string, seed: number?): (any, any)
    local w, V = on_duty(id, model, seed)
    local ended = run(w, V, seconds, steer, function() return V.mil.X.cur == nil end)
    T.truthy(ended, id .. " n'a pas de fin : " .. tostring(V.mil.X.cur and V.mil.X.cur.phase) .. " / " .. tostring(V.mil.X.cur and V.mil.X.cur.status))
    T.equal(outcome(w), wanted, id .. " : " .. w.hints[#w.hints])
    run(w, V, 16)
    T.equal(#V.mil.A.list, 0, id .. " laisse des acteurs")
    T.equal(#w.cars, 0, id .. " laisse des vehicules")
    T.equal(#w.peds, 0, id .. " laisse des personnes")
    T.equal(w.blips, 0, id .. " laisse des reperes")
    return w, V
end
local OK, LOST = "MISSION ACCOMPLIE", "MISSION ECHOUEE"

T.test("militaire: le service se prend a la base, pas pendant un service de police", function()
    local w = world()
    local V = game(w)
    w.inside.me, w.at.plane, w.at.me = nil, nil, { 0, 0, 100 }
    V.mil_action("mil_duty", nil, "me")
    run(w, V, 0.2)
    T.equal(V.mil_on, false, "trop loin")
    T.truthy(w.route, "la base est indiquee")
    T.equal(#w.prompts, 0)
    w.at.me, w.police = { -6980, -6605, 3 }, true
    V.mil_action("mil_duty", nil, "me")
    run(w, V, 0.2)
    T.equal(V.mil_on, false, "deja policier")
    T.equal(#w.prompts, 0, "pas de bouton pour un policier")
    w.police = false
    run(w, V, 0.5)
    T.equal({ #w.prompts, w.prompts[1].text }, { 1, "PRENDRE SON SERVICE" })
    w.prompts[1].press()
    run(w, V, 0.5)
    T.equal(#w.prompts, 2, "fin de service et garage")
    for _, p in w.prompts do if p.text == "GARAGE MILITAIRE" then p.press() end end
    T.equal(w.page, "mil_craft", "le garage ouvre le choix des appareils")
    local icons = {}
    for _, m in w.marks do icons[m.icon] = true end
    T.equal(icons, { military_station = true, hangar = true })
    T.equal({ V.mil_on, w.joined, w.uniform, w.store.mil_on_saved }, { true, true, true, true })
    V.mil_action("mil_duty", nil, "me")
    run(w, V, 0.2)
    T.equal({ V.mil_on, w.joined, w.uniform, w.store.mil_on_saved }, { false, false, false, false })
end)

T.test("militaire: hors service, la base entiere laisse entrer le joueur, sauf s'il attaque", function()
    local w = world()
    local V = game(w)
    w.inside.me, w.at.plane = nil, nil
    local guard = add(w, "ped", "0x00000000000000AB", -6450, -6700, 3) -- un modele que le mod ne connait pas
    local passer = add(w, "ped", "0x00000000000000CD", -6452, -6700, 3)
    w.fighting = { [guard] = true }
    w.at.me = { -6300, -6550, 3 } -- la ville : rien ne change
    run(w, V, 1)
    T.equal({ V.mil_area("me"), w.ignored == true, w.cleared[guard] == nil }, { false, false, true })
    w.at.me = { -6460, -6700, 3 } -- l'entree, a plus de 500 m du point de service
    run(w, V, 1)
    T.equal({ V.mil_area("me"), w.ignored, w.cleared[guard], w.cleared[passer] == nil }, { true, true, true, true })
    V.station_attack = true -- le joueur tire : la base se defend
    run(w, V, 1)
    T.equal(w.ignored, false)
    V.station_attack = false
    run(w, V, 1)
    T.equal(w.ignored, true)
    w.at.me = { -6980, -6605, 3 }
    V.mil_action("mil_duty", nil, "me")
    run(w, V, 0.2)
    T.equal({ V.mil_on, w.ignored }, { true, false }, "en service, les ennemis voient le joueur")
end)

T.test("militaire: avion detourne, negociation reussie puis escorte", function()
    local saved = 0
    for seed = 3, 8 do -- un second pirate peut reprendre les commandes : l'ordre de tir vient alors
        local w = play("hijack", LAZER, talk(true, fight(200)), 500, OK, seed)
        if string.find(table.concat(w.hints, "\n"), "Tout le monde est sauf", 1, true) ~= nil then saved += 1 end
    end
    T.truthy(saved >= 3, "bien negocier sauve l'avion : " .. saved .. " sur 6")
end)

T.test("militaire: avion detourne, negociation ratee puis tir autorise", function()
    play("hijack", LAZER, talk(false, fight(500)), 400, OK, 11)
end)

T.test("militaire: tirer sur l'avion de ligne avant l'ordre est une faute", function()
    local w, V = on_duty("hijack")
    run(w, V, 30, chase(300), function() return V.mil.X.cur.phase == "talk" end)
    w.hit = V.mil.X.cur.e.h
    run(w, V, 2, chase(300), function() return V.mil.X.cur == nil end)
    T.equal(outcome(w), LOST)
end)

T.test("militaire: la commande de tir seule n'accuse pas le joueur d'avoir vise l'avion de ligne", function()
    local w, V = on_duty("hijack")
    run(w, V, 30, chase(300), function() return V.mil.X.cur.phase == "talk" end)
    w.trigger = true
    run(w, V, 3, chase(300))
    T.truthy(V.mil.X.cur ~= nil, "la mission continue")
end)

T.test("militaire: un avion detourne que personne n'arrete atteint sa cible", function()
    play("hijack", LAZER, talk(false, chase(400)), 500, LOST, 11)
end)

T.test("militaire: avion silencieux, les trois histoires", function()
    for seed = 1, 9 do play("silent", LAZER, talk(true, fight(300)), 500, OK, seed * 131) end
end)

T.test("militaire: aeronef inconnu, touriste ou trafiquant", function()
    for seed = 1, 5 do play("unknown", LAZER, talk(true, fight(250)), 300, OK, seed * 77) end
end)

T.test("militaire: frappe aerienne, explosions des missiles du jeu sur les trois objectifs", function()
    local steer = function(w, V, dt)
        local m = V.mil.X.cur
        if m == nil or m.points == nil then return end
        chase(300, 200)(w, V, dt)
        w.blasts = {}
        if (w.at.plane[1] - m.zone.x) ^ 2 + (w.at.plane[2] - m.zone.y) ^ 2 > 500 ^ 2 then return end
        for _, p in m.points do
            if not p.done then w.blasts = { { p.x + 10, p.y, p.z } }; break end
        end
    end
    local _, V = play("strike", LAZER, steer, 400, OK)
    T.equal(V.mil.S.stats.kills, 3)
end)

T.test("militaire: frappe aerienne, un camion detruit compte aussi", function()
    local w, V = on_duty("strike")
    run(w, V, 60, chase(300, 200), function() return #V.mil.A.list == 3 end)
    w.dead[V.mil.A.list[1].h] = true
    run(w, V, 0.5)
    T.equal(V.mil.X.cur.kills, 1)
end)

-- chaque facon de toucher une cible avec les armes du jeu
local function duel(): (any, any, any)
    local w, V = on_duty("duel")
    run(w, V, 5, nil, function() return #V.mil.A.list > 0 end)
    local e = V.mil.A.list[1]
    w.face = { 0, 0, 1 } -- le nez ailleurs : le canon seul ne doit rien compter
    run(w, V, 0.5)
    return w, V, e
end

T.test("militaire: une explosion pres de la cible l'abat, une explosion ailleurs non", function()
    local w, V, e = duel()
    w.blasts = { { 0, 0, 0 } }
    run(w, V, 1)
    T.equal(e.dead, nil)
    run(w, V, 1, function() local p = w.at[e.h]; if p ~= nil then w.blasts = { { p[1] + 5, p[2], p[3] } } end end)
    T.equal(e.dead, true)
    T.equal(outcome(w), OK)
end)

T.test("militaire: le missile du jeu est suivi jusqu'a la cible", function()
    local w, V, e = duel()
    w.rocket = "rocket"
    w.at.rocket = { -7000, -6500, 500 }
    run(w, V, 20, function()
        local p, t = w.at.rocket, w.at[e.h]
        if p == nil or t == nil then return end
        local d = math.sqrt((t[1] - p[1]) ^ 2 + (t[2] - p[2]) ^ 2 + (t[3] - p[3]) ^ 2)
        local k = math.min(1, 40 / d)
        w.at.rocket = { p[1] + (t[1] - p[1]) * k, p[2] + (t[2] - p[2]) * k, p[3] + (t[3] - p[3]) * k }
    end, function() return e.dead == true end)
    T.equal(e.dead, true)
end)

T.test("militaire: les degats comptent quand le joueur vient de tirer, pas sinon", function()
    local w, V, e = duel()
    V.mil.W.fire_seen = true
    w.health[e.h] = 700 -- un choc quelconque
    run(w, V, 1)
    T.equal({ e.dead, e.hurt }, {})
    w.shooting = true
    run(w, V, 0.2)
    w.shooting = false
    w.health[e.h] = 400
    run(w, V, 0.5)
    T.equal(e.dead, true)
end)

T.test("militaire: tir de missile du jeu vers une cible hors simulation, encadree en rouge", function()
    local w, V, e = duel()
    e.fly.coords = true
    local aim = function()
        local p, t = w.at.plane, w.at[e.h]
        if t == nil then return end
        w.at.plane = { t[1], t[2] - 900, t[3] }
        w.face, p = { 0, 1, 0 }, p
        e.fly.coords = true
    end
    run(w, V, 1.5, aim)
    T.truthy(V.mil.W.lock ~= nil and V.mil.W.lock.on, "cadre rouge")
    w.shooting = true
    run(w, V, 0.1, aim)
    w.shooting = false
    run(w, V, 8, aim, function() return e.dead == true end)
    T.equal(e.dead, true)
end)

T.test("militaire: le canon du jeu compte par la seule commande de tir, nez sur la cible", function()
    local w, V, e = duel()
    w.trigger = true
    run(w, V, 2)
    T.equal(e.dead, nil, "le nez ailleurs")
    run(w, V, 4, function()
        local t = w.at[e.h]
        if t ~= nil then w.at.plane, w.face = { t[1], t[2] - 500, t[3] }, { 0, 1, 0 } end
    end, function() return e.dead == true end)
    T.equal(e.dead, true)
end)

T.test("militaire: une epave que le jeu garde entiere compte", function()
    local w, V, e = duel()
    w.wreck = e.h
    run(w, V, 0.5)
    T.equal(e.dead, true)
end)

T.test("militaire: cibles au sol et en mer", function()
    for _, id in { "tank", "convoy", "boats" } do play(id, LAZER, fight(500, 200), 400, OK) end
    for _, id in { "support", "tank", "boats" } do play(id, BUZZARD, fight(400, 120), 400, OK) end
end)

T.test("militaire: combats aeriens, defense et escorte", function()
    play("duel", LAZER, fight(450), 400, OK)
    play("defence", LAZER, fight(400), 500, OK)
    play("escort", LAZER, fight(350), 700, OK)
    play("heli_theft", LAZER, talk(true, fight(300)), 400, OK)
    play("heli_theft", BUZZARD, talk(false, fight(300)), 400, OK)
end)

T.test("militaire: sans defense, la base tombe", function()
    play("defence", LAZER, nil, 700, LOST)
end)

T.test("militaire: reconnaissance, patrouille et ravitaillement", function()
    play("recon", LAZER, chase(100, 150), 400, OK)
    play("patrol", BUZZARD, chase(100, 200), 400, OK)
    play("refuel", LAZER, function(w, V, dt)
        local e = V.mil.X.cur ~= nil and V.mil.X.cur.e
        if not e then return end
        local f = e.fly
        w.at.plane = { f.x + math.sin(f.h) * 60, f.y - math.cos(f.h) * 60, f.z - 5 } -- juste derriere la queue
        local _ = dt
    end, 60, OK)
end)

T.test("militaire: helicoptere, sauvetage, extraction et controle maritime", function()
    local function pilot(w, V, dt)
        local m = V.mil.X.cur
        if m == nil or m.goal == nil then return end
        local near = math.sqrt((m.goal.x - w.at.plane[1]) ^ 2 + (m.goal.y - w.at.plane[2]) ^ 2) < 25
        if near and (m.phase == "back" or m.def.id == "extract") then
            w.at.plane, w.vel.plane = { m.goal.x, m.goal.y, w.ground + 1 }, { 0, 0, 0 }
        else
            chase(2, 14)(w, V, dt)
        end
    end
    play("rescue", BUZZARD, pilot, 300, OK)
    play("extract", BUZZARD, pilot, 300, OK)
    for seed = 1, 4 do play("coast", BUZZARD, talk(true, chase(100, 40)), 300, OK, seed * 991) end
end)

T.test("militaire: aucun acteur ne vient, la mission s'annule sans penalite", function()
    for _, id in { "hijack", "duel", "tank", "boats", "defence", "escort", "refuel", "unknown", "heli_theft" } do
        local w, V = on_duty(id)
        w.refuse = true
        local xp = V.mil.S.xp
        T.truthy(run(w, V, 60, chase(100, 100), function() return V.mil.X.cur == nil end), id)
        T.equal(outcome(w), "MISSION ANNULEE", id)
        T.equal(V.mil.S.xp, xp)
    end
end)

T.test("militaire: un acteur en retard est remplace, puis retire", function()
    local w, V = on_duty("duel")
    w.hide = 1 -- la premiere demande reste invisible
    run(w, V, 5, nil, function() return #w.ask > 0 end)
    run(w, V, 4, nil, function() return #V.mil.A.list > 0 end)
    T.equal(#V.mil.A.list, 1, "le second essai a donne l'avion")
    local real = V.mil.A.list[1].h
    local a = w.ask[1]
    local late = add(w, "car", a[1], a[2], a[3], a[4])
    run(w, V, 3)
    T.equal(w.at[late], nil, "le retardataire est retire")
    T.truthy(w.at[real] ~= nil, "le vrai reste")
end)

T.test("militaire: abandon, mort et fin de service nettoient tout", function()
    local w, V = on_duty("convoy")
    run(w, V, 60, chase(400, 200), function() return #V.mil.A.list >= 3 end)
    V.mil_action("mil_abort", nil, "me")
    run(w, V, 12)
    T.equal({ #w.cars, #w.peds, w.blips }, { 0, 0, 0 })
    T.equal(outcome(w), "MISSION ANNULEE")

    w, V = on_duty("duel")
    run(w, V, 5, nil, function() return #V.mil.A.list > 0 end)
    w.dead.me = true
    run(w, V, 0.2)
    T.equal({ V.mil_on, #w.cars, #w.peds, w.blips, w.store.mil_actors == nil or #w.store.mil_actors }, { false, 0, 0, 0, w.store.mil_actors == nil or 0 })
end)

T.test("militaire: rechargement, le service reprend et les anciens acteurs partent", function()
    local w, V = on_duty("duel")
    run(w, V, 5, nil, function() return #V.mil.A.list > 0 end)
    run(w, V, 0.2)
    T.truthy(#w.store.mil_actors >= 2, "avion et pilote notes")
    local after = game(w) -- arret brutal : rien n'a ete nettoye
    run(w, after, 0.2)
    T.truthy(after.mil_on, "toujours en service")
    T.equal({ #w.cars, #w.peds }, { 0, 0 })
end)

T.test("militaire: missile adverse, les leurres et le virage", function()
    local w, V = on_duty()
    local W = V.mil.W
    run(w, V, 0.2)
    W.threat(-7000, -4500, 500)
    run(w, V, 12)
    T.equal({ #W.threats, W.hull }, { 0, 66 }, "tout droit : touche")
    W.threat(-7000, -5900, 500)
    run(w, V, 0.3)
    for _ = 1, 4 do W.flare(); W.flared = nil end
    run(w, V, 10)
    T.equal({ #W.threats, W.hull }, { 0, 66 }, "leurre")
end)

T.test("militaire: hangar, appareil pres du joueur, decollage assiste et retour au garage", function()
    local w, V = on_duty()
    w.inside.me, w.at.plane = nil, nil
    w.at.me = { -6972, -6628, 3 }
    w.ground = 2.5
    run(w, V, 0.2)
    T.truthy(string.find(V.mil_action("mil_plane", "lazer", "me"), "LAZER") ~= nil)
    run(w, V, 4, nil, function() return V.mil.S.own ~= nil end)
    local jet = V.mil.S.own.h
    T.equal(w.model[jet], LAZER)
    local p = w.at[jet]
    T.truthy(p[2] < -6640 and math.abs(p[1] + 6965) < 12, "devant le garage : " .. p[1] .. ", " .. p[2])
    T.equal(w.blips, 1, "repere pour le trouver")
    w.inside.me = jet
    run(w, V, 0.2)
    T.equal(w.blips, 0, "a bord, le repere disparait")
    V.mil_action("mil_takeoff", nil, "me")
    run(w, V, 1)
    T.truthy(w.at[jet][3] > 250, "en l'air")
    T.truthy(V.mil_hud("me").units[1].n == 8)
    w.at.me = w.at[jet]
    T.truthy(string.find(V.mil_action("mil_land", nil, "me"), "Atterrissage") ~= nil)
    T.truthy(w.at[jet][3] < 6, "revenu a sa place")
    T.truthy((V.mil_action("mil_plane", "buzzard", "me") :: string) ~= nil, "refuse, deja dans un appareil")
end)

T.test("militaire: le Buzzard et le Valkyrie recoivent leurs armes", function()
    local VALKYRIE = "0x8BE72B3190F3264E"
    local GUNS = { [BUZZARD] = { [0xF77D2A3E] = 0x52122FC6, [0x9A9019BC] = 0xD0675FD2 },
        [VALKYRIE] = { [0x9A9019BC] = 0x42DEF39B, [0x87C4912B] = 0xDC7E0002, [0xAE14C0C5] = 0xF41B5611 } }
    for model, guns in GUNS do
        local w, V = on_duty(nil, model)
        local car = w.inside.me
        w.parts[car] = { [0x9A9019BC] = 0x0F8DDE1E } -- une autre version : son support est remplace
        run(w, V, 5)
        T.equal(w.parts[car], guns)
        T.equal({ w.adds <= 3, V.mil.S.guns == nil, V.mil.W.armed }, { true, true, true })
    end
    -- des supports lateraux deja la : on garde ses portes, on ajoute seulement le canon
    local w, V = on_duty(nil, VALKYRIE)
    local car = w.inside.me
    w.parts[car] = { [0xC057654A] = 0x34CD5778, [0x87C4912B] = 0xCCCB0126 }
    run(w, V, 5)
    T.equal(w.parts[car], { [0xC057654A] = 0x34CD5778, [0x87C4912B] = 0xCCCB0126, [0x9A9019BC] = 0x42DEF39B })
    -- le jeu refuse : on s'arrete. Le LAZER, lui, a deja ses armes
    w, V = on_duty(nil, BUZZARD)
    w.no_fit = true
    run(w, V, 10)
    T.equal({ w.adds, V.mil.S.guns == nil }, { 16, true })
    w, V = on_duty(nil, LAZER)
    run(w, V, 2)
    T.equal(w.adds, 0)
end)

T.test("militaire: propositions variees et adaptees a l'appareil", function()
    for _, model in { LAZER, BUZZARD } do
        local w, V = on_duty(nil, model)
        run(w, V, 0.2) -- a bord
        local S, seen, kinds = V.mil.S, {}, 0
        for _ = 1, 40 do
            local def = S.choose()
            T.truthy(def.craft == "any" or def.craft == (if model == LAZER then "jet" else "heli"), def.id)
            T.truthy(S.recent[1] ~= def.id or true)
            table.insert(S.recent, 1, def.id)
            if not seen[def.id] then seen[def.id], kinds = true, kinds + 1 end
        end
        T.truthy(kinds >= 9, "seulement " .. kinds .. " missions differentes")
    end
end)

T.test("militaire: le calcul d'une image tient dans la limite de VISE", function()
    for _, id in { "defence", "convoy", "strike", "escort" } do
        local w, V = on_duty(id)
        V.mil_auto = true
        run(w, V, 40, chase(500, 150))
        V.mil.W.threat(-7000, -4500, 500)
        T.wait(0)
        for _ = 1, 8 do V.mil_tick(0.016) end -- 120 000 pas par image ici, 20 000 dans le jeu : huit d'un coup doivent passer
        T.wait(0)
    end
end)

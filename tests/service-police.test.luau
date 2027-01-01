-- Hors service, la police redevient normale ; Alt+P ouvre bien le choix de service ; rien ne dessine pendant un chargement.
local T = require("vise_test")

T.test("police: hors service, les agents ne sont calmes qu'autour des postes", function()
    local deaf: { [string]: boolean }, cleared = {}, 0
    local V: any = { calm_timer = 0, station_area = false, nearby_peds = function() return { "cop" } end }
    V.ai = function(_, _, _, h, on) deaf[h] = on; return true end
    require("leonida_dispatch/renforts/partner")({ C = {}, V = V, log = function() end, valid = function() return true end,
        is_dead = function() return false end, is_cop_quiet = function() return true end, dist_between = function() return 10 end,
        call = function(name)
            if name == "TASK::CLEAR_PED_TASKS_IMMEDIATELY" then cleared += 1 end
            return true, true -- l'agent se bat contre le joueur
        end })
    for _ = 1, 5 do V.calm_off_duty("me", 1) end -- en ville
    T.equal({ deaf.cop == nil, cleared }, { true, 0 })
    V.station_area = true
    V.calm_off_duty("me", 2)
    T.equal({ deaf.cop, cleared }, { true, 1 })
    V.station_area = false -- le joueur s'eloigne du poste
    V.calm_off_duty("me", 0.1)
    T.equal(deaf.cop, false)
end)

T.test("police: un collegue du mod qui se retourne contre le joueur est arrete et repart sur les suspects", function()
    local fights, deaf, cleared, again = { allie = "me", renfort = "me", conduit = "me", groupe = "me", loyal = "suspect" }, {}, {}, {}
    local V: any = { cop_scan_timer = 0, cops_here = {}, group_ped = "groupe", nearby_peds = function() return { "allie", "renfort", "conduit", "groupe", "loyal" } end,
        scene_friendly = { allie = true, renfort = true, conduit = true, loyal = true },
        native_fights = { { ped = "renfort" }, { ped = "loyal" } },
        backups = { assist = { scene_orders = { renfort = { target = "suspect" }, loyal = { target = "suspect" } } } },
        shootout = { actors = { { ped = "allie", refresh = 99 }, { ped = "loyal", refresh = 99 } } },
        stage_again = function(h) again[h] = true end }
    V.ai = function(_, _, _, h, on) deaf[h] = on; return true end
    require("leonida_dispatch/renforts/partner")({ C = { COP_TALK_M = 4 }, V = V, log = function() end, valid = function() return true end,
        is_dead = function() return false end, is_cop_quiet = function() return true end, dist_between = function() return 20 end,
        vehicle_of = function(h) return if h == "conduit" then "car" else nil end, remove_prompt = function() end,
        officer_spots = function() return {} end, scan_officers = function() return {} end,
        call = function(name, _, h, who)
            if name == "PED::IS_PED_IN_COMBAT" then return true, fights[h] == who end
            if string.find(name, "CLEAR_PED_TASKS") then cleared[h] = string.find(name, "IMMEDIATELY") ~= nil; fights[h] = nil end
            return true, true
        end })
    V.scan_cop_near = function() end
    V.update_partner("me", 0.1) -- reperes
    T.equal(cleared, { allie = true, renfort = true, conduit = false }, "a pied tout de suite, au volant sans le sortir de la voiture")
    T.equal({ deaf.allie, deaf.renfort, deaf.loyal == nil }, { true, true, true })
    T.equal({ V.shootout.actors[1].refresh, V.shootout.actors[2].refresh }, { 0, 99 })
    T.equal({ #V.native_fights, V.native_fights[1].ped }, { 1, "loyal" })
    T.equal({ V.backups.assist.scene_orders.renfort == nil, V.backups.assist.scene_orders.loyal ~= nil }, { true, true })
    T.equal({ again.allie, again.loyal }, { true })
    -- pas besoin d'attendre le prochain tour complet (1,5 s)
    fights.allie, cleared = "me", {}
    V.update_partner("me", 0.3)
    T.equal(cleared, { allie = true })
end)

T.test("police: un personnage quitte en service est de nouveau vu par la police", function()
    local C: any, V: any, blind, gone = {}, {}, {}, { ancien = true }
    require("leonida_dispatch/carriere/uniform")({ C = C, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, on_duty = function() return true end,
        valid = function(h) return not gone[h] end,
        call = function(name, _, h, on)
            if name == "PLAYER::SET_POLICE_IGNORE_PLAYER" then blind[h] = on end
            return true, 5
        end })
    V.keep_duty_protection("jason", 0, true)
    V.keep_duty_protection("ancien", 0, true)
    V.keep_duty_protection("lucia", 0, true)
    T.equal({ blind.jason, blind.lucia }, { true, true })
    V.police_sees("lucia")
    T.equal({ blind.jason, blind.lucia }, { false, false })
    T.equal(blind.ancien, true, "aucun appel sur un personnage disparu")
end)

T.test("police: en service, le profil criminel de l'histoire ne baisse pas ; apres, le jeu compte", function()
    local C: any, V: any, score, who = { VOICE_CHARS = { [7] = "jason", [8] = "lucia" } }, {}, { [7] = -10, [8] = -50 }, 7
    require("leonida_dispatch/carriere/uniform")({ C = C, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, on_duty = function() return true end,
        valid = function() return true end,
        call = function(name, _, a, b)
            if name == "PLAYER::_GET_PLAYER_CHARACTER_HASH" then return true, who end
            if name == "PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_VALUE" then return true, score[a] end
            if name == "PLAYER::_SET_STORY_CHARACTER_TEMPERAMENT_VALUE" then score[a] = b end
            return true
        end })
    local function step(on: boolean, value: number): number
        score[who] = value
        V.keep_profile(on, 1)
        return score[who]
    end
    T.equal(step(false, -20), -20, "hors service, rien n'est touche")
    T.equal({ step(true, -20), step(true, -26), step(true, -15), step(true, -30) }, { -20, -20, -15, -15 })
    who = 8
    T.equal({ step(true, -50), step(true, -55) }, { -50, -50 }, "chacun garde sa note")
    T.equal({ step(false, -58), step(false, -60) }, { -50, -60 }, "derniere verification a la fin du service")
    T.equal({ step(true, -60), step(true, -61) }, { -60, -60 }, "un nouveau service part de la note du moment")
end)

T.test("police: en service, la grille de Hamlet s'ouvre a l'approche et se referme derriere", function()
    local C: any, V: any, x, ratio, sets = {}, {}, -2600, 0, 0
    require("leonida_dispatch/carriere/uniform")({ C = C, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, on_duty = function() return true end,
        valid = function() return true end,
        call = function(name, _, _, value)
            if name == "ENTITY::GET_ENTITY_COORDS" then return true, x, C.GATE.y, 10 end
            if name == "OBJECT::_GET_DOOR_OPEN_RATIO" then return true, ratio end
            if name == "OBJECT::_SET_DOOR_OPEN_RATIO" then ratio, sets = value, sets + 1 end
            return true
        end })
    local function step(at: number, on: boolean): number
        x = C.GATE.x + at
        V.keep_gate("me", on, 1)
        return ratio
    end
    T.equal({ step(60, true), step(10, false) }, { 0, 0 }, "ni de loin, ni hors service")
    T.equal({ step(20, true), step(5, true), step(30, true) }, { 1, 1, 1 })
    T.equal(sets, 1, "une seule fois")
    T.equal(step(40, true), 0)
    T.equal({ step(5, true), step(5, false) }, { 1, 0 }, "la fin du service la referme")
end)

T.test("police: au poste hors service, une attaque rend les etoiles jusqu'au depart de la zone", function()
    local V: any, cap, shoots, punches = {}, 5, false, false
    require("leonida_dispatch/carriere/uniform")({ C = {}, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, on_duty = function() return false end,
        valid = function() return true end,
        call = function(name, _, a)
            if name == "PLAYER::SET_MAX_WANTED_LEVEL" then cap = a end
            if name == "PLAYER::GET_MAX_WANTED_LEVEL" then return true, cap end
            if name == "PED::IS_PED_SHOOTING" then return true, shoots end
            if name == "PED::IS_PED_PERFORMING_MELEE_ACTION" then return true, punches end
            return true, true
        end })
    local function step(near: boolean, on: boolean): number
        V.keep_station_area("me", near, on, 1)
        return cap
    end
    T.equal(step(true, false), 0, "au calme, le poste reste tranquille")
    shoots = true
    T.equal({ step(true, false), V.station_area }, { 5, false })
    shoots = false
    T.equal(step(true, false), 5, "la police repond tant que le joueur reste la")
    T.equal(step(false, false), 5)
    T.equal(step(true, false), 0, "de retour plus tard, le poste est calme")
    punches = true
    T.equal(step(true, false), 5, "un coup compte aussi")
    T.equal(step(true, true), 0, "en service, jamais d'etoiles")
end)

T.test("police: passer devant un poste en etant recherche ne fait pas disparaitre les etoiles", function()
    local V: any, cap, stars, base, ignored = {}, 5, 3, false, false
    V.mil_area = function() return base end
    require("leonida_dispatch/carriere/uniform")({ C = {}, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, on_duty = function() return false end,
        valid = function() return true end,
        call = function(name, a, b, c)
            if name == "PLAYER::SET_MAX_WANTED_LEVEL" then cap = b; stars = math.min(stars, cap) end
            if name == "PLAYER::GET_MAX_WANTED_LEVEL" then return true, cap end
            if name == "PLAYER::GET_PLAYER_WANTED_LEVEL" then return true, stars end
            if name == "PLAYER::CLEAR_PLAYER_WANTED_LEVEL" then stars = 0 end
            if name == "PLAYER::SET_POLICE_IGNORE_PLAYER" then ignored = c end
            return true, false
        end })
    local function step(near: boolean, on: boolean): { any }
        V.keep_station_area("me", near, on, 1)
        return { cap, stars, ignored }
    end
    T.equal(step(true, false), { 5, 3, false }, "la poursuite continue devant le poste")
    T.equal(step(true, false), { 5, 3, false })
    stars = 0
    T.equal(step(false, false), { 5, 0, false })
    T.equal(step(true, false), { 0, 0, true }, "sans etoile, le poste est calme")
    T.equal(step(false, false), { 5, 0, false }, "et la police redevient normale en partant")
    stars = 3
    T.equal(step(true, true), { 0, 0, true }, "en service, jamais d'etoiles")
    T.equal(step(false, false)[1], 0, "la fin de service rend la limite, pas la zone")
    cap, stars, base = 5, 2, true
    T.equal(step(true, false), { 0, 0, true }, "a la base militaire, l'acces reste libre")
end)

T.test("police: une partie fermee en plein service rend la police normale au retour", function()
    local V: any, cap, ignored = {}, 0, true
    require("leonida_dispatch/carriere/uniform")({ C = {}, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, on_duty = function() return false end,
        valid = function() return true end,
        call = function(name, _, a, b)
            if name == "PLAYER::SET_MAX_WANTED_LEVEL" then cap = a end
            if name == "PLAYER::GET_MAX_WANTED_LEVEL" then return true, cap end
            if name == "PLAYER::SET_POLICE_IGNORE_PLAYER" then ignored = b end
            return true, 0
        end })
    V.police_back("me", 4)
    T.equal({ cap, ignored }, { 4, false })
    cap = 2
    V.police_back("me", 5)
    T.equal(cap, 2, "une limite posee par le jeu reste en place")
end)

local function station()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
end

T.test("chargement: l'interface s'arrete sur l'ecran noir, puis revient", function()
    station()
    T.wait(12000)
    T.equal(T.log_count("ui kit starts now"), 1)
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", false)
    T.wait(1000) -- un simple fondu
    T.equal(T.log_count("ui kit paused"), 0)
    T.wait(3000)
    T.equal(T.log_count("ui kit paused"), 1)
    T.press("F6")
    T.wait(300)
    T.equal(T.log_count("panel: radio open"), 0)
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.wait(1500) -- fondu du jeu (hopital, trajet) : la radio repond tout de suite
    T.equal(T.log_count("ui kit starts now"), 2)
    T.press("F6")
    T.wait(300)
    T.equal(T.log_count("panel: radio open"), 1)
    T.press("F6")
    T.wait(1000)
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", false)
    T.wait(10000) -- un vrai chargement
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.wait(5000)
    T.equal(T.log_count("ui kit starts now"), 2)
    T.wait(7000)
    T.equal(T.log_count("ui kit starts now"), 3)
end)

T.test("service: Alt+P, puis AltGr+P, sans ouvrir la pause du jeu", function()
    local function paused(): boolean
        for _, c in T.calls("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b") do
            if (c.args or c)[2] == 0xD82E0BD2 then return true end
        end
        return false
    end
    T.equal(paused(), false)
    T.hold("ALT")
    T.wait(100)
    T.truthy(paused(), "la touche P du jeu est coupee des que Alt est tenu")
    local opened = T.log_count("panel: radio open")
    T.press("P")
    T.wait(300)
    T.release("ALT")
    T.equal(T.log_count("panel: radio open"), opened + 1)
    T.press("RETURN")
    for _ = 1, 48 do
        T.wait(250)
        if T.storage_read("leonida_dispatch").on_duty_saved == true then break end
    end
    T.equal(T.storage_read("leonida_dispatch").on_duty_saved, true)
    T.press("F6") -- la radio reste ouverte apres le choix
    T.wait(300)
    T.hold("CTRL"); T.hold("ALT"); T.hold("RALT") -- AltGr vu par Windows
    T.wait(60)
    T.press("P")
    T.wait(300)
    T.release("CTRL"); T.release("ALT"); T.release("RALT")
    for _ = 1, 48 do
        if T.storage_read("leonida_dispatch").on_duty_saved == false then break end
        T.wait(250)
    end
    T.equal(T.storage_read("leonida_dispatch").on_duty_saved, false)
end)

T.test("police: au poste, le niveau de recherche n'est efface que s'il y en a un", function()
    local V: any, level, cap, n = {}, 0, 5, 0
    require("leonida_dispatch/carriere/uniform")({ C = {}, V = V, log = function() end, hint = function() end,
        vehicle_of = function() end, is_dead = function() return false end, on_duty = function() return true end,
        valid = function() return true end,
        call = function(name, _, a)
            if name == "PLAYER::GET_PLAYER_WANTED_LEVEL" then return true, level end
            if name == "PLAYER::GET_MAX_WANTED_LEVEL" then return true, cap end
            if name == "PLAYER::SET_MAX_WANTED_LEVEL" then cap = a; n += 1 end
            if name == "PLAYER::CLEAR_PLAYER_WANTED_LEVEL" then level = 0; n += 1 end
            if name == "PLAYER::SET_PLAYER_WANTED_LEVEL" then n += 1 end
            return true, true
        end })
    for _ = 1, 50 do V.keep_station_area("me", true, true, 1) end
    T.equal({ cap, n }, { 0, 1 }, "le jeu n'annonce plus en boucle la fin des recherches")
    level = 2
    V.keep_station_area("me", true, true, 1)
    T.equal(level, 0)
end)

T.test("coequipier: il descend avec le joueur et n'est pas laisse derriere", function()
    local cars: any, speeds: any, d, orders, seated = { me = "auto", cop = "auto" }, { auto = 0 }, 5, 0, nil
    local V: any = { ai = function(_, name) if name == "TASK::TASK_LEAVE_ANY_VEHICLE" then orders += 1 end return true end }
    require("leonida_dispatch/renforts/partner")({ C = {}, V = V, log = function() end, valid = function() return true end,
        vehicle_of = function(h) return cars[h] end, dist_between = function() return d end,
        speed = function(h) return speeds[h] end, seat_free = function(_, seat) return seat == 1 end,
        call = function(name, _, _, _, seat)
            if name == "PED::_WARP_PED_OUT_OF_VEHICLE" then cars.cop = nil end
            if name == "PED::SET_PED_INTO_VEHICLE" then seated, cars.cop = seat, "auto" end
        end })
    local p = { ped = "cop", joined = true, waiting = false }
    local function run(s: number) for _ = 1, s * 4 do V.partner_keeps_up("me", p, 0.25) end end
    run(10)
    T.equal(orders, 0, "ensemble en voiture : rien")
    cars.me = nil
    run(2)
    T.equal(orders, 0, "le temps de descendre tout seul")
    run(12)
    T.equal({ orders, cars.cop == nil }, { 2, true }, "deux ordres, puis dehors")
    cars.cop, V.help_target, p.out_n = "auto", function() return "suspect" end, 0
    run(0.5)
    T.equal(orders, 3, "suspect a braquer : il descend tout de suite")
    cars.cop = nil
    cars.me = "auto"
    run(10)
    T.equal(seated, nil, "a l'arret, le plugin s'en occupe")
    speeds.auto, d = 9, 20
    p.waiting = true
    run(4)
    T.equal(seated, nil, "il attend sur ordre")
    p.waiting = false
    run(2)
    T.equal(seated, 1)
end)

-- Leonida Dispatch, service militaire : pilote a la base Mile Zero Air Station.
-- Un service a part, sans lien avec la patrouille et le SWAT : on est policier ou militaire, jamais les deux.
-- Ce module tient le service (prise, fin, protection, tenue), l'appareil, l'ailier, les propositions de mission, la carriere,
-- les touches, la radio et le HUD. Il tourne dans son propre vise.on_tick : une erreur ici ne touche pas la police.
--   catalogue    donnees         acteurs    creation et vol        armement   tirs qui portent, leurres
--   dialogues    negociations    missions   deroulement            affichage  reperes et reponses a l'ecran
return function(M: any)
    local C: any, V: any, call, valid, pos, log, hint = M.C, M.V, M.call, M.valid, M.pos, M.log, M.hint
    local store = V.store
    local K = require("leonida_dispatch/militaire/catalogue")

    C.CONTROLS.mil_flare = { "Alt+B", "RB + D-pad Down" }
    C.CONTROLS.mil_1 = { "1", "D-pad Left" }
    C.CONTROLS.mil_2 = { "2", "D-pad Up" }
    C.CONTROLS.mil_3 = { "3", "D-pad Right" }

    V.mil_on = false
    V.mil_auto = store.get("mil_auto") ~= false
    local S: any = { want = {}, plane = nil, own = nil, pad = nil, offer = nil, next = 30, clock = 0, errors = 0, up = 0, hold = nil,
        xp = tonumber(store.get("mil_xp")) or 0, stats = store.get("mil_stats"), recent = store.get("mil_recent"), radio_hold = store.get("mil_hold") ~= false }
    if type(S.stats) ~= "table" then S.stats = { done = 0, failed = 0, kills = 0 } end
    if type(S.recent) ~= "table" then S.recent = {} end
    local H = { clock = function() return S.clock end }

    -- ---------------------------------------------------------------------------
    -- Assemblage
    -- ---------------------------------------------------------------------------
    local function tell(title: string, text: string, voice: string?)
        hint(title, text)
        if voice ~= nil and V.say ~= nil then V.say({ voice }, true) end
    end
    local shared: any = table.clone(M)
    shared.K, shared.tell, shared.clock = K, tell, H.clock
    shared.RED, shared.YELLOW = C.COLOR_RED, C.BLIP_YELLOW
    local A = require("leonida_dispatch/militaire/acteurs")(shared)
    shared.A = A
    local W = require("leonida_dispatch/militaire/armement")(shared)
    shared.W = W
    local D = require("leonida_dispatch/militaire/dialogues")(shared)
    shared.D = D

    local function height(plane: string, z: number): number
        local ok, up = call("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h,b->f32", plane, false)
        if ok and type(up) == "number" and up == up and up >= 0 and up < 5000 then return up end
        return math.max(0, z)
    end
    shared.height = height
    shared.up = function() return S.up end
    shared.set_route = V.set_route
    shared.clear_route = V.clear_route
    shared.flash = function() S.F.flash = 1 end
    shared.rank_at = function(): number
        local n = 1
        for i, r in K.RANKS do
            if S.xp >= r.xp then n = i end
        end
        return n
    end

    local function repair(plane: string)
        call("VEHICLE::SET_VEHICLE_FIXED", "h->", plane)
        call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", plane, 1000.0)
    end
    shared.rearm = function(plane: string)
        repair(plane)
        if W.craft ~= nil then W.arm(W.craft) end
    end

    local function add_xp(n: number): string
        local before = K.rank(S.xp)
        S.xp = math.max(0, S.xp + n)
        store.set("mil_xp", S.xp)
        local after = K.rank(S.xp)
        if after ~= before and n > 0 then S.promoted = after end
        return string.format("%s%d XP", if n >= 0 then "+" else "", n)
    end

    shared.over = function(def: any, ok: boolean?, text: string, factor: number, kills: number)
        S.stats.kills = (S.stats.kills or 0) + kills
        S.next = M.rand_int(28, 55)
        if ok == nil then
            hint("MISSION ANNULEE", text)
            return
        end
        local gain = if ok then math.floor(def.xp * factor + 0.5) else -math.floor(30 * factor + 0.5)
        local points = add_xp(gain)
        S.stats[if ok then "done" else "failed"] = (S.stats[if ok then "done" else "failed"] or 0) + 1
        store.set("mil_stats", S.stats)
        hint(if ok then "MISSION ACCOMPLIE" else "MISSION ECHOUEE", (if V.locale ~= nil then V.locale.text(text) else text) .. " " .. points, 8)
        if V.say ~= nil then V.say({ if ok then "mil_success" else "mil_failure" }, true) end
    end
    local X = require("leonida_dispatch/militaire/missions")(shared)
    shared.X = X
    shared.show_hud = M.show_hud
    S.F = require("leonida_dispatch/militaire/affichage")(shared)
    V.mil = { S = S, A = A, W = W, D = D, X = X, K = K } -- pour les tests et le journal

    -- ---------------------------------------------------------------------------
    -- La base
    -- ---------------------------------------------------------------------------
    local function base_dist(me: string): number
        local x, y = pos(me)
        if x == nil then return math.huge end
        return math.sqrt((x - K.BASE.x) ^ 2 + (y - K.BASE.y) ^ 2)
    end
    function V.mil_near_base(me: string): boolean
        return base_dist(me) <= K.BASE.r
    end

    -- ---------------------------------------------------------------------------
    -- Les deux points de la base : prise de service et garage. Sur la carte, sur place et avec un bouton, comme la police.
    -- ---------------------------------------------------------------------------
    local DUTY_R = 30 -- rayon de prise de service
    local SAFE_R = 780 -- autour du centre de la base : toute la base, sans la ville de Southwind a l'est (830 m et plus)
    local function point_dist(me: string, p: any): number
        local x, y, z = pos(me)
        if x == nil then return math.huge end
        return math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2)
    end
    function V.mil_at_duty(me: string): boolean
        return point_dist(me, K.DUTY) <= DUTY_R
    end
    function V.mil_area(me: string): boolean -- le script principal y protege le joueur, comme autour d'un commissariat
        return base_dist(me) <= SAFE_R
    end
    local places: { any } = {
        { at = K.DUTY, icon = "military_station", label = "BASE", x = K.DUTY.x, y = K.DUTY.y, z = K.DUTY.z, press = function() S.want.duty = true end,
            text = function(): string? return if V.mil_on then "QUITTER LE SERVICE" elseif M.on_duty() then nil else "PRENDRE SON SERVICE" end },
        { at = K.GARAGE, icon = "hangar", label = "GARAGE", x = K.GARAGE.x, y = K.GARAGE.y, z = K.GARAGE.z, press = function() V.open_radio("mil_craft") end,
            text = function(): string? return if V.mil_on then "GARAGE MILITAIRE" else nil end },
    }
    V.mil_places = places -- markers.luau en dessine les icones
    local places_t, places_check = 0, 0
    local function drop_prompt(p: any)
        if p.prompt ~= nil then M.remove_prompt(p.prompt); p.prompt = nil end
    end
    function V.mil_place_blips(check: boolean?) -- pres du joueur, ou sur la grande carte
        for _, p in places do
            p.blip = V.place_blip(p.blip, p, check == true, function()
                return (M.GameUI.blip({ coords = { x = p.x, y = p.y, z = p.z }, style = C.BLIP_STYLE_WAYPOINT, color = C.COLOR_WHITE, icon = p.icon }))
            end, M.GameUI.remove_blip)
        end
    end
    local function update_places(me: string, dt: number)
        places_t -= dt
        places_check -= dt
        if places_t > 0 then return end
        places_t = 0.25
        local check = places_check <= 0
        if check then places_check = 10 end
        local lang = if V.locale ~= nil then V.locale.current() else nil
        V.mil_place_blips(check)
        for _, p in places do
            local d = point_dist(me, p.at)
            local text = p.text()
            if text == nil or d > 60 or V.car_first(me, d) or V.panel ~= nil or M.vehicle_of(me) ~= nil then
                drop_prompt(p)
            else
                if p.lang ~= lang or p.shown ~= text or (p.prompt ~= nil and not p.prompt:exists()) then drop_prompt(p) end
                if p.prompt == nil then
                    p.lang, p.shown = lang, text
                    p.prompt = M.GameUI.prompt_at(p.x, p.y, p.z, text, function()
                        if V.panel == nil and not V.radio_active() then p.press() end
                    end)
                end
            end
        end
        if V.route ~= nil and point_dist(me, K.DUTY) < 45 and math.abs(V.route.x - K.DUTY.x) + math.abs(V.route.y - K.DUTY.y) < 5 then
            V.clear_route() -- arrive
        end
    end

    -- les gardes de la base tirent sur tout intrus : ceux qui sont pres du pilote restent tranquilles
    -- visitor : hors service, tous ceux qui attaquent le joueur sont calmes, pas seulement les modeles connus
    local calmed: { [string]: boolean } = {}
    local ignored: string? = nil -- le joueur que tout le monde ignore, le temps d'entrer
    local function calm_guards(me: string, visitor: boolean?)
        for _, h in V.nearby_peds(me) do
            local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
            local guard = ok and type(model) == "string" and K.GUARDS[string.upper(model)] == true
            if (guard or visitor) and not A.mine(h) and not M.is_dead(h) then
                local ok_f, fighting = call("PED::IS_PED_IN_COMBAT", "h,h->b", h, me)
                fighting = ok_f and fighting == true
                if (guard or fighting) and not calmed[h] then
                    calmed[h] = true
                    V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, true)
                    if fighting then log("military: a guard stops shooting, model " .. tostring(model)) end
                end
                if fighting then
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
                end
            end
        end
    end
    local function ignore_player(me: string?)
        if ignored == me then return end
        if ignored ~= nil and valid(ignored) then call("PLAYER::SET_EVERYONE_IGNORE_PLAYER", "h,b->", ignored, false) end
        ignored = if me ~= nil and call("PLAYER::SET_EVERYONE_IGNORE_PLAYER", "h,b->", me, true) then me else nil
        log("military: the base lets the player in: " .. tostring(ignored ~= nil))
    end
    local function release_guards()
        ignore_player(nil)
        for h in calmed do
            if valid(h) then V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, false) end
        end
        calmed = {}
    end

    -- ---------------------------------------------------------------------------
    -- Prise et fin de service
    -- ---------------------------------------------------------------------------
    local function begin(me: string, resumed: boolean?)
        V.leave_station_protection(me) -- rend d'abord la vraie limite d'etoiles, pour noter la bonne
        local ok, cap = call("PLAYER::GET_MAX_WANTED_LEVEL", "->i32")
        if store.get("mil_cap") == nil then
            store.set("mil_cap", if ok and type(cap) == "number" and cap > 0 then cap else 5)
        end
        ignore_player(nil) -- en service, les ennemis doivent reagir
        V.mil_on = true
        store.set("mil_on_saved", true)
        V.join_police(me, true)
        V.keep_duty_protection(me, 0, true)
        S.next = M.rand_int(20, 35)
        S.offer, S.fails = nil, 0
        V.uniform_tries = 0
        V.wear_uniform(me)
        log("military: on duty" .. (if resumed then " again after the reload" else ""))
        if resumed then return end
        local rank = K.rank(S.xp)
        M.banner("SERVICE MILITAIRE", rank .. ", bienvenue a Mile Zero. Choisissez votre appareil a la radio.", 4)
        if V.say ~= nil then V.say({ "mil_welcome" }, true) end
    end

    function V.mil_end(me: string?, quiet: boolean?)
        if not V.mil_on then return end
        X.clear()
        A.clear()
        A.save()
        release_guards()
        V.mil_on = false
        S.offer, S.hold, S.auto, S.plane, S.own, S.spot, S.wing, S.guns = nil, nil, false, nil, nil, nil, nil, nil
        store.set("mil_on_saved", false)
        V.hud = nil
        if me ~= nil then
            V.join_police(me, false)
            V.reset_duty_protection()
            V.police_sees(me)
            call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", tonumber(store.get("mil_cap")) or 5)
        end
        store.remove("mil_cap")
        V.take_off_uniform()
        log("military: off duty")
        if not quiet then
            M.banner("FIN DU SERVICE MILITAIRE", string.format("Missions reussies : %d. Repos, pilote.", S.stats.done or 0), 3)
        end
    end

    local function toggle(me: string)
        if V.mil_on then
            if S.plane ~= nil and S.up > 15 then
                hint("SERVICE MILITAIRE", "Posez-vous avant de quitter le service.")
                return
            end
            V.mil_end(me)
        elseif M.on_duty() then
            hint("SERVICE MILITAIRE", "Quittez d'abord votre service de police.")
        elseif not V.mil_at_duty(me) then
            hint("SERVICE MILITAIRE", "Le service se prend a la base Mile Zero Air Station. Elle est indiquee sur votre GPS.")
            V.set_route(K.DUTY.x, K.DUTY.y, K.DUTY.z)
        else
            begin(me)
        end
    end

    -- ---------------------------------------------------------------------------
    -- Appareil : une place plate et libre devant le garage (ou pres du joueur s'il en est loin), deux essais par image
    -- ---------------------------------------------------------------------------
    local function flat_ground(x: number, y: number, z: number, r: number): number?
        local mid = V.ground_z(x, y, z + 3)
        if mid == nil or math.abs(mid - z) > 6 then return nil end
        for _, o in { { r, 0 }, { -r, 0 }, { 0, r }, { 0, -r } } do
            local g = V.ground_z(x + o[1], y + o[2], z + 3)
            if g == nil or math.abs(g - mid) > 0.7 then return nil end
        end
        return mid
    end

    -- Monte les armes d'un helicoptere, une piece a la fois : le jeu les pose un instant apres la demande.
    local function mount_guns(car: string, craft: any)
        S.guns = if craft.guns ~= nil then { car = car, craft = craft, i = 1, try = 0, wait = 0.4 } else nil
    end
    local function item_in(car: string, slot: number): number?
        local ok, item = call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", car, slot)
        return if ok and type(item) == "number" and item ~= 0 and item ~= 0xFFFFFFFF then item else nil
    end
    local function step_guns(dt: number)
        local g = S.guns
        g.wait -= dt
        if g.wait > 0 then return end
        g.wait = 0.3
        if not valid(g.car) then S.guns = nil; return end
        local gun = g.craft.guns[g.i]
        if gun == nil then
            S.guns = nil
            local ok, armed = call("VEHICLE::DOES_VEHICLE_HAVE_WEAPONS", "h->b", g.car)
            log("military: " .. g.craft.name .. " guns mounted, the game says armed: " .. tostring(ok and armed))
            return
        end
        local now = item_in(g.car, gun.slot)
        if now == gun.item or g.try >= 8 or (gun.unless ~= nil and item_in(g.car, gun.unless) ~= nil) then
            if g.try >= 8 then log(string.format("military: %s, part %08X did not fit", g.craft.name, gun.item)) end
            g.i, g.try, g.wait = g.i + 1, 0, 0
            return
        end
        g.try += 1
        if now ~= nil then
            call("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", g.car, now)
        else
            call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", g.car, gun.item, false)
        end
    end

    local function search_spot(me: string)
        local s = S.spot
        local x, y, z = pos(me)
        if x == nil then return end
        local front = math.pi / 2 -- angle du premier essai
        local garage = point_dist(me, K.GARAGE) < 120
        if garage then x, y, z, front = K.GARAGE.x, K.GARAGE.y, K.GARAGE.z, K.GARAGE.h + math.pi / 2 end
        for _ = 1, 2 do
            s.i += 1
            if s.i > 24 then break end
            local n = (s.i - 1) % 8 -- devant d'abord, puis de chaque cote
            local a = front + (if n % 2 == 1 then 1 else -1) * math.ceil(n / 2) * 0.785 + (if s.i > 8 then 0.39 else 0)
            local d = s.craft.r + (if s.i <= 8 then 14 elseif s.i <= 16 then 28 else 44)
            local cx, cy = x + math.cos(a) * d, y + math.sin(a) * d
            local gz = flat_ground(cx, cy, z, s.craft.r)
            local clear = gz ~= nil
            if clear then
                for _, car in s.cars do
                    local vx, vy = pos(car)
                    if vx ~= nil and (vx - cx) ^ 2 + (vy - cy) ^ 2 < (s.craft.r + 6) ^ 2 then clear = false; break end
                end
            end
            if clear then
                local ok, seen = call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_COORD", "h,v3,b,b->b", me, cx, cy, (gz :: number) + 2, true, false)
                if ok and seen == false then clear = false end -- derriere un mur ou un hangar
            end
            if clear then
                -- le nez vers la plus longue bande plate, dans l'axe du garage si elle convient
                local first = if garage then K.GARAGE.h else 0
                local best, best_n = first, -1
                for k = 0, 7 do
                    local h = A.angle(first + k * 0.785)
                    local n = 0
                    for _, ahead in { 30, 70, 120 } do
                        local g = V.ground_z(cx - math.sin(h) * ahead, cy + math.cos(h) * ahead, (gz :: number) + 3)
                        if g == nil or math.abs(g - (gz :: number)) > 1.5 then break end
                        n += 1
                    end
                    if n > best_n then best, best_n = h, n end
                end
                S.spot = nil
                S.pad = { x = cx, y = cy, z = (gz :: number) + s.craft.lift, h = best }
                local craft = s.craft
                A.request({ model = craft.model, label = craft.name, owner = "craft", x = cx, y = cy, z = S.pad.z, h_rad = best,
                    on_fail = function() hint("HANGAR", "L'appareil n'a pas pu etre amene. Reessayez un peu plus loin.") end,
                    on_ready = function(e)
                        S.own = e
                        mount_guns(e.h, craft)
                        A.blip(e, C.BLIP_YELLOW)
                        e.on_dead = function()
                            S.own = nil
                            if V.mil_on then hint("HANGAR", "Appareil perdu. Demandez-en un autre a la base.") end
                        end
                        hint("HANGAR", craft.name .. " : appareil pret, plein fait, armes chargees.")
                    end })
                return
            end
        end
        if s.i > 24 then
            S.spot = nil
            hint("HANGAR", "Pas assez de place ici. Allez sur le tarmac, a decouvert.")
        end
    end

    local function order_craft(me: string, id: any): string?
        local craft = K.craft(id)
        if craft == nil then return nil end
        if S.plane ~= nil then return "Descendez d'abord de votre appareil." end
        if base_dist(me) > K.BASE.r + 200 then return "Les appareils sont a la base." end
        if S.spot ~= nil or A.busy("craft") then return "Un appareil arrive deja." end
        A.clear("craft")
        S.own = nil
        S.spot = { craft = craft, i = 0, cars = M.nearby_vehicles(me) }
        return craft.name .. " demande. Restez a decouvert."
    end

    -- l'appareil dont le joueur tient les commandes, s'il est du catalogue (le LAZER gare a la base compte aussi)
    local function read_plane(me: string)
        local veh = M.vehicle_of(me)
        if veh == S.seen_veh then
            if veh ~= nil and S.plane ~= nil and not valid(veh) then S.plane = nil end
            return
        end
        S.seen_veh, S.plane = veh, nil
        if veh == nil then return end
        if S.own ~= nil and S.own.h == veh then A.unblip(S.own) end -- a bord : son repere quitte la carte
        local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
        local craft = if ok then K.craft_of_model(model) else nil
        if craft == nil then return end
        S.plane = veh
        if S.armed ~= veh then
            S.armed = veh
            W.arm(craft)
            mount_guns(veh, craft) -- un appareil gare a la base n'est pas passe par le hangar
            log("military: flying " .. craft.name)
        end
    end

    -- a l'arret sur la base : plein, reparation, armes
    local function service_stop(me: string, dt: number)
        local craft = W.craft
        if S.plane == nil or craft == nil or S.up > 5 or M.speed(S.plane) > 1.5 or base_dist(me) > K.BASE.r + 300
            or (W.flares >= craft.flares and W.hull >= 100) then
            S.pit = 0
            return
        end
        S.pit = (S.pit or 0) + dt
        if S.pit > 4 then
            S.pit = 0
            shared.rearm(S.plane)
            hint("HANGAR", "Appareil repare et rearme.", 4)
        end
    end

    local function assisted_takeoff(): string?
        local plane, craft = S.plane, W.craft
        if plane == nil or craft == nil then return "Montez d'abord dans un appareil." end
        if S.up > 30 then return "Vous etes deja en vol." end
        local x, y = pos(plane)
        if x == nil then return nil end
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", plane)
        local h = if ok and type(fx) == "number" then A.heading_to(fx, fy) else 0
        local jet = craft.kind == "jet"
        local z, v = if jet then 330 else 110, if jet then 85 else 18
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", plane, x, y, z, false, false, false, 0.0)
        call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", plane, true, true, false)
        call("VEHICLE::SET_HELI_BLADES_FULL_SPEED", "h->", plane)
        call("VEHICLE::SET_VEHICLE_FORWARD_SPEED", "h,f32,b->", plane, v, false)
        call("VEHICLE::CONTROL_LANDING_GEAR", "h,i32->", plane, 1)
        S.hold = { t = 3.5, f = A.flight(x, y, z, h, v) }
        return "Decollage assiste. A vous les commandes dans trois secondes."
    end

    local function assisted_landing(me: string): string?
        local plane, craft = S.plane, W.craft
        if plane == nil or craft == nil or S.up < 20 then return "Indisponible au sol." end
        if S.pad == nil then return "Demandez d'abord un appareil a la base : sa place servira de retour." end
        if X.cur ~= nil and X.cur.phase ~= "back" and X.cur.begun then return "Terminez d'abord la mission." end
        if base_dist(me) > 3500 then return "Rapprochez-vous de la base." end
        if not V.jump(plane, S.pad.x, S.pad.y, S.pad.z + 0.3) then return "Plugin leonida_rs.asi indisponible. Relancez le jeu." end
        S.hold, S.auto = nil, false
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", plane, 0, 0, 0)
        call("VEHICLE::CONTROL_LANDING_GEAR", "h,i32->", plane, 0)
        call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", plane, 0, 0, S.pad.h, 2, true)
        return "Atterrissage automatique. Bon retour."
    end

    local function shuttle(me: string): string?
        if S.plane ~= nil then return "Indisponible en vol." end
        if point_dist(me, K.DUTY) < 100 then return "Vous etes deja a la base." end
        if M.on_duty() then return "Quittez d'abord votre service de police." end
        if not V.jump(M.vehicle_of(me) or me, K.DUTY.x, K.DUTY.y, K.DUTY.z + 0.2) then return "Plugin leonida_rs.asi indisponible. Relancez le jeu." end
        if not V.mil_on then begin(me) end -- sans service, la base ouvre le feu : l'accreditation part avec la navette
        return "La navette vous depose a la base."
    end

    -- stabilisation : commandes tenues par le mod (apres un decollage assiste, pilote automatique, radio ouverte en vol)
    local function autopilot(dt: number)
        local plane = S.plane
        if plane == nil then
            S.hold, S.auto = nil, false
            return
        end
        if S.hold ~= nil and S.hold.t ~= nil then
            S.hold.t -= dt
            if S.hold.t <= 0 then S.hold = nil end
        end
        local wanted = S.auto or (S.radio_hold and V.radio_active() and S.up > 50)
        if S.hold ~= nil and S.hold.t == nil and not wanted then
            S.hold = nil
        elseif S.hold == nil and wanted then
            local x, y, z = pos(plane)
            local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", plane)
            if x == nil or not ok or type(fx) ~= "number" then return end
            local jet = W.craft ~= nil and W.craft.kind == "jet"
            local v = M.speed(plane)
            S.hold = { f = A.flight(x, y, math.max(z, 60), A.heading_to(fx, fy), if jet then math.max(v, 65) else math.min(v, 22)) }
        end
        if S.hold ~= nil then A.fly(plane, S.hold.f, dt) end
    end

    -- ---------------------------------------------------------------------------
    -- Ailier
    -- ---------------------------------------------------------------------------
    local function call_wing(): string?
        if S.wing ~= nil then
            A.clear("wing")
            S.wing = nil
            return "L'ailier rentre a la base."
        end
        if S.plane == nil or S.up < 60 then return "Decollez d'abord." end
        if A.busy("wing") then return "L'ailier decolle deja." end
        local x, y, z = pos(S.plane)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", S.plane)
        if x == nil or not ok or type(fx) ~= "number" then return nil end
        local jet = W.craft.kind == "jet"
        A.request({ model = if jet then K.MODEL.lazer else K.MODEL.buzzard, ped_model = K.PED.pilot, label = "Ailier", owner = "wing", air = true,
            x = x - fx * 160 + fy * 50, y = y - fy * 160 - fx * 50, z = z + 25, h_rad = A.heading_to(fx, fy), speed = M.speed(S.plane),
            on_fail = function() hint("AILIER", "L'ailier n'a pas pu decoller.") end,
            on_ready = function(e)
                S.wing = e
                e.fly.turn, e.fly.bank, e.fly.climb, e.fly.accel = 0.8, 1.1, 34, 30
                e.on_dead = function() S.wing = nil; if V.mil_on then hint("AILIER", "Je suis touche ! Je m'ejecte !") end end
                tell("AILIER", "Faucon 1-2 en formation sur votre droite.", "mil_wing")
            end })
        return "Ailier demande."
    end

    local function fly_wing(dt: number)
        local e = S.wing
        if e == nil or not A.alive(e) then return end
        if S.plane == nil then
            if e.way_t == nil then e.way_t = 0 end
            e.way_t += dt * 0.12
            A.aim(e, K.BASE.x + math.cos(e.way_t) * 900, K.BASE.y + math.sin(e.way_t) * 900, 330, 60)
            return
        end
        local x, y, z = pos(S.plane)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", S.plane)
        if x == nil or not ok or type(fx) ~= "number" then return end
        local f = e.fly
        local tx, ty = x + fy * 32 - fx * 22, y - fx * 32 - fy * 22
        local ahead = (tx - f.x) * fx + (ty - f.y) * fy -- metres a rattraper dans l'axe
        local d = math.sqrt((tx - f.x) ^ 2 + (ty - f.y) ^ 2)
        if d > 90 then
            f.want_h = A.heading_to(tx - f.x, ty - f.y)
        else
            f.want_h = A.angle(A.heading_to(fx, fy) + math.clamp(((tx - f.x) * fy - (ty - f.y) * fx) * -0.012, -0.35, 0.35))
        end
        f.want_v = math.clamp(M.speed(S.plane) + ahead * 0.35, 12, 150)
        f.want_z = math.max(z + 3, 40)
        -- il engage la cible la plus proche de temps en temps
        e.gun = (e.gun or 8) - dt
        if e.gun <= 0 then
            e.gun = M.rand_int(16, 24)
            for _, t in W.targets() do
                if t.h ~= nil then
                    local ex, ey, ez = pos(t.h)
                    if ex ~= nil and (ex - f.x) ^ 2 + (ey - f.y) ^ 2 < 1500 ^ 2 then
                        table.insert(W.shots, { t = t, x = f.x, y = f.y, z = f.z - 1, v = 330, age = 0, miss = M.rand() < 0.45 })
                        tell("AILIER", "Faucon 1-2, missile parti !")
                        local _ = ez
                        break
                    end
                end
            end
        end
    end

    -- ---------------------------------------------------------------------------
    -- Propositions de mission
    -- ---------------------------------------------------------------------------
    local function fits(def: any): boolean
        return W.craft ~= nil and S.plane ~= nil and (def.craft == "any" or def.craft == W.craft.kind)
            and not (not W.armed and def.family ~= "vol" and def.family ~= "sauvetage" and def.id ~= "coast")
    end

    function S.choose(): any
        local total, list = 0, {}
        for _, def in K.MISSIONS do
            if fits(def) then
                local w = def.weight
                for i, old in S.recent do
                    if old == def.id then w *= if i <= 3 then 0.03 elseif i <= 6 then 0.25 else 0.7; break end
                end
                local last = K.mission(S.recent[1])
                if last ~= nil and last.family == def.family then w *= 0.4 end
                total += w
                table.insert(list, { def, w })
            end
        end
        local r = M.rand() * total
        for _, l in list do
            r -= l[2]
            if r <= 0 then return l[1] end
        end
        return if #list > 0 then list[#list][1] else nil
    end

    local function remember(def: any)
        table.insert(S.recent, 1, def.id)
        while #S.recent > 10 do table.remove(S.recent) end
        store.set("mil_recent", S.recent)
    end

    local function drop_offer()
        if S.offer ~= nil then
            if S.offer.toast ~= nil then S.offer.toast.expires = 0 end
            S.offer = nil
        end
    end

    local function launch(def: any)
        drop_offer()
        remember(def)
        X.start(def)
        hint("MISSION: " .. string.upper(def.title), def.brief)
    end

    local function propose(def: any)
        S.offer = { def = def, t = 25, total = 25 }
        S.offer.toast = hint("MISSION: " .. string.upper(def.title), def.brief, 25, { key = "accept", label = "Accepter",
            secondary = { key = "decline", label = "Refuser" } })
        if V.say ~= nil then V.say({ "mil_offer" }, true) end
    end

    local function update_offers(dt: number)
        local o = S.offer
        if o ~= nil then
            o.t -= dt
            if o.t <= 0 or S.plane == nil then
                drop_offer()
                S.next = M.rand_int(25, 45)
            end
            return
        end
        if X.cur ~= nil or not V.mil_auto or S.plane == nil or S.up < 40 or S.hold ~= nil then return end
        S.next -= dt
        if S.next <= 0 then
            local def = S.choose()
            if def ~= nil then propose(def) else S.next = 30 end
        end
    end

    -- ---------------------------------------------------------------------------
    -- Touches. Appelee par le script principal a la place des touches de police, jamais quand un menu est ouvert.
    -- ---------------------------------------------------------------------------
    function V.mil_keys()
        local inp, w = vise.input, S.want
        local lb, rb = inp.pad_is_down("LB"), inp.pad_is_down("RB")
        local plain = V.pad_plain
        local function with_lb(b: string): boolean return lb and not rb and inp.pad_just_pressed(b) end
        local function with_rb(b: string): boolean return rb and not lb and inp.pad_just_pressed(b) end
        if D.open() ~= nil then
            if plain("DPAD_LEFT") or inp.just_pressed(49) then w.reply = 1
            elseif plain("DPAD_UP") or inp.just_pressed(50) then w.reply = 2
            elseif plain("DPAD_RIGHT") or inp.just_pressed(51) then w.reply = 3 end
        elseif S.offer ~= nil and plain("DPAD_RIGHT") then
            w.accept = true
        end
        if V.bind_hit("accept") or with_lb("DPAD_RIGHT") then w.accept = true end
        if V.bind_hit("decline") or V.bind_hit("finish") or with_lb("DPAD_LEFT") then w.stop = true end
        if V.bind_hit("backup") or with_rb("DPAD_DOWN") then w.flare = true end
        if V.bind_hit("duty") then w.duty = true end
    end

    local function run_keys(me: string)
        local w = S.want
        S.want = {}
        if w.duty then toggle(me) end
        if not V.mil_on then return end
        if w.reply ~= nil then D.pick(w.reply) end
        if w.accept and S.offer ~= nil then launch(S.offer.def) end
        if w.mission ~= nil then
            local def = K.mission(w.mission)
            if def ~= nil and fits(def) and X.cur == nil then launch(def) end
        end
        if w.stop then
            if S.offer ~= nil then
                drop_offer()
                S.next = M.rand_int(35, 60)
                hint("CONTROLE AERIEN", "Bien recu, nous envoyons un autre appareil.", 3)
            elseif X.cur ~= nil then
                if S.stop_t ~= nil and S.clock - S.stop_t < 5 then
                    S.stop_t = nil
                    X.finish(nil, "Mission abandonnee a votre demande.")
                else
                    S.stop_t = S.clock
                    hint("CONTROLE AERIEN", "Appuyez encore pour abandonner la mission.", 4)
                end
            end
        end
        if w.flare and S.plane ~= nil and #W.threats > 0 then
            local say = W.flare()
            if say ~= nil then hint("ARMEMENT", say, 3) end
        end
    end

    -- ---------------------------------------------------------------------------
    -- Radio
    -- ---------------------------------------------------------------------------
    V.mil_titles = { military = "SERVICE MILITAIRE", mil_craft = "HANGAR", mil_missions = "MISSIONS MILITAIRES", mil_replies = "REPONDRE PAR RADIO",
        mil_flight = "AIDES AU VOL", mil_record = "DOSSIER DU PILOTE" }
    V.mil_parents = { mil_craft = "military", mil_missions = "military", mil_replies = "military", mil_flight = "military", mil_record = "military" }

    function V.mil_rows(category: string, _s: any, row: any): { any }?
        if V.mil_titles[category] == nil then return nil end
        local me = V.tick_me
        local near = me ~= nil and V.mil_near_base(me)
        local far = me == nil or point_dist(me, K.DUTY) >= 100
        local on = V.mil_on
        if category == "military" then
            if not on then
                return {
                    row("Prendre le service militaire", "mil_duty", if me ~= nil and V.mil_at_duty(me) then "Devenir pilote de la base Mile Zero." else "Rendez-vous d'abord a la base Mile Zero.",
                        me ~= nil and V.mil_at_duty(me) and not M.on_duty()),
                    row("Navette vers la base", "mil_shuttle", "Prise de service et transport immediat a la base.", not M.on_duty() and far),
                    row("Itineraire vers la base", "mil_route", "Afficher la base Mile Zero sur le GPS.", true),
                    row("Dossier du pilote", "page", "Grade, missions et cibles detruites.", true, "mil_record"),
                }
            end
            local list = {}
            if D.open() ~= nil then table.insert(list, row("Repondre par radio", "page", "Choisir votre reponse a l'equipage.", true, "mil_replies", "APPEL")) end
            if S.offer ~= nil then
                table.insert(list, row("Accepter la mission", "mil_accept", S.offer.def.brief, true))
                table.insert(list, row("Refuser la mission", "mil_stop", "Confier la mission a un autre appareil.", true))
            elseif X.cur ~= nil then
                table.insert(list, row("Abandonner la mission", "mil_abort", X.cur.def.title, true))
            end
            table.insert(list, row("Hangar", "page", "Choisir un avion de chasse ou un helicoptere.", S.plane == nil, "mil_craft"))
            table.insert(list, row("Liste des missions", "page", "Missions possibles avec votre appareil.", X.cur == nil and S.plane ~= nil, "mil_missions"))
            table.insert(list, row("Aides au vol", "page", "Decollage, atterrissage et pilote automatique.", S.plane ~= nil, "mil_flight"))
            table.insert(list, row(if S.wing ~= nil then "Renvoyer l'ailier" else "Demander un ailier", "mil_wing", "Un second appareil vole et combat avec vous.",
                S.plane ~= nil and S.up > 60 or S.wing ~= nil))
            table.insert(list, row("Missions automatiques", "mil_auto", "Recevoir des missions pendant le vol.", true, nil, if V.mil_auto then "ON" else "OFF"))
            table.insert(list, row("Dossier du pilote", "page", "Grade, missions et cibles detruites.", true, "mil_record"))
            table.insert(list, row("Navette vers la base", "mil_shuttle", "Transport immediat a la base.", S.plane == nil and far))
            table.insert(list, row("Itineraire vers la base", "mil_route", "Afficher la base Mile Zero sur le GPS.", true))
            table.insert(list, row("Quitter le service militaire", "mil_duty", "Rendre l'appareil et reprendre vos vetements.", S.plane == nil or S.up <= 15))
            return list
        elseif category == "mil_craft" then
            local list = {}
            for _, c in K.CRAFT do
                table.insert(list, row(c.name, "mil_plane", c.brief, on and near and S.plane == nil, c.id))
            end
            return list
        elseif category == "mil_missions" then
            local list = {}
            for _, def in K.MISSIONS do
                if S.plane == nil or fits(def) then
                    table.insert(list, row(def.title, "mil_mission", def.brief, on and X.cur == nil and fits(def), def.id))
                end
            end
            return list
        elseif category == "mil_replies" then
            local list = {}
            for i, o in D.open() or {} do table.insert(list, row(o.text, "mil_reply", o.text, true, i)) end
            if #list == 0 then table.insert(list, row("Aucune transmission", "mil_none", "L'equipage ne dit rien pour le moment.", false)) end
            return list
        elseif category == "mil_flight" then
            return {
                row("Decollage assiste", "mil_takeoff", "Placer l'appareil en l'air, deja lance.", S.plane ~= nil and S.up <= 30),
                row("Atterrissage automatique", "mil_land", "Revenir a votre place de stationnement, pres de la base.", S.plane ~= nil and S.up > 20 and S.pad ~= nil),
                row("Pilote automatique", "mil_pilot", "Garder le cap et l'altitude.", S.plane ~= nil and S.up > 50, nil, if S.auto then "ON" else "OFF"),
                row("Stabiliser pendant la radio", "mil_hold", "L'appareil vole droit quand la radio est ouverte.", true, nil, if S.radio_hold then "ON" else "OFF"),
            }
        end
        local rank, next_xp = K.rank(S.xp)
        return {
            row(rank, "mil_none", if next_xp ~= nil then string.format("%d / %d XP", S.xp, next_xp) else string.format("%d XP", S.xp), true),
            row("Missions reussies", "mil_none", "Depuis le debut de votre carriere.", true, nil, tostring(S.stats.done or 0)),
            row("Missions echouees", "mil_none", "Depuis le debut de votre carriere.", true, nil, tostring(S.stats.failed or 0)),
            row("Cibles detruites", "mil_none", "Avions, vehicules, bateaux et objectifs.", true, nil, tostring(S.stats.kills or 0)),
        }
    end

    function V.mil_action(id: string, value: any, me: string): string?
        local w = S.want
        if id == "mil_duty" then w.duty = true
        elseif id == "mil_accept" then w.accept = true
        elseif id == "mil_stop" then w.stop = true
        elseif id == "mil_abort" then
            if X.cur ~= nil then X.finish(nil, "Mission abandonnee a votre demande.") end
        elseif id == "mil_mission" then w.mission = value
        elseif id == "mil_reply" then w.reply = value
        elseif id == "mil_plane" then return order_craft(me, value)
        elseif id == "mil_route" then
            V.set_route(K.DUTY.x, K.DUTY.y, K.DUTY.z)
            return "Base Mile Zero indiquee sur le GPS."
        elseif id == "mil_shuttle" then return shuttle(me)
        elseif id == "mil_wing" then return call_wing()
        elseif id == "mil_takeoff" then return assisted_takeoff()
        elseif id == "mil_land" then return assisted_landing(me)
        elseif id == "mil_pilot" then S.auto = not S.auto
        elseif id == "mil_hold" then
            S.radio_hold = not S.radio_hold
            store.set("mil_hold", S.radio_hold)
            return "Parametre enregistre."
        elseif id == "mil_auto" then
            V.mil_auto = not V.mil_auto
            store.set("mil_auto", V.mil_auto)
            return "Parametre enregistre."
        end
        return nil
    end

    -- ---------------------------------------------------------------------------
    -- HUD : les memes champs que la patrouille (hud_unit.luau), mil = true pour les couleurs
    -- ---------------------------------------------------------------------------
    function V.mil_hud(_me: string): any
        if D.open() ~= nil and not V.own_ui_ready() then return nil end -- sans notre rendu, le jeu n'a pas la place pour les deux
        local rank, next_xp = K.rank(S.xp)
        local h: any = { mil = true, head = "BASE MILE ZERO", status = "Choisissez un appareil au garage ou a la radio", code = "BASE", code_name = "AU SOL", tone = "blue",
            step = 0, units = {}, prisoners = 0, xp = S.xp, next_xp = next_xp, rank = rank, pay = S.stats.done or 0, rep = S.stats.kills or 0,
            area = string.upper(K.BASE.name), prompt = { key = "radio", label = "Ouvrir la radio" } }
        local cur, o = X.cur, S.offer
        local function unit(icon: string, n: number)
            if n > 0 then table.insert(h.units, { icon = icon, n = n }) end
        end
        if S.plane ~= nil then
            unit("flare", W.flares)
        end
        unit("jet", if S.wing ~= nil then 1 else 0)
        if S.plane ~= nil then
            h.head = string.upper(W.craft.name)
            if S.up < 25 then
                h.status = "Pret au depart. Decollage assiste a la radio"
                h.code, h.code_name = "SOL", "PRET"
            else
                h.status = if V.mil_auto then "Patrouille en cours, en attente d'une mission" else "Choisissez une mission a la radio"
                h.code, h.code_name = "CAP", "PATROUILLE"
            end
        elseif S.spot ~= nil or A.busy("craft") then
            h.status = "Votre appareil arrive"
        elseif S.own ~= nil then
            h.status = "Montez dans votre appareil"
        end
        local function aim(x: number, y: number)
            h.tx, h.ty = x, y
            if V.tick_me ~= nil then h.dist = V.fmt_dist(V.place_dist(V.tick_me, { x = x, y = y })) end
        end
        if o ~= nil then
            h.head, h.status, h.tone, h.step = string.upper(o.def.title), "Le central attend votre reponse", "amber", 1
            h.code, h.code_name = tostring(math.ceil(math.max(0, o.t))), "MISSION"
            h.countdown = math.clamp(o.t / o.total, 0, 1)
            h.prompt, h.prompt2 = { key = "accept", label = "Accepter" }, { key = "decline", label = "Refuser" }
        elseif cur ~= nil then
            h.head, h.status, h.sub, h.step = string.upper(cur.def.title), cur.status, cur.sub, cur.step or 3
            h.code, h.code_name = "OPS", "MISSION"
            if cur.alert ~= nil then h.code, h.code_name, h.tone = "TIR", cur.alert, "red" end
            if cur.grounded ~= nil then
                h.status = string.format("Remontez dans un appareil : %d s", math.max(0, cur.grounded))
            end
            if cur.goal ~= nil then aim(cur.goal.x, cur.goal.y) end
            h.prompt = { key = "finish", label = "Abandonner la mission" }
            if D.now ~= nil and D.now.phase == "answer" then h.code, h.code_name, h.tone = "RADIO", "REPONDEZ", "amber" end
        end
        if S.plane ~= nil then
            if #W.threats > 0 then
                h.code, h.code_name, h.tone = "MSL", "MISSILE", "red"
                h.prompt, h.prompt2 = { key = "mil_flare", label = "Leurres" }, nil
            end
        end
        local ok_h, hour = call("CLOCK::GET_CLOCK_HOURS", "->i32")
        local ok_m, minute = call("CLOCK::GET_CLOCK_MINUTES", "->i32")
        h.clock = if ok_h and ok_m and type(hour) == "number" and type(minute) == "number" then string.format("%02d:%02d", hour, minute) else nil
        return h
    end

    -- ---------------------------------------------------------------------------
    -- Boucle
    -- ---------------------------------------------------------------------------
    local started = false
    local slow = 0

    local function tick(me: string, dt: number)
        S.clock += dt
        if not started then
            started = true
            local same = V.mil_same_game == true
            A.sweep(same)
            if store.get("mil_on_saved") == true then
                if same and not M.on_duty() then
                    begin(me, true)
                else
                    store.set("mil_on_saved", false)
                    if not M.on_duty() then V.police_back(me, tonumber(store.get("mil_cap")) or 5) end
                    store.remove("mil_cap")
                end
            end
        end
        update_places(me, dt)
        if not V.mil_on then
            if next(S.want) ~= nil then run_keys(me) end
            slow -= dt
            if slow <= 0 then -- venir a pied ou en voiture jusqu'au point de service sans etre pris pour un intrus
                slow = 0.5
                if V.mil_area(me) and not V.station_attack then -- station_attack : le joueur a attaque, la base se defend
                    local visitor = not M.on_duty()
                    ignore_player(if visitor then me else nil)
                    calm_guards(me, visitor)
                elseif ignored ~= nil or next(calmed) ~= nil then
                    release_guards()
                end
            end
            if #A.late > 0 or #A.list > 0 then A.update(me, dt) end -- les derniers retardataires
            return
        end
        if M.is_dead(me) then
            hint("SERVICE MILITAIRE", "Pilote hors de combat. Fin du service.")
            V.mil_end(me, true)
            return
        end
        if M.on_duty() then -- la police a pris la main (reprise de service)
            V.mil_end(me, true)
            return
        end
        read_plane(me)
        local plane = S.plane
        if plane ~= nil then
            local _, _, z = pos(plane)
            S.up = if z ~= nil then height(plane, z) else 0
        else
            S.up = 0
        end
        run_keys(me)
        if not V.mil_on then return end
        if S.spot ~= nil then search_spot(me) end
        if S.guns ~= nil then step_guns(dt) end
        autopilot(dt)
        fly_wing(dt)
        X.update(me, plane, dt)
        A.update(me, dt)
        W.update(me, plane, dt)
        S.F.compute(me, plane, dt)
        slow -= dt
        if slow <= 0 then
            slow = 1
            calm_guards(me)
            service_stop(me, 1)
            if S.promoted ~= nil then
                hint("AVANCEMENT", "Nouveau grade : " .. S.promoted .. ". Felicitations, pilote !", 7)
                S.promoted = nil
            end
        end
        update_offers(dt)
    end

    -- appelee par son propre vise.on_tick, apres la boucle principale
    function V.mil_tick(dt: number)
        local me = V.tick_me
        if me == nil or V.screen_shown == false or V.mil_ready ~= true or S.broken or not vise.native.available() then return end
        local ok, err = pcall(tick, me, math.min(dt, 0.25))
        if ok then
            S.errors = math.max(0, S.errors - dt * 0.02)
            return
        end
        S.errors += 1
        log("military: error, mission stopped: " .. tostring(err))
        pcall(X.clear)
        if S.errors >= 4 then -- la meme erreur revient : le service s'arrete proprement, la police continue
            S.broken = true
            pcall(V.mil_end, me)
            pcall(release_guards)
            hint("SERVICE MILITAIRE", "Service arrete apres une erreur. Le journal vise.log contient le detail.")
        end
    end

    function V.mil_unload(reason: string?)
        X.clear()
        A.clear()
        A.save()
        release_guards()
        for _, p in places do
            drop_prompt(p)
            if p.blip ~= nil then M.GameUI.remove_blip(p.blip); p.blip = nil end
        end
        if V.mil_on and reason ~= "reload" then V.mil_end(V.tick_me, true) end
    end
end

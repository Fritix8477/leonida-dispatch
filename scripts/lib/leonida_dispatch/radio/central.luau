-- Leonida Dispatch: what dispatch can do for you over the radio, beyond the calls.
--   advice        first line of the radio: the most useful thing to ask for right now
--   plate file    checks the car ahead (the one on the radar) and keeps the last answers; a car stopped later is the same one
--   wanted car    a real car of the traffic to find with its model, its plate and a position that gets refreshed
--   units         who is with you, how far, and a way to send one unit back
--   shift orders  three objectives a shift, one of them followed on the HUD
--   distress      10-78: units, ambulance and, in a pursuit, chase cars and the helicopter
--   GPS routes    stations and the current call; shift figures
-- radio.luau asks for the rows, the main script's radio action hands the choices over, all of it runs in the gameplay tick.
-- Part of leonida_dispatch.luau; the main script calls the returned function once with the helpers it needs.
local store = require("leonida_dispatch/technique/store")
local vehicle_names = require("leonida_dispatch/garage/vehicle_names")

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, pos = M.log, M.hint, M.call, M.valid, M.pos
    local rand, rand_int, pick = M.rand, M.rand_int, M.pick
    local driver_of, vehicle_of, dist_between = M.driver_of, M.vehicle_of, M.dist_between

    local function swat(): boolean
        return V.duty_mode == "swat"
    end

    local function busy(): boolean
        return M.stop() ~= nil or V.search ~= nil or V.sp ~= nil or V.respond ~= nil or V.scene ~= nil or V.shootout ~= nil
            or V.job_on("incident")
    end

    local function model_name(veh: string): string?
        local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
        local known = if ok and type(model) == "string" then vehicle_names[string.upper(model):gsub("^0X", "0x")] else nil
        return if known ~= nil then known[1] else nil
    end

    -- ---------------------------------------------------------------------------
    -- Plate file
    -- ---------------------------------------------------------------------------
    C.PLATE_WAIT_S = 3.5 -- the officer reads the plate, dispatch answers
    C.PLATE_KEEP = 8
    C.PLATE_STOLEN = 0.07
    local files: { any } = {} -- newest first: { veh, rec, plate, name }
    local asked: any = nil
    local flagged: any = nil -- the last car with a hit: { veh, blip, t }

    local function file_of(veh: string?): any
        for _, f in files do
            if f.veh == veh then
                return f
            end
        end
        return nil
    end

    local function drop_flag()
        if flagged ~= nil then
            M.remove_blip(flagged.blip)
            flagged = nil
        end
    end

    local function verdict(r: any): string
        return if r.stolen then "VOLE" elseif r.warrant then "MANDAT"
            elseif r.registration ~= "Valid" or r.insurance ~= "Valid" then "PAPIERS" else "OK"
    end

    local function file_text(f: any): string
        local r = f.rec
        if r.stolen then
            return "Plaque " .. f.plate .. " : vehicule signale vole."
        elseif r.warrant then
            return "Plaque " .. f.plate .. " : proprietaire recherche par la justice."
        elseif r.registration ~= "Valid" then
            return "Plaque " .. f.plate .. " : immatriculation expiree."
        elseif r.insurance ~= "Valid" then
            return "Plaque " .. f.plate .. " : assurance non renseignee."
        end
        return "Plaque " .. f.plate .. " : rien a signaler."
    end

    local function check_plate(me: string): string?
        local tg = V.radar.tgt
        if vehicle_of(me) == nil or tg == nil or not valid(tg.h) then
            return "Placez-vous derriere un vehicule."
        elseif asked ~= nil then
            return "Le central consulte deja le fichier."
        end
        local f = file_of(tg.h)
        if f ~= nil then
            return file_text(f)
        end
        local rec = V.record_for(tg.h, { warrant = 0.1, contraband = 0.2, stolen = rand() < C.PLATE_STOLEN }, true)
        if V.bolo ~= nil and V.bolo.car == tg.h then
            rec = V.bolo.rec
        end
        asked = { t = if V.voice_enabled then C.PLATE_WAIT_S else 1.0,
            f = { veh = tg.h, rec = rec, plate = rec.plate, name = model_name(tg.h) } }
        local ids = { "j_tag" }
        for ch in string.gmatch(string.lower(rec.plate), "%w") do
            table.insert(ids, "j_" .. ch)
        end
        table.insert(ids, "j_end")
        table.insert(ids, if rec.stolen then "plate_stolen" elseif verdict(rec) == "OK" then "plate_clear" else "plate_issue")
        V.say(ids)
        return "Plaque " .. rec.plate .. " transmise au central."
    end

    local function answer_plate()
        local f = asked.f
        asked = nil
        table.insert(files, 1, f)
        if #files > C.PLATE_KEEP then
            table.remove(files)
        end
        f.rec.plate_run = true
        log("plate file: " .. f.plate .. " " .. verdict(f.rec))
        V.note("plate")
        if (f.rec.stolen or f.rec.warrant) and valid(f.veh) and (V.bolo == nil or V.bolo.car ~= f.veh) then
            drop_flag()
            flagged = { veh = f.veh, t = 0, blip = M.follow_blip(f.veh, C.COLOR_RED, "suspect") }
            hint("CENTRAL", file_text(f) .. " Interceptez-le.", 8)
        else
            hint("CENTRAL", file_text(f), 6)
        end
    end

    -- begin_stop asks both: a car that was checked (or is searched for) keeps its file, and a guilty driver may run
    function V.known_kind(kind: any, veh: string): any
        if kind.id ~= "self" then
            return kind
        end
        local f = file_of(veh)
        local rec = if V.bolo ~= nil and V.bolo.car == veh then V.bolo.rec elseif f ~= nil then f.rec else nil
        if rec == nil or not (rec.stolen or rec.warrant) then
            return kind
        end
        local known = table.clone(kind)
        known.title = if rec.stolen then "Vehicule vole" else "Fugitif recherche"
        known.flee, known.stolen = 0.5, rec.stolen
        return known
    end

    function V.known_record(kind: any, veh: string): any
        if kind.id ~= "self" then
            return nil
        elseif V.bolo ~= nil and V.bolo.car == veh then
            return V.bolo.rec
        end
        local f = file_of(veh)
        return if f ~= nil then f.rec else nil
    end

    -- ---------------------------------------------------------------------------
    -- Wanted car
    -- ---------------------------------------------------------------------------
    C.BOLO_LIFE_S = 420
    C.BOLO_LOST_M = 900
    C.BOLO_BLUR_M = 35
    C.BOLO_NEWS_S = 12
    C.BOLO_SPOT_M = 45
    C.BOLO_XP = 60
    V.bolo = nil :: any -- { car, drv, rec, plate, clue, x, y, z, t, news, found, blip }

    local function drop_bolo_blip()
        local b = V.bolo
        if b ~= nil and b.blip ~= nil then
            M.remove_blip(b.blip)
            b.blip = nil
        end
    end

    -- keep = the car now belongs to a stop
    function V.clear_bolo(why: string?, keep: boolean?)
        local b = V.bolo
        if b == nil then
            return
        end
        drop_bolo_blip()
        V.clear_route()
        V.bolo = nil
        if not keep and valid(b.drv) and valid(b.car) then
            V.keep_driver(b.drv, false)
            M.free(b.car, b.drv)
        end
        log("wanted car: ended (" .. (why or "quiet") .. ")")
        if why ~= nil then
            hint("AVIS DE RECHERCHE", why, 6)
        end
    end

    local function news(b: any): boolean
        local x, y, z = pos(b.car)
        if x == nil then
            return false
        end
        b.x, b.y, b.z = x + (rand() * 2 - 1) * C.BOLO_BLUR_M, y + (rand() * 2 - 1) * C.BOLO_BLUR_M, z
        b.news = C.BOLO_NEWS_S
        if b.blip == nil then
            b.blip = M.point_blip(b)
        else
            call("MAP::SET_BLIP_COORDS", "i32,v3->b", b.blip, b.x, b.y, b.z)
        end
        return true
    end

    local function start_bolo(me: string): string?
        if V.bolo ~= nil then
            V.clear_bolo("Recherche abandonnee.")
            return "Recherche abandonnee."
        elseif swat() then
            return "Indisponible en service SWAT."
        elseif busy() or M.offer() ~= nil then
            return "Terminez d'abord l'intervention en cours."
        end
        V.end_event("wanted car")
        local mine, cars = vehicle_of(me), {}
        for _, h in M.nearby_vehicles(me) do
            if h ~= mine and valid(h) and not V.is_cycle(h) and not V.is_police_car(h) then
                local drv = driver_of(h)
                if drv ~= nil and drv ~= me and not M.is_cop_quiet(drv) and not M.is_dead(drv) then
                    local d = dist_between(me, h)
                    if d >= 70 and d <= 400 then
                        table.insert(cars, { h = h, drv = drv, name = model_name(h) })
                    end
                end
            end
        end
        local named = {} -- a car with a known name makes a better description
        for _, c in cars do
            if c.name ~= nil then
                table.insert(named, c)
            end
        end
        local c = if #named > 0 then pick(named) elseif #cars > 0 then pick(cars) else nil
        if c == nil then
            return "Aucun vehicule signale dans ce secteur. Roulez un peu et reessayez."
        end
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", c.h, true, true)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", c.drv, true, true)
        V.keep_driver(c.drv, true)
        if not V.ai("event", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", c.drv, c.h, 13.0, C.STYLE_NORMAL, false) then
            V.keep_driver(c.drv, false)
            M.free(c.h, c.drv)
            return "Aucun vehicule signale dans ce secteur. Roulez un peu et reessayez."
        end
        local rec = V.record_for(c.h, { id = "bolo", stolen = true, contraband = 0.3 }, true)
        rec.plate_run = true
        V.bolo = { car = c.h, drv = c.drv, rec = rec, plate = rec.plate, clue = c.name or "Modele inconnu", t = 0, news = 0, found = false }
        if not news(V.bolo) then
            V.clear_bolo(nil)
            return "Aucun vehicule signale dans ce secteur. Roulez un peu et reessayez."
        end
        V.set_route(V.bolo.x, V.bolo.y, V.bolo.z)
        log("wanted car: " .. V.bolo.clue .. " " .. rec.plate)
        hint("AVIS DE RECHERCHE", "Vehicule vole signale : " .. V.bolo.clue .. ", plaque " .. rec.plate .. ".", 10)
        V.say({ V.voice_pick("intro"), "kind_stolen", "place_" .. V.area_of(c.h) })
        return nil
    end

    local function update_bolo(me: string, dt: number)
        local b = V.bolo
        if b == nil then
            return
        end
        b.t += dt
        local s = M.stop()
        if s ~= nil and s.vehicle == b.car then
            M.add_xp(C.BOLO_XP, "vehicule recherche retrouve")
            V.note("bolo")
            V.clear_bolo(nil, true)
        elseif not valid(b.car) or not valid(b.drv) or M.is_dead(b.drv) or driver_of(b.car) ~= b.drv then
            V.clear_bolo("Le vehicule a ete abandonne. Recherche terminee.")
        elseif V.respond ~= nil or V.scene ~= nil or V.shootout ~= nil then
            V.clear_bolo("Recherche confiee a une autre unite.")
        else
            local d = dist_between(me, b.car)
            if d > C.BOLO_LOST_M or b.t > C.BOLO_LIFE_S then
                V.clear_bolo("Le vehicule a quitte le secteur. Recherche terminee.")
                return
            end
            if not b.found and (d < C.BOLO_SPOT_M / 2 or (d < C.BOLO_SPOT_M * 1.5 and V.radar.tgt ~= nil and V.radar.tgt.h == b.car)) then
                b.found = true
                drop_bolo_blip()
                V.clear_route()
                b.blip = M.follow_blip(b.car, C.COLOR_RED, "suspect")
                hint("VEHICULE REPERE", "La plaque correspond. Placez-vous derriere lui et faites-le ranger.", 7)
            end
            if b.found then
                b.x, b.y = pos(b.car)
                M.move_blip(b.blip, b.car)
                if d > 220 then -- out of sight again: back to the reported position
                    b.found = false
                    drop_bolo_blip()
                    news(b)
                end
            else
                b.news -= dt
                if b.news <= 0 then
                    news(b)
                end
            end
        end
    end

    -- ---------------------------------------------------------------------------
    -- Shift orders
    -- ---------------------------------------------------------------------------
    local ORDERS: { [string]: any } = {
        check3 = { text = "Controler 3 personnes", goal = 3, xp = 40, on = { ticket = true, release = true, arrest = true } },
        ticket2 = { text = "Rediger 2 contraventions", goal = 2, xp = 40, on = { ticket = true } },
        arrest1 = { text = "Proceder a une arrestation legale", goal = 1, xp = 50, on = { arrest = true } },
        booked1 = { text = "Conduire un detenu au poste", goal = 1, xp = 60, on = { booked = true } },
        plate4 = { text = "Verifier 4 plaques par radio", goal = 4, xp = 40, on = { plate = true } },
        chase1 = { text = "Mettre fin a une poursuite", goal = 1, xp = 70, on = { pursuit = true } },
        bolo1 = { text = "Retrouver un vehicule recherche", goal = 1, xp = 70, on = { bolo = true } },
        secure1 = { text = "Securiser une fusillade", goal = 1, xp = 70, on = { secured = true }, swat = true },
        secure2 = { text = "Securiser 2 fusillades", goal = 2, xp = 110, on = { secured = true }, swat = true },
        secure3 = { text = "Securiser 3 fusillades", goal = 3, xp = 160, on = { secured = true }, swat = true },
    }
    C.ORDERS_ALL_XP = 100

    local shift: any = store.get("shift_orders")
    if type(shift) ~= "table" or type(shift.list) ~= "table" then
        shift = nil
    else
        for _, o in shift.list do
            if type(o) ~= "table" or ORDERS[o.id] == nil or type(o.done) ~= "number" then
                shift = nil -- an unknown entry (older or newer version): new orders
                break
            end
        end
    end

    local function new_orders()
        local mode = if swat() then "swat" else "patrol"
        local pool = {}
        for id, o in ORDERS do
            if (o.swat == true) == (mode == "swat") then
                table.insert(pool, id)
            end
        end
        table.sort(pool)
        local list = {}
        if mode == "swat" then
            list = { { id = "secure1", done = 0 }, { id = "secure2", done = 0 }, { id = "secure3", done = 0 } }
        else
            for _ = 1, 3 do
                table.insert(list, { id = table.remove(pool, rand_int(1, #pool)), done = 0 })
            end
        end
        shift = { mode = mode, list = list, sel = 1 }
        store.set("shift_orders", shift)
    end

    local function orders(): any
        if shift == nil or shift.mode ~= (if swat() then "swat" else "patrol") then
            new_orders()
        end
        return shift
    end

    -- the followed order for the HUD: { text, done, goal }
    function V.shift_order(): any
        if not M.on_duty() then
            return nil
        end
        local list = orders()
        local o = list.list[list.sel] or list.list[1]
        local def = ORDERS[o.id]
        return if o.done >= def.goal then nil else { text = def.text, done = o.done, goal = def.goal }
    end

    local function count_event(event: string, a: any)
        if not M.on_duty() or event == "xp" or event == "force" then
            return
        end
        -- only good work counts: a refused ticket, a wrongful arrest or a culprit let go do not
        if ((event == "ticket" or event == "arrest") and a ~= true) or (event == "release" and a == "bad") then
            return
        end
        local all, changed, bonus, closed = orders(), false, 0, true
        for _, o in all.list do
            local def = ORDERS[o.id]
            if def.on[event] and o.done < def.goal then
                o.done += 1
                changed = true
                if o.done >= def.goal then
                    bonus += def.xp
                    hint("CONSIGNE REMPLIE", def.text, 6)
                end
            end
            closed = closed and o.done >= def.goal
        end
        if not changed then
            return
        end
        if closed then
            bonus += C.ORDERS_ALL_XP
            new_orders()
            hint("CONSIGNES DE PATROUILLE", "Toutes les consignes sont remplies. Le central vous en transmet de nouvelles.", 8)
        else
            local now = all.list[all.sel]
            if now.done >= ORDERS[now.id].goal then
                for i, o in all.list do
                    if o.done < ORDERS[o.id].goal then
                        all.sel = i
                        break
                    end
                end
            end
            store.set("shift_orders", all)
        end
        if bonus > 0 then
            M.add_xp(bonus, "consigne de patrouille")
        end
    end

    local career_note = V.note
    function V.note(event: string, a: any, b: any)
        career_note(event, a, b)
        if event == "duty" then
            if a == true and not V.resuming then
                shift = nil -- a new shift: new orders
                orders()
            end
            return
        end
        count_event(event, a)
    end

    -- ---------------------------------------------------------------------------
    -- Officer in distress
    -- ---------------------------------------------------------------------------
    C.DISTRESS_WAIT_S = 180
    C.DISTRESS_SHOW_S = 14
    V.distress_t = 0
    local distress_next = 0

    local function distress(me: string): string?
        local wait = distress_next - M.clock()
        if wait > 0 then
            return string.format("Des unites sont deja mobilisees. Reessayez dans %d s.", math.ceil(wait))
        end
        distress_next = M.clock() + C.DISTRESS_WAIT_S
        V.distress_t = C.DISTRESS_SHOW_S
        log("distress: 10-78")
        V.say({ "od_alarm", V.voice_pick("copy") })
        local s = M.stop()
        if s ~= nil and not s.foot and s.stage == "pursuit" then
            V.want_unit = "chase" -- the second chase car follows by itself
            if V.air_support == nil and not V.air_support_want then
                V.air_support_wait, V.air_support_want = 0, true
            end
        else
            V.request_backup(me, "assist")
            V.request_backup(me, "assist") -- waits in the queue of backup.luau until the first one is on the road
            if V.shootout ~= nil then
                V.request_backup(me, "swat")
            end
        end
        local ok, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", me)
        local ok_max, max = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", me)
        if ok and ok_max and type(hp) == "number" and type(max) == "number" and hp < max * 0.6 and V.scene == nil then
            V.want_service = "ems"
        end
        hint("CENTRAL", "10-78 recu. Toutes les unites disponibles convergent vers vous.", 7)
        return "10-78 transmis. Tenez bon."
    end

    -- ---------------------------------------------------------------------------
    -- GPS routes
    -- ---------------------------------------------------------------------------
    local function incident(): any -- { x, y, z } of what is going on now
        local s = M.stop()
        if s ~= nil then
            local x, y, z = pos(s.vehicle)
            return if x ~= nil then { x = x, y = y, z = z } else nil
        elseif V.shootout ~= nil then
            return V.shootout.search_point or V.shootout.place
        elseif V.scene ~= nil then
            return V.scene
        elseif V.respond ~= nil then
            return V.respond.place
        elseif V.bolo ~= nil then
            return V.bolo
        end
        return nil
    end

    local function route_to(p: any): string
        V.set_route(p.x, p.y, p.z or 0)
        return "Itineraire trace sur le GPS."
    end

    -- ---------------------------------------------------------------------------
    -- Radio pages
    -- ---------------------------------------------------------------------------
    V.central_titles = { plates = "FICHIER DES PLAQUES", units = "SITUATION DES UNITES", shift_orders = "CONSIGNES DE PATROUILLE",
        routes = "ITINERAIRES GPS", figures = "BILAN DU SERVICE" }
    V.central_parents = { plates = "central", units = "support", shift_orders = "duty", routes = "vehicle", figures = "duty" }

    local UNIT_NAMES: { [string]: string } = { assist = "Renfort de police", assist2 = "Renfort de police", assist3 = "Renfort de police",
        swat = "Renfort SWAT", chase = "Unite de poursuite", chase2 = "Unite de poursuite", chase3 = "Unite de poursuite",
        chase4 = "Unite de poursuite", chase5 = "Unite de poursuite", chase6 = "Unite de poursuite", lane = "Securiser la voie" }

    local function away(h: string?): string?
        local me = V.tick_me
        if me == nil or h == nil or not valid(h) then
            return nil
        end
        return V.fmt_dist(dist_between(me, h))
    end

    -- the most useful request of the moment, as a radio row
    local function advice(s: any, row: any): any
        local free = V.unit_refusal
        if s.offer then
            return row("Accepter l'appel", "accept", s.offer_title or "Un appel attend votre reponse.", true, nil, "CONSEIL")
        elseif s.pursuit then
            if free("chase") == nil then
                return row("Unites de poursuite (2)", "unit", "Mobiliser deux vehicules en poursuite.", true, "chase", "CONSEIL")
            elseif V.air_support == nil and not V.air_support_want then
                return row("Soutien aerien", "air", "Demander un helicoptere pour suivre le suspect.", true, nil, "CONSEIL")
            elseif V.roadblock == nil then
                return row("Barrage avec herses", "roadblock", "Installer un barrage sur la route du suspect.", true, "auto", "CONSEIL")
            end
        elseif V.shootout ~= nil and V.shootout.phase ~= "search" and free("swat") == nil then
            return row("Renfort SWAT", "unit", "Une unite tactique NOOSE vient en renfort.", true, "swat", "CONSEIL")
        elseif s.prisoners > 0 and not s.busy then
            return row("Transport de detenus", "transport", "Demander un vehicule de transport.", true, nil, "CONSEIL")
        elseif s.secure and free("lane") == nil then
            return row("Securiser la voie", "unit", "Proteger un controle sur la route.", true, "lane", "CONSEIL")
        elseif s.busy then
            local at = incident()
            if at ~= nil then
                return row("Rejoindre l'intervention", "route", "Tracer l'itineraire vers l'intervention en cours.", true, "incident", "CONSEIL")
            end
        elseif s.in_car and V.radar.tgt ~= nil and file_of(V.radar.tgt.h) == nil then
            return row("Verifier la plaque devant moi", "plate_check", "Le central consulte le fichier du vehicule devant vous.", true, nil, "CONSEIL")
        elseif not s.busy and V.bolo == nil then
            return row("Demander une intervention", "callout", "Demander un nouvel appel au central.", true, nil, "CONSEIL")
        end
        return row("Consignes de patrouille", "page", "Objectifs du service et primes.", true, "shift_orders")
    end

    -- radio.luau: extra lines for a page it already has (added to `list`), or a whole page of ours (returned)
    function V.central_rows(category: string, s: any, row: any, list: { any }?): { any }?
        if list ~= nil then
            if category == "root" then
                if s.duty then
                    table.insert(list, 1, advice(s, row))
                end
            elseif category == "central" then
                table.insert(list, row("Fichier des plaques", "page", "Verifier un vehicule sans l'arreter.", s.duty, "plates"))
                table.insert(list, row(if V.bolo ~= nil then "Abandonner la recherche" else "Avis de recherche", "bolo",
                    if V.bolo ~= nil then "Rendre la recherche au central." else "Retrouver un vehicule vole qui circule dans le secteur.",
                    s.duty and (V.bolo ~= nil or (not s.swat and not s.busy and not s.offer))))
            elseif category == "support" then
                table.insert(list, row("Situation des unites", "page", "Distance et statut des unites engagees.", s.duty, "units"))
                table.insert(list, row("Agent en detresse (10-78)", "distress", "Toutes les unites disponibles viennent a votre secours.", s.duty))
            elseif category == "duty" then
                table.insert(list, row("Consignes de patrouille", "page", "Objectifs du service et primes.", s.duty, "shift_orders"))
                table.insert(list, row("Bilan du service", "page", "Les chiffres du service en cours.", s.duty, "figures"))
            elseif category == "vehicle" then
                table.insert(list, row("Itineraires GPS", "page", "Commissariats et intervention en cours.", true, "routes"))
            elseif category == "settings" then
                table.insert(list, row("HUD discret en patrouille", "toggle", "Replier le HUD quand rien ne se passe.", true, "hud_quiet",
                    if V.hud_discreet then "ON" else "OFF"))
            end
            return nil
        end
        local out = {}
        if category == "plates" then
            local tg = V.radar.tgt
            table.insert(out, row("Verifier la plaque devant moi", "plate_check",
                if tg ~= nil then "Plaque " .. tg.plate .. ", droit devant." else "Placez-vous derriere un vehicule.", s.duty and tg ~= nil))
            for _, f in files do
                local name = f.plate .. (if f.name ~= nil then "  " .. f.name else "")
                table.insert(out, row(name, "plate_read", file_text(f), true, f.plate, verdict(f.rec)))
            end
        elseif category == "units" then
            for _, task in C.BACKUP_TASKS do
                local b = V.backups[task]
                if b ~= nil then
                    table.insert(out, row(UNIT_NAMES[task] or task, "unit_release", b.unit .. " : validez pour liberer cette unite.", true, task, away(b.car) or "EN ROUTE"))
                end
            end
            if V.air_support ~= nil then
                table.insert(out, row("Soutien aerien", "air_release", "Validez pour liberer cette unite.", true, nil, "SUR ZONE"))
            end
            if V.roadblock ~= nil then
                table.insert(out, row("Retirer le barrage", "roadblock_clear", "Retirer les herses et les equipements du barrage.", true))
            end
            if #out == 0 then
                table.insert(out, row("Aucune unite engagee", "none", "Demandez un renfort depuis la page precedente.", false))
            end
        elseif category == "shift_orders" then
            local all = orders()
            for i, o in all.list do
                local def = ORDERS[o.id]
                local done = o.done >= def.goal
                table.insert(out, row(def.text, "order", if done then "Consigne remplie." else "Prime : " .. def.xp .. " XP. Validez pour la suivre sur le HUD.",
                    s.duty and not done, i, if done then "FAIT" else string.format("%s%d / %d", if all.sel == i then "> " else "", o.done, def.goal)))
            end
        elseif category == "routes" then
            local me = V.tick_me
            local at = incident()
            table.insert(out, row("Intervention en cours", "route", "Tracer l'itineraire vers l'intervention en cours.", at ~= nil, "incident",
                if at ~= nil and me ~= nil then V.fmt_dist(V.place_dist(me, at)) else nil))
            local places = {}
            if me ~= nil then
                for i, st in M.stations() do
                    table.insert(places, { i = i, name = M.station_name(st), d = V.place_dist(me, st) })
                end
            end
            table.sort(places, function(a, b) return a.d < b.d end)
            for n, p in places do
                table.insert(out, row(p.name, "route", if n == 1 then "Le poste le plus proche." else "Tracer l'itineraire vers ce poste.", true, p.i, V.fmt_dist(p.d)))
            end
            table.insert(out, row("Effacer l'itineraire", "route", "Retirer le trace du GPS.", V.route ~= nil, "clear"))
        elseif category == "figures" then
            local sh = V.shift
            local function figure(name: string, value: string)
                table.insert(out, row(name, "none", "Les chiffres du service en cours.", true, name, value))
            end
            figure("Duree du service", string.format("%d MIN", math.floor((sh.secs or 0) / 60)))
            figure("Experience gagnee", string.format("%d XP", sh.xp))
            figure("Salaire du service", string.format("$%d", sh.pay))
            figure("Reputation", string.format("%d / 100", V.rep))
            figure("Arrestations", tostring(sh.arrests))
            figure("Contraventions", tostring(sh.citations))
            figure("Avertissements", tostring(sh.warnings))
            figure("Poursuites", tostring(sh.pursuits))
            figure("Affaires gagnees", tostring(sh.cases_ok))
            figure("Erreurs", tostring(sh.mistakes))
        else
            return nil
        end
        return out
    end

    -- main script, radio action: true = it was one of ours, and the note for the radio's screen
    function V.central_action(id: string, value: any, me: string): (boolean, string?)
        if id == "none" then
            return true, nil
        elseif id == "plate_check" then
            return true, check_plate(me)
        elseif id == "plate_read" then
            for _, f in files do
                if f.plate == value then
                    hint("CENTRAL", V.plate_text(f.rec), 8)
                    return true, file_text(f)
                end
            end
            return true, nil
        elseif id == "bolo" then
            return true, start_bolo(me)
        elseif id == "distress" then
            return true, distress(me)
        elseif id == "unit_release" then
            local b = V.backups[value]
            if b == nil then
                return true, "Cette unite est deja partie."
            end
            V.release_backup("code 4", false, b)
            return true, "Unite liberee."
        elseif id == "air_release" then
            V.clear_air_support(me)
            return true, "Unite liberee."
        elseif id == "order" then
            local all = orders()
            if all.list[value] ~= nil then
                all.sel = value
                store.set("shift_orders", all)
            end
            return true, "Consigne suivie sur le HUD."
        elseif id == "route" then
            if value == "clear" then
                V.clear_route()
                return true, "Itineraire efface."
            end
            local at = if value == "incident" then incident() else M.stations()[value]
            return true, if at ~= nil then route_to(at) else "Aucune intervention en cours."
        elseif id == "toggle" and value == "hud_quiet" then
            V.hud_discreet = not V.hud_discreet
            store.set("hud_discreet", V.hud_discreet)
            return true, "Parametre enregistre."
        end
        return false, nil
    end

    -- ---------------------------------------------------------------------------
    -- Every tick on duty, and the end of the shift
    -- ---------------------------------------------------------------------------
    function V.update_central(me: string, dt: number)
        V.distress_t = math.max(0, V.distress_t - dt)
        if asked ~= nil then
            asked.t -= dt
            if asked.t <= 0 then
                answer_plate()
            end
        end
        if flagged ~= nil then
            flagged.t += dt
            local s = M.stop()
            if not valid(flagged.veh) or s ~= nil or flagged.t > 90 or dist_between(me, flagged.veh) > 300 then
                drop_flag()
            else
                M.move_blip(flagged.blip, flagged.veh)
            end
        end
        update_bolo(me, dt)
    end

    function V.central_off()
        asked = nil
        table.clear(files)
        drop_flag()
        V.clear_bolo(nil)
        V.distress_t = 0
    end
end

-- Leonida Dispatch, service militaire : le deroulement des missions.
-- Une mission = un identifiant du catalogue et deux fonctions : start (quand l'appareil est en vol) et tick (chaque image).
-- m.status / m.sub / m.goal alimentent le HUD ; X.finish est la seule sortie, avec le nettoyage.
return function(M: any)
    local V: any, call, valid, pos, log = M.V, M.call, M.valid, M.pos, M.log
    local K, A, W, D = M.K, M.A, M.W, M.D
    local X: any = { cur = nil, fade = nil }
    local run: any = {}
    local sqrt, sin, cos, max, min = math.sqrt, math.sin, math.cos, math.max, math.min
    local tell, rand, rand_int, pick = M.tell, M.rand, M.rand_int, M.pick
    local P = { x = 0, y = 0, z = 0, h = 0, v = 0, up = 0 } -- l'appareil du joueur, relu a chaque image

    local function flat(ax: number, ay: number, bx: number, by: number): number
        return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
    end
    local function far_of(e: any): number -- distance joueur - acteur
        local x, y, z = pos(e.h)
        if x == nil then return math.huge end
        return sqrt((x - P.x) ^ 2 + (y - P.y) ^ 2 + (z - P.z) ^ 2)
    end
    local function range(lo: number, hi: number): number
        return lo + rand() * (hi - lo)
    end

    -- un point a cette distance du joueur, plutot vers le milieu de la carte pour ne pas partir au large
    local function away(d: number, spread: number): (number, number)
        local h = A.heading_to(-4600 - P.x, -1200 - P.y) + range(-spread, spread)
        return math.clamp(P.x - sin(h) * d, -9400, 3200), math.clamp(P.y + cos(h) * d, -8000, 7800)
    end

    local function nearest(list: { any }, x: number, y: number, floor_d: number?): any
        local best, best_d = nil, math.huge
        for _, p in list do
            local d = flat(p.x, p.y, x, y)
            if d < best_d and d >= (floor_d or 0) then best, best_d = p, d end
        end
        return best or list[1]
    end

    -- un lieu a distance raisonnable, pas celui de la derniere fois
    local last_place: any = nil
    local function place_in(list: { any }, lo: number, hi: number): any
        local good = {}
        for _, p in list do
            local d = flat(p.x, p.y, P.x, P.y)
            if d >= lo and d <= hi and p ~= last_place then table.insert(good, p) end
        end
        local p = if #good > 0 then pick(good) else nearest(list, P.x, P.y, lo)
        last_place = p
        return p
    end

    local function lost_contact(m: any)
        m.missed = (m.missed or 0) + 1
    end

    local function air(m: any, o: any, on_ready: any?)
        o.air, o.owner = true, m
        o.h_rad = o.h_rad or A.heading_to((o.to or K.AIRPORT).x - o.x, (o.to or K.AIRPORT).y - o.y)
        o.on_fail = function() lost_contact(m) end
        o.on_ready = function(e)
            e.hp, e.evade = o.hp or 1, o.evade
            e.fly.turn, e.fly.bank = o.turn or 0.16, o.bank or 0.45
            e.fly.want_v = o.speed or 60
            A.blip(e, if e.hostile then M.RED else M.YELLOW)
            if on_ready ~= nil then on_ready(e) end
        end
        A.request(o)
    end

    -- ---------------------------------------------------------------------------
    -- Depart, fin
    -- ---------------------------------------------------------------------------
    function X.start(def: any)
        X.drop_fade()
        W.calm()
        X.cur = { def = def, t = 0, away_t = 0, phase = "decollage", status = "Decollez pour commencer la mission", step = 2 }
        log("military: mission " .. def.id)
    end

    function X.drop_fade() -- ce qui reste de la mission precedente
        if X.fade ~= nil then
            A.clear(X.fade.m)
            X.fade = nil
        end
    end

    -- ok : true reussie, false echec, nil annulee (ni gain ni perte)
    function X.finish(ok: boolean?, text: string, factor: number?)
        local m = X.cur
        if m == nil then return end
        X.cur = nil
        D.stop()
        W.calm()
        for _, e in A.of(m) do
            if e.blip ~= nil then M.remove_blip(e.blip); e.blip = nil end
            e.hostile = false
        end
        M.clear_route()
        X.fade = { m = m, t = if ok then 14 else 9 } -- l'avion finit son approche, l'epave tombe
        log("military: mission " .. m.def.id .. " over, " .. (if ok == nil then "cancelled" elseif ok then "success" else "failure"))
        M.over(m.def, ok, text, factor or 1, m.kills or 0)
    end

    -- fin de service, mort du joueur : tout de suite et sans bruit
    function X.clear()
        local m = X.cur
        X.cur = nil
        D.stop()
        W.calm()
        if m ~= nil then
            A.clear(m)
            M.clear_route()
        end
        X.drop_fade()
    end

    local function goal(m: any, x: number, y: number, z: number, name: string?)
        m.goal = { x = x, y = y, z = z, name = name }
        if m.route == nil or flat(m.route.x, m.route.y, x, y) > 400 then
            m.route = { x = x, y = y }
            M.set_route(x, y, z)
        end
    end
    local function follow(m: any, e: any) -- la fleche suit l'acteur, sans refaire l'itineraire a chaque image
        local x, y, z = pos(e.h)
        if x ~= nil then m.goal = { x = x, y = y, z = z, e = e } end
    end

    local function alive_of(m: any): { any }
        local out = {}
        for _, e in A.of(m) do
            if A.alive(e) then table.insert(out, e) end
        end
        return out
    end
    local function hostiles(m: any): number
        local n = 0
        for _, e in A.of(m) do
            if e.hostile and A.alive(e) then n += 1 end
        end
        return n
    end
    local function downed(m: any, e: any)
        if not e.lost then m.kills = (m.kills or 0) + 1 end
    end

    -- la mission ne peut plus avoir lieu : aucun acteur n'est venu
    local function gave_up(m: any): boolean
        if (m.missed or 0) > 0 and not A.busy(m) and #alive_of(m) == 0 and (m.kills or 0) == 0 then
            X.finish(nil, "Contact perdu au radar. Mission annulee, sans penalite.")
            return true
        end
        return false
    end

    -- un appareil qui s'esquive : il change de cap toutes les deux ou trois secondes, en gardant le joueur derriere lui
    local function dodge(e: any, dt: number, speed: number, low: number, high: number)
        e.dodge_t = (e.dodge_t or 0) - dt
        local f = e.fly
        f.turn, f.bank, f.climb = 0.62, 1.15, 26
        if e.dodge_t <= 0 then
            e.dodge_t = range(1.8, 3.4)
            local flee = A.heading_to(f.x - P.x, f.y - P.y)
            f.want_h = A.angle(flee + range(-1.3, 1.3))
            if f.x < -9200 or f.x > 3400 or f.y < -8200 or f.y > 8000 then f.want_h = A.heading_to(-4600 - f.x, -1200 - f.y) end
            f.want_z = range(low, high)
            f.want_v = speed * (if far_of(e) > 1400 then 0.72 else 1)
        end
    end
    -- il tire de temps en temps, jamais a bout portant
    local function shoot_back(e: any, dt: number, every: number)
        e.fire_t = (e.fire_t or range(9, 15)) - dt
        if e.fire_t <= 0 then
            local d = far_of(e)
            if d > 350 and d < 2400 and P.up > 25 then
                local x, y, z = pos(e.h)
                if x ~= nil then W.threat(x, y, z, e) end
            end
            e.fire_t = every * range(0.8, 1.3)
        end
    end

    -- ---------------------------------------------------------------------------
    -- Avion de ligne detourne / silencieux
    -- ---------------------------------------------------------------------------
    local LINERS = { { K.MODEL.airliner, 45 }, { K.MODEL.airliner2, 45 }, { K.MODEL.liner_small, 30 } }

    local function liner(m: any, hp: number)
        local x, y = away(2300, 0.7)
        local model = pick(LINERS)
        air(m, { model = model[1], ped_model = K.PED.airline, label = "Vol " .. rand_int(110, 989), x = x, y = y, z = max(P.z + 40, 420),
            speed = 62, hp = hp }, function(e) m.e = e end)
        m.phase, m.step = "join", 2
        m.status = "Rejoignez l'avion de ligne"
        m.goal = { x = x, y = y, z = 420 }
        M.set_route(x, y, 420)
    end

    -- l'avion attend un peu le joueur, et ne quitte pas la carte
    local function cruise(e: any)
        local d = far_of(e)
        e.fly.want_v = if d > 1800 then 42 elseif d > 900 then 54 else 66
        if e.way == nil or A.aim(e, e.way.x, e.way.y) < 500 then
            e.way = place_in(K.POINTS, 2500, 9000)
        end
    end

    local function home(m: any, text: string)
        m.phase, m.step = "escort", 4
        m.status = "Escortez l'avion jusqu'a l'aeroport"
        m.sub = K.AIRPORT.name
        m.e.fly.wag = 4
        tell("CONTROLE AERIEN", text, "mil_escort")
        M.set_route(K.AIRPORT.x, K.AIRPORT.y, K.AIRPORT.z)
    end

    local function assault(m: any, text: string)
        local e = m.e
        D.stop()
        local ex, ey = pos(e.h)
        m.prey = nearest(K.STRIKES, ex or P.x, ey or P.y, 1800)
        m.phase, m.step, m.alert = "assault", 4, "TIR AUTORISE"
        e.hostile = true
        e.fly.turn, e.fly.want_v = 0.24, 74
        A.blip(e, M.RED)
        m.status = "Abattez l'avion avant qu'il n'atteigne sa cible"
        tell("ETAT-MAJOR", text, "mil_authorized")
    end

    local function liner_tick(m: any, me: string, plane: string, dt: number)
        local e = m.e
        if e == nil then return end
        if e.dead then
            if m.phase == "assault" then
                m.kills = 1
                X.finish(true, "Menace neutralisee. Vous avez evite le pire.", 1.25)
            elseif e.lost then
                X.finish(nil, "Contact perdu au radar. Mission annulee, sans penalite.")
            else
                X.finish(false, "L'avion de ligne est perdu avec ses passagers.")
            end
            return
        end
        follow(m, e)
        local d = far_of(e)
        if m.phase ~= "assault" then
            m.check = (m.check or 0) - dt
            if m.check <= 0 then
                m.check = 0.3
                if W.shot_at(e, me, plane) then
                    X.finish(false, "Vous avez tire sur un avion civil sans autorisation.", 1.5)
                    return
                end
            end
        end
        if m.phase == "join" then
            cruise(e)
            if d < 750 then
                m.phase, m.step = "talk", 3
                m.status = "Repondez par radio et restez pres de l'avion"
                m.talk(m)
            end
        elseif m.phase == "talk" then
            cruise(e)
            D.update(dt, d > 2600)
            m.sub = if d > 2600 then "Trop loin : la radio ne passe plus" else nil
        elseif m.phase == "escort" then
            local left = A.aim(e, K.AIRPORT.x, K.AIRPORT.y, if m.near then 90 else 320, if d > 1700 then 48 elseif m.near then 58 else 88)
            m.near = left < 1700
            if m.relapse ~= nil and left < m.relapse then
                m.relapse = nil
                assault(m, "Un second pirate a repris les commandes ! Tir autorise.")
            elseif left < 750 then
                call("VEHICLE::CONTROL_LANDING_GEAR", "h,i32->", e.h, 0) -- 0 = sortir le train
                e.fly.want_z = K.AIRPORT.z + 25
                X.finish(true, "L'avion se pose sous votre escorte. Tout le monde est sauf.", 1.2)
            end
        elseif m.phase == "assault" then
            local prey = m.prey
            local left = A.aim(e, prey.x, prey.y)
            e.fly.want_z = if left < 1600 then prey.z else max(e.fly.want_z, 260)
            e.fly.climb = if left < 1600 then 32 else 12
            m.sub = "Cible : " .. prey.name
            m.left = left
            if left < 160 then
                W.boom(nil, e.fly.x, e.fly.y, e.fly.z, 6, 0, 0.8)
                A.remove(e)
                X.finish(false, "L'avion a frappe " .. prey.name .. ".", 1.4)
            end
        elseif m.phase == "drift" then -- personne aux commandes : il descend vers la mer
            e.fly.want_z, e.fly.climb = 0, 9
            if e.fly.z < 25 then
                W.boom(nil, e.fly.x, e.fly.y, e.fly.z, 6, 0, 0.8)
                X.finish(false, "L'avion s'est abime en mer.")
            end
        end
    end

    local function negotiate(m: any)
        local rounds = D.hijack()
        D.start({ who = "PIRATE", rounds = rounds, score = rand_int(38, 50), on_end = function(score: number)
            if score >= 62 or (score >= 44 and rand() < 0.5) then
                if rand() < 0.18 then m.relapse = 2600 end
                home(m, "Les pirates se rendent. Escortez l'avion jusqu'a la piste.")
            else
                assault(m, "Les negociations ont echoue. Vous avez l'ordre d'abattre l'avion.")
            end
        end })
    end

    run.hijack = {
        start = function(m)
            m.talk = negotiate
            liner(m, 2)
            tell("CONTROLE AERIEN", "Des hommes armes ont pris le cockpit. Approchez-vous sans tirer.", "mil_hijack")
        end,
        tick = liner_tick,
    }

    local SILENT = {
        function(m: any) -- panne radio
            D.start({ who = "CONTROLE AERIEN", score = 45, rounds = {
                { ask = "Aucune reponse de l'avion. Attirez son attention.", options = {
                    { text = "Je me place a gauche et je bats des ailes.", gain = 25 },
                    { text = "Je passe sur la frequence de detresse.", gain = 12 },
                    { text = "Je tire une salve devant son nez.", gain = -20 } } },
                { ask = "Le pilote vous voit. Il montre son casque et secoue la tete.", options = {
                    { text = "Panne radio. Je lui fais signe de me suivre.", gain = 25 },
                    { text = "Il refuse d'obeir. Je demande l'autorisation de tir.", gain = -25 },
                    { text = "Je continue d'appeler sur toutes les frequences.", gain = -5 } } },
            }, on_end = function(score: number)
                m.e.fly.wag = 5
                if score >= 40 then
                    home(m, "Il bat des ailes : il a compris. Guidez-le jusqu'a la piste.")
                else
                    X.finish(false, "Le pilote a pris peur et a quitte la zone. Le controle reprend l'affaire.", 0.6)
                end
            end })
        end,
        function(m: any) -- pilotes inconscients
            D.start({ who = "PASSAGER", score = 40, rounds = {
                { ask = "Allo ? Je suis passager ! Les deux pilotes sont inconscients !", options = {
                    { text = "Restez calme. Enclenchez le bouton marque AP.", gain = 18, reply = "Une lumiere verte s'allume. On vole droit !" },
                    { text = "Poussez le manche vers l'avant.", gain = -22, reply = "On plonge ! On plonge ! ... C'est bon, on remonte." },
                    { text = "Coupez les moteurs, vous planerez.", gain = -28, reply = "Vous etes fou ? Tout s'eteint ! ... Ca redemarre." } } },
                { ask = "Il y a trois molettes : CAP, VIT et ALT. Je touche a quoi ?", options = {
                    { text = "Tournez CAP jusqu'a me voir droit devant.", gain = 18, reply = "Je vous vois ! Vous etes juste devant nous !" },
                    { text = "Mettez VIT au minimum.", gain = -18, reply = "Une alarme crie DECROCHAGE ! Je remets comme avant !" },
                    { text = "Ne touchez a rien et attendez.", gain = -6, reply = "Attendre quoi ? On s'eloigne de la cote !" } } },
                { ask = "Je vois la piste au loin. Et maintenant ?", options = {
                    { text = "Baissez ALT doucement et abaissez le levier du train.", gain = 18, reply = "Le levier est en bas. Trois voyants verts !" },
                    { text = "Montez, vous etes trop bas.", gain = -12, reply = "Mais la piste va passer sous nous !" },
                    { text = "Sautez avec un gilet de sauvetage.", gain = -25, reply = "C'est une blague ? Il y a cent personnes ici !" } } },
            }, on_end = function(score: number)
                if score >= 45 then
                    home(m, "Le passager tient le cap. Restez a ses cotes jusqu'a la piste.")
                else
                    m.phase, m.step = "drift", 4
                    m.status = "L'avion perd de l'altitude"
                    tell("CONTROLE AERIEN", "L'avion descend vers la mer. Nous le perdons.")
                end
            end })
        end,
        function(m: any) -- detournement cache
            D.start({ who = "PILOTE DE LIGNE", score = 45, rounds = {
                { ask = "Ici le vol de ligne. Tout va bien a bord. Tout va... tres bien.", options = {
                    { text = "Confirmez que vous affichez le code 7500.", gain = 30, reply = "Affirmatif... sept, cinq, zero, zero." },
                    { text = "Pourquoi avoir coupe votre radio ?", gain = 8, reply = "Un probleme de... de cafe. Oui, de cafe." },
                    { text = "Bien recu. Bon vol, je vous laisse.", gain = -35, reply = "Attendez, ne partez pas !" } } },
            }, on_end = function(score: number)
                if score >= 50 then
                    tell("CONTROLE AERIEN", "Code 7500 : c'est un detournement. Negociez.", "mil_hijack")
                    negotiate(m)
                else
                    assault(m, "L'avion change de cap et accelere vers la ville. Tir autorise.")
                end
            end })
        end,
    }
    run.silent = {
        start = function(m)
            m.talk = pick(SILENT)
            liner(m, 2)
            tell("CONTROLE AERIEN", "Un avion de ligne ne repond plus. Allez voir ce qui se passe.", "mil_silent")
        end,
        tick = liner_tick,
    }

    -- ---------------------------------------------------------------------------
    -- Aeronef non identifie
    -- ---------------------------------------------------------------------------
    run.unknown = {
        start = function(m)
            local x, y = away(1700, 0.9)
            m.bad = rand() < 0.55
            air(m, { model = pick({ K.MODEL.mammatus, K.MODEL.mallard, K.MODEL.dodo }), ped_model = K.PED.gang, label = "Aeronef inconnu",
                x = x, y = y, z = max(P.z, 240), speed = 46, turn = 0.25, to = K.BASE }, function(e) m.e = e end)
            m.phase, m.status = "join", "Identifiez l'appareil inconnu"
            goal(m, x, y, 240)
            tell("CONTROLE AERIEN", "Echo inconnu dans l'espace militaire. Allez l'identifier.", "mil_unknown")
        end,
        tick = function(m, me, plane, dt)
            local e = m.e
            if e == nil then return end
            if e.dead then
                if e.lost then X.finish(nil, "Contact perdu au radar. Mission annulee, sans penalite.")
                elseif m.phase == "chase" then X.finish(true, "Le trafiquant est abattu. La cargaison est au fond de l'eau.")
                else X.finish(false, "Vous avez abattu un appareil sans sommation.", 1.4) end
                return
            end
            follow(m, e)
            local d = far_of(e)
            if m.phase == "join" then
                A.aim(e, K.BASE.x, K.BASE.y, nil, if d > 1500 then 36 else 48)
                if d < 480 then
                    m.phase, m.step, m.status = "talk", 3, "Interrogez le pilote par radio"
                    local rounds = if m.bad then {
                        { ask = "Euh, bonjour l'armee. Je livre des... des fleurs.", options = {
                            { text = "Annoncez votre plan de vol.", gain = -10, reply = "Mon plan ? Il est tombe par la fenetre." },
                            { text = "Suivez-moi vers l'aeroport pour un controle.", gain = -20, reply = "Un controle ? Non, non, je suis presse !" },
                            { text = "Ouvrez votre soute, je regarde.", gain = -15, reply = "Vous rigolez ? ... Il ne rigole pas." } } },
                    } else {
                        { ask = "Oh la vache, un avion de chasse ! Cherie, prends une photo !", options = {
                            { text = "Vous etes en zone militaire. Faites demi-tour.", gain = 30, reply = "Pardon ! Mon GPS disait tout droit !" },
                            { text = "Souriez, et prenez le cap nord.", gain = 30, reply = "Merci ! Vous etes geniaux !" },
                            { text = "Derniere sommation avant tir !", gain = 5, reply = "Au secours ! On part, on part !" } } },
                    }
                    D.start({ who = "PILOTE CIVIL", rounds = rounds, score = 50, on_end = function()
                        if m.bad then
                            m.phase, m.step, m.alert = "chase", 4, "TIR AUTORISE"
                            m.status = "Le trafiquant fuit : abattez-le"
                            e.hostile, e.evade = true, 0.1
                            A.blip(e, M.RED)
                            tell("ETAT-MAJOR", "C'est un trafiquant connu. Tir autorise.", "mil_authorized")
                        else
                            m.phase, m.step, m.t2 = "leave", 4, 25
                            m.status = "Raccompagnez l'avion hors de la zone"
                        end
                    end })
                end
            elseif m.phase == "talk" then
                A.aim(e, K.BASE.x, K.BASE.y, nil, 44)
                D.update(dt, d > 1800)
            elseif m.phase == "leave" then
                A.aim(e, K.AIRPORT.x, K.AIRPORT.y, 260, 50)
                m.check = (m.check or 0) - dt
                if m.check <= 0 then
                    m.check = 0.3
                    if W.shot_at(e, me, plane) then X.finish(false, "Vous avez tire sur un touriste.", 1.4); return end
                end
                if d < 1200 then m.t2 -= dt end
                m.sub = string.format("Restez pres de lui : %d s", math.ceil(max(m.t2, 0)))
                if m.t2 <= 0 then X.finish(true, "Le touriste rentre chez lui avec une belle histoire.") end
            else
                dodge(e, dt, 62, 60, 260)
                if d > 5200 then X.finish(false, "Le trafiquant s'est echappe.", 0.6) end
            end
        end,
    }

    -- ---------------------------------------------------------------------------
    -- Zone a bombarder
    -- ---------------------------------------------------------------------------
    run.strike = {
        start = function(m)
            local zone = place_in(K.ZONES, 1500, 7000)
            m.zone, m.points = zone, {}
            local turn = range(0, 2)
            for i = 1, 3 do
                local a = turn + i * 2.09
                table.insert(m.points, { x = zone.x + cos(a) * 58, y = zone.y + sin(a) * 58, z = zone.z, label = "Objectif " .. i })
            end
            W.points, W.floor = m.points, zone.z
            W.on_impact = function(x: number, y: number)
                for _, p in m.points do
                    if not p.done and flat(p.x, p.y, x, y) < 45 then
                        p.done = true
                        m.kills = (m.kills or 0) + 1
                        tell("OBSERVATEUR", "Coup au but ! Objectif detruit.", "mil_hit")
                    end
                end
            end
            m.phase, m.step, m.sam = "go", 3, rand() < 0.6
            m.status = "Alignez le repere d'impact sur un objectif, puis larguez"
            goal(m, zone.x, zone.y, zone.z, zone.name)
            tell("ETAT-MAJOR", "Le camp est evacue. Rasez les trois objectifs.", "mil_strike")
        end,
        tick = function(m, _me, _plane, dt)
            local left = 0
            for _, p in m.points do
                if not p.done then left += 1 end
            end
            local d = flat(P.x, P.y, m.zone.x, m.zone.y)
            m.sub = string.format("%s  ·  %d / 3", if V.locale ~= nil then V.locale.text(m.zone.name) else m.zone.name, 3 - left)
            m.markers = m.points
            if left == 0 then
                X.finish(true, "Zone neutralisee. Toutes les cibles sont detruites.", 1.1)
                return
            end
            if not m.dressed and d < 850 then -- de vrais camions a detruire, si le sol est charge
                m.dressed = true
                local g = V.ground_z(m.zone.x, m.zone.y, m.zone.z + 40)
                if g ~= nil then W.floor = g end
                for _, p in m.points do
                    local gz = V.ground_z(p.x, p.y, m.zone.z + 40)
                    if gz ~= nil then
                        p.z = gz
                        A.request({ model = pick({ K.MODEL.truck, K.MODEL.mesa }), x = p.x, y = p.y, z = gz + 1.1, h_rad = range(0, 6), hold = true,
                            label = "Vehicule du camp", owner = m })
                    end
                end
            end
            if m.sam and d < 2200 and P.up > 60 then
                m.sam_t = (m.sam_t or 6) - dt
                if m.sam_t <= 0 then
                    m.sam_t = range(16, 26)
                    W.threat(m.zone.x, m.zone.y, m.zone.z + 5)
                end
            end
            if W.bombs <= 0 and W.missiles <= 0 and #W.drops == 0 and #W.shots == 0 and not m.dry then
                m.dry = true
                tell("ETAT-MAJOR", "Soute vide. Rearmez-vous a la base et revenez.")
            end
        end,
    }

    -- ---------------------------------------------------------------------------
    -- Cibles au sol et en mer : creees quand le joueur approche, le monde n'existe pas plus loin
    -- ---------------------------------------------------------------------------
    local function ground(m: any, place: any, list: { any }, still: boolean?)
        m.place, m.list, m.still = place, list, still
        goal(m, place.x, place.y, place.z, place.name)
        m.sub = place.name
    end

    local function ground_tick(m: any, dt: number): boolean -- true quand les cibles sont demandees
        if m.asked then return true end
        m.poll = (m.poll or 0) - dt
        local d = flat(P.x, P.y, m.place.x, m.place.y)
        if d > 950 or m.poll > 0 then return false end
        m.poll = 0.5
        local n = V.park_road_node(m.place.x, m.place.y, m.place.z)
        local x, y, z, h
        if n ~= nil then
            x, y, z, h = n[1], n[2], n[3], math.rad(n[4])
        elseif d < 450 then
            x, y, h = m.place.x, m.place.y, range(0, 6)
            z = V.ground_z(x, y, m.place.z + 6) or m.place.z
        else
            return false
        end
        m.asked = true
        for i, o in m.list do
            local back = (i - 1) * 15
            local cx, cy = x + sin(h) * back, y - cos(h) * back
            local cz = V.ground_z(cx, cy, z + 4) or z
            A.request({ model = o.model, ped_model = K.PED.gang, label = o.label, hostile = true, owner = m, x = cx, y = cy, z = cz + 1.2, h_rad = h,
                hold = m.still, on_fail = function() lost_contact(m) end, on_ready = function(e)
                    e.hp, e.on_dead = o.hp or 1, function(dead) downed(m, dead) end
                    A.blip(e, M.RED)
                    if not m.still and e.ped ~= nil then
                        V.keep_driver(e.ped, true)
                        V.ai("mil", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", e.ped, e.h, o.speed or 14.0, 786603, false)
                    end
                end })
        end
        return true
    end

    -- la plus proche cible encore debout sert de repere
    local function chase_nearest(m: any)
        local best, best_d = nil, math.huge
        for _, e in alive_of(m) do
            if e.hostile then
                local d = far_of(e)
                if d < best_d then best, best_d = e, d end
            end
        end
        if best ~= nil then follow(m, best) end
    end

    local function ground_mission(o: any): any
        return {
            start = function(m)
                ground(m, place_in(K.ROADS, 1200, 6500), o.list(), o.still)
                m.phase, m.step, m.status = "go", 2, o.go
                tell(o.who, o.brief, o.voice)
            end,
            tick = function(m, _me, _plane, dt)
                if not ground_tick(m, dt) then return end
                if gave_up(m) then return end
                local left = hostiles(m)
                if A.busy(m) then return end
                m.step, m.alert = 4, "TIR AUTORISE"
                m.status = o.fight
                m.sub = string.format("%s  ·  %d / %d", m.place.name, #m.list - left, #m.list)
                chase_nearest(m)
                if o.sam ~= nil then
                    for _, e in alive_of(m) do
                        if e.hostile then shoot_back(e, dt, o.sam); break end
                    end
                end
                if left == 0 then
                    X.finish(true, o.done, if (m.kills or 0) >= #m.list then 1 else 0.7)
                end
            end,
        }
    end

    run.tank = ground_mission({ who = "ETAT-MAJOR", brief = "Un char et un blinde ont quitte la base sans ordre. Arretez-les.", voice = "mil_tank",
        go = "Rejoignez la derniere position des blindes", fight = "Detruisez les blindes voles", done = "Les blindes voles sont hors d'usage.", sam = 26,
        list = function() return { { model = K.MODEL.tank, label = "Char vole", hp = 2, speed = 9.0 }, { model = K.MODEL.apc, label = "Blinde vole", speed = 13.0 } } end })
    run.convoy = ground_mission({ who = "RENSEIGNEMENT", brief = "Trois vehicules transportent nos missiles voles. Detruisez le convoi.", voice = "mil_convoy",
        go = "Interceptez le convoi sur la route", fight = "Detruisez les vehicules du convoi", done = "Le convoi n'ira pas plus loin.", sam = 22,
        list = function() return { { model = K.MODEL.mesa, label = "Escorte", speed = 17.0 }, { model = K.MODEL.truck, label = "Camion", speed = 16.0 },
            { model = K.MODEL.packer, label = "Porteur", speed = 16.0 } } end })
    run.support = ground_mission({ who = "EQUIPE AU SOL", brief = "On est encercles ! Des vehicules armes nous bloquent, faites vite !", voice = "mil_support",
        go = "Rejoignez l'equipe au sol", fight = "Detruisez les vehicules autour de l'equipe", done = "La voie est libre. L'equipe au sol vous dit merci.",
        still = true, sam = 24,
        list = function() return { { model = K.MODEL.mesa, label = "Vehicule arme" }, { model = K.MODEL.ridgway, label = "Vehicule arme" },
            { model = K.MODEL.mesa, label = "Vehicule arme" } } end })

    local function sea_spawn(m: any, o: any, i: number)
        local x, y = m.place.x + (i - 1) * 24, m.place.y + (i - 1) * 14
        o.owner, o.x, o.y, o.z = m, x, y, m.place.z
        o.h_rad = A.heading_to(K.BASE.x - x, K.BASE.y - y)
        o.on_fail = function() lost_contact(m) end
        A.request(o)
    end

    run.boats = {
        start = function(m)
            m.place = place_in(K.SEA, 900, 6000)
            goal(m, m.place.x, m.place.y, m.place.z, m.place.name)
            m.phase, m.status, m.sub = "go", "Interceptez les vedettes au large", m.place.name
            tell("GARDE-COTES", "Trois vedettes armees foncent vers la base. Coulez-les.", "mil_boats")
        end,
        tick = function(m, _me, _plane, dt)
            if not m.asked then
                if flat(P.x, P.y, m.place.x, m.place.y) > 900 then return end
                m.asked = true
                for i, model in { K.MODEL.jetmax, K.MODEL.squalo, K.MODEL.dinghy } do
                    sea_spawn(m, { model = model, ped_model = K.PED.gang, label = "Vedette", hostile = true, on_ready = function(e)
                        e.on_dead = function(dead) downed(m, dead) end
                        A.blip(e, M.RED)
                    end }, i)
                end
                return
            end
            if gave_up(m) then return end
            for _, e in alive_of(m) do
                local left = A.sail(e, K.BASE.x, K.BASE.y, 19, dt)
                if left < 620 then
                    X.finish(false, "Une vedette a atteint la base.")
                    return
                end
            end
            if A.busy(m) then return end
            local left = hostiles(m)
            m.step, m.alert, m.status = 4, "TIR AUTORISE", "Coulez les vedettes avant la cote"
            m.sub = string.format("%d / 3", 3 - left)
            chase_nearest(m)
            if left == 0 then X.finish(true, "Les vedettes sont par le fond. La base est en securite.") end
        end,
    }

    run.coast = {
        start = function(m)
            m.place = place_in(K.SEA, 700, 6000)
            m.bad = rand() < 0.5
            goal(m, m.place.x, m.place.y, m.place.z, m.place.name)
            m.phase, m.status, m.sub = "go", "Approchez-vous du bateau suspect", m.place.name
            tell("GARDE-COTES", "Un bateau traine pres de la base sans s'identifier.", "mil_coast")
        end,
        tick = function(m, me, plane, dt)
            if not m.asked then
                if flat(P.x, P.y, m.place.x, m.place.y) > 850 then return end
                m.asked = true
                sea_spawn(m, { model = pick({ K.MODEL.squalo, K.MODEL.dinghy }), ped_model = K.PED.gang, label = "Bateau suspect",
                    on_ready = function(e) m.e = e; A.blip(e, M.YELLOW) end }, 1)
                return
            end
            if gave_up(m) then return end
            local e = m.e
            if e == nil then return end
            if e.dead then
                if m.phase == "flee" then X.finish(true, "Le bateau est neutralise.", 0.9)
                elseif e.lost then X.finish(nil, "Contact perdu au radar. Mission annulee, sans penalite.")
                else X.finish(false, "Vous avez coule un bateau pendant un controle.", 1.4) end
                return
            end
            follow(m, e)
            local d = far_of(e)
            if m.phase == "go" then
                A.sail(e, K.BASE.x, K.BASE.y, 4, dt)
                if d < 160 then
                    m.phase, m.step, m.status = "talk", 3, "Interrogez l'equipage par haut-parleur"
                    D.start({ who = "SKIPPER", score = 50, rounds = { if m.bad then
                        { ask = "Y a rien a voir ici ! Je peche, c'est tout !", options = {
                            { text = "Montrez vos prises a la camera.", gain = -10, reply = "Mes prises ? Euh... elles sont timides." },
                            { text = "Coupez le moteur et levez les mains.", gain = -10, reply = "Jamais ! Accroche-toi, Ricky !" },
                            { text = "Que contiennent les barils a l'arriere ?", gain = -10, reply = "Quels barils ? ... Ricky, demarre !" } } }
                        else
                        { ask = "Bonjour l'helico ! On est en panne depuis deux heures.", options = {
                            { text = "Je vous envoie une remorque des garde-cotes.", gain = 30, reply = "Vous nous sauvez la vie !" },
                            { text = "Combien de personnes a bord ?", gain = 25, reply = "Trois, et un chien. Le chien va bien." },
                            { text = "Vous etes trop pres d'une base. Partez a la rame.", gain = 10, reply = "A la rame ? Bon... d'accord." } } } },
                        on_end = function()
                            if m.bad then
                                m.phase, m.step, m.t2 = "flee", 4, 40
                                m.status = "Le bateau fuit : gardez le contact ou coulez-le"
                                m.alert = "TIR AUTORISE"
                                e.hostile = true
                                A.blip(e, M.RED)
                                tell("GARDE-COTES", "Il fuit ! Gardez-le en vue, nos vedettes arrivent.")
                            else
                                X.finish(true, "Tout est en ordre. Les garde-cotes s'occupent d'eux.")
                            end
                        end })
                end
            elseif m.phase == "talk" then
                A.sail(e, K.BASE.x, K.BASE.y, 1, dt)
                D.update(dt, d > 500)
            else
                A.sail(e, K.SEA[1].x - 400, m.place.y - 3000, 21, dt) -- plein sud-ouest, vers le large
                if d < 450 then m.t2 -= dt end
                m.sub = string.format("Contact visuel : %d s", math.ceil(max(m.t2, 0)))
                if m.t2 <= 0 then X.finish(true, "Les garde-cotes prennent le relais. Beau pilotage.") end
                if d > 2500 then X.finish(false, "Le bateau a disparu.", 0.6) end
            end
            local _ = me, plane
        end,
    }

    -- ---------------------------------------------------------------------------
    -- Combat aerien
    -- ---------------------------------------------------------------------------
    run.heli_theft = {
        start = function(m)
            local x, y = away(1500, 0.9)
            air(m, { model = pick({ K.MODEL.buzzard, K.MODEL.valkyrie }), ped_model = K.PED.gang, label = "Helicoptere vole", x = x, y = y, z = 170,
                speed = 40, turn = 0.4 }, function(e) m.e = e end)
            m.phase, m.status = "join", "Rattrapez l'helicoptere vole"
            goal(m, x, y, 170)
            tell("ETAT-MAJOR", "Un de nos helicopteres a decolle sans pilote autorise.", "mil_theft")
        end,
        tick = function(m, _me, _plane, dt)
            local e = m.e
            if e == nil then return end
            if e.dead then
                if e.lost then X.finish(nil, "Contact perdu au radar. Mission annulee, sans penalite.")
                elseif m.phase == "fight" then X.finish(true, "L'helicoptere vole est abattu.")
                else X.finish(false, "Vous avez tire sans sommation.", 0.8) end
                return
            end
            follow(m, e)
            local d = far_of(e)
            if m.phase == "join" then
                e.fly.want_v = if d > 1400 then 26 else 38
                if e.way == nil or A.aim(e, e.way.x, e.way.y, 150) < 400 then e.way = place_in(K.POINTS, 2000, 8000) end
                if d < 520 then
                    m.phase, m.step, m.status = "talk", 3, "Sommez le voleur de se poser"
                    D.start({ who = "VOLEUR", score = 42, rounds = {
                        { ask = "Yes ! J'ai un helico de l'armee ! Trop facile !", options = {
                            { text = "Posez-vous. Il vous reste deux minutes de carburant.", gain = rand_int(4, 22), reply = "Deux minutes ? Le voyant orange, c'est ca ?" },
                            { text = "J'ai un missile verrouille sur vous.", gain = rand_int(-8, 22), reply = "Tu bluffes. Il bluffe, hein ?" },
                            { text = "Beau decollage. Montrez-moi l'atterrissage.", gain = rand_int(-4, 18), reply = "Ha ! Merci ! ... Attends, on atterrit comment ?" } } },
                        { ask = "Et si je me pose, je fais combien de prison ?", options = {
                            { text = "Moins que si je tire.", gain = rand_int(2, 22), reply = "Vu comme ca..." },
                            { text = "Le juge aime ceux qui rendent les helicopteres.", gain = rand_int(2, 22), reply = "Vraiment ? Il est sympa, ce juge ?" },
                            { text = "Perpetuite.", gain = -22, reply = "Alors vous ne m'aurez jamais !" } } },
                    }, on_end = function(score: number)
                        if score >= 60 then
                            m.phase, m.step, m.t2 = "land", 5, 9
                            m.status = "Il se pose : restez au-dessus"
                            tell("VOLEUR", "OK, OK ! Je me pose. Ne tirez pas !")
                        else
                            m.phase, m.step, m.alert = "fight", 4, "TIR AUTORISE"
                            m.status = "Abattez l'helicoptere"
                            e.hostile, e.evade = true, 0.12
                            A.blip(e, M.RED)
                            tell("ETAT-MAJOR", "Il refuse. Tir autorise.", "mil_authorized")
                        end
                    end })
                end
            elseif m.phase == "talk" then
                A.aim(e, e.way.x, e.way.y, 150, 30)
                D.update(dt, d > 1600)
            elseif m.phase == "land" then
                e.fly.want_v, e.fly.want_z, e.fly.climb = 6, 12, 14
                m.t2 -= dt
                if m.t2 <= 0 then X.finish(true, "Le voleur s'est pose. La police militaire l'attend.", 1.2) end
            else
                dodge(e, dt, 48, 50, 200)
                shoot_back(e, dt, 22)
                if d > 5000 then X.finish(false, "L'helicoptere vole s'est echappe.", 0.6) end
            end
        end,
    }

    run.duel = {
        start = function(m)
            m.total = if M.rank_at() >= 3 then 2 else 1
            for i = 1, m.total do
                local x, y = away(2300 + i * 200, 0.5)
                air(m, { model = K.MODEL.lazer, ped_model = K.PED.pilot, label = "Chasseur ennemi", hostile = true, x = x, y = y, z = 450 + i * 60,
                    speed = 88, evade = 0.3, to = P }, function(e) e.on_dead = function(dead) downed(m, dead) end end)
                if i == 1 then goal(m, x, y, 450) end
            end
            m.phase, m.step, m.alert = "fight", 4, "TIR AUTORISE"
            m.status = "Abattez le chasseur ennemi"
            tell("ETAT-MAJOR", "Un pilote renegat a pris un LAZER. Combat autorise.", "mil_duel")
        end,
        tick = function(m, _me, _plane, dt)
            if gave_up(m) then return end
            for _, e in alive_of(m) do
                e.turn_t = (e.turn_t or range(14, 22)) - dt
                if e.turn_t > 0 and e.turn_t < 7 then -- il revient sur le joueur
                    A.aim(e, P.x, P.y, P.z + 30, 92)
                    e.fly.turn, e.fly.bank, e.fly.climb = 0.55, 1.15, 30
                    if far_of(e) < 420 then e.turn_t = -1 end
                else
                    if e.turn_t <= -10 then e.turn_t = range(14, 22) end
                    dodge(e, dt, 96, 180, 800)
                end
                shoot_back(e, dt, 17)
            end
            if A.busy(m) then return end
            chase_nearest(m)
            local left = hostiles(m)
            m.sub = string.format("%d / %d", m.total - left, m.total)
            if left == 0 then X.finish(true, "Le ciel est a vous. Victoire confirmee.", if m.total == 2 then 1.4 else 1) end
        end,
    }

    run.defence = {
        start = function(m)
            m.wave, m.base, m.phase, m.step = 0, 3, "fight", 4
            m.status, m.alert = "Detruisez les appareils hostiles", "ALERTE BASE"
            goal(m, K.BASE.x, K.BASE.y, K.BASE.z, K.BASE.name)
            tell("TOUR DE CONTROLE", "Alerte ! Appareils hostiles en approche de la base.", "mil_defence")
        end,
        tick = function(m, _me, _plane, dt)
            if m.wave > 0 and gave_up(m) then return end
            for _, e in alive_of(m) do
                if e.hostile then
                    local left = A.aim(e, K.BASE.x, K.BASE.y, if e.fly.z > 200 then 180 else 120)
                    e.weave = (e.weave or range(0, 6)) + dt
                    e.fly.want_h = A.angle(e.fly.want_h + sin(e.weave * 0.7) * 0.35)
                    shoot_back(e, dt, 30)
                    if left < 260 then
                        m.base -= 1
                        W.boom(nil, e.fly.x, e.fly.y, K.BASE.z + 3, 38, 0, 0.6)
                        A.remove(e)
                        tell("TOUR DE CONTROLE", "La base est touchee ! Ne les laissez pas passer.")
                        if m.base <= 0 then
                            X.finish(false, "La base a subi trop de degats.")
                            return
                        end
                    end
                end
            end
            if A.busy(m) then return end
            local left = hostiles(m)
            m.sub = string.format("Vague %d / 3  ·  Base %d / 3", max(m.wave, 1), m.base)
            if left == 0 then
                if m.wave >= 3 then
                    X.finish(true, "Attaque repoussee. La base tient bon.", 0.8 + m.base * 0.15)
                    return
                end
                m.wave += 1
                m.missed = 0
                for i = 1, 2 do
                    local a = range(0.9, 2.6) -- du nord au nord-est : jamais depuis le bord de la carte
                    air(m, { model = if (m.wave + i) % 2 == 0 then K.MODEL.buzzard else K.MODEL.mallard, ped_model = K.PED.gang,
                        label = "Appareil hostile", hostile = true, x = K.BASE.x + cos(a - 0.8) * 3000, y = K.BASE.y + sin(a - 0.8) * 3000, z = 240 + i * 50,
                        speed = 38 + m.wave * 4, turn = 0.3, evade = 0.05, to = K.BASE }, function(e)
                            e.on_dead = function(dead) downed(m, dead) end
                        end)
                end
                if m.wave > 1 then tell("TOUR DE CONTROLE", "Nouvelle vague en approche.") end
                return
            end
            chase_nearest(m)
        end,
    }

    run.escort = {
        start = function(m)
            local h = P.h
            m.dest = place_in(K.POINTS, 4500, 9500)
            air(m, { model = pick({ K.MODEL.bizjet, K.MODEL.shamal }), ped_model = K.PED.airline, label = "Delegation", x = P.x - sin(h) * 700,
                y = P.y + cos(h) * 700, z = max(P.z + 20, 350), speed = 66, hp = 3, to = m.dest }, function(e)
                    m.e = e
                    A.blip(e, M.YELLOW)
                end)
            m.waves, m.next, m.phase, m.step = 2, 26, "escort", 3
            m.status, m.sub = "Restez pres de l'avion de la delegation", m.dest.name
            M.set_route(m.dest.x, m.dest.y, m.dest.z)
            tell("DELEGATION", "Ici la delegation. Heureux de vous voir dans le hublot.", "mil_vip")
        end,
        tick = function(m, _me, _plane, dt)
            local vip = m.e
            if vip == nil then gave_up(m); return end
            if vip.dead then
                if vip.lost then X.finish(nil, "Contact perdu au radar. Mission annulee, sans penalite.")
                else X.finish(false, "L'avion de la delegation est perdu.", 1.3) end
                return
            end
            local d = far_of(vip)
            local left = A.aim(vip, m.dest.x, m.dest.y, 380, if d > 1600 then 44 else 72)
            local foes = 0
            for _, e in alive_of(m) do
                if e.hostile then
                    foes += 1
                    local gap = A.aim(e, vip.fly.x, vip.fly.y, vip.fly.z + 10, if flat(e.fly.x, e.fly.y, vip.fly.x, vip.fly.y) < 300 then 70 else 90)
                    e.fly.turn, e.fly.bank = 0.4, 0.9
                    if gap < 330 then
                        e.aim_t = (e.aim_t or 0) + dt
                        if e.aim_t > 11 then
                            e.aim_t = 0
                            W.boom(nil, vip.fly.x, vip.fly.y, vip.fly.z, 38, 0, 0.3)
                            W.hit(nil, vip, 1)
                            if A.alive(vip) then tell("DELEGATION", "On est touches ! Debarrassez-nous de lui !") end
                        end
                    end
                end
            end
            m.next -= dt
            if m.waves > 0 and m.next <= 0 and foes == 0 and not A.busy(m) and left > 1500 then
                m.waves -= 1
                m.next = 45
                local side = if rand() < 0.5 then -1 else 1
                air(m, { model = pick({ K.MODEL.mallard, K.MODEL.lazer }), ped_model = K.PED.gang, label = "Intercepteur", hostile = true,
                    x = vip.fly.x + cos(vip.fly.h) * 1500 * side, y = vip.fly.y + sin(vip.fly.h) * 1500 * side, z = vip.fly.z + 60, speed = 84,
                    evade = 0.15, to = vip.fly }, function(e) e.on_dead = function(dead) downed(m, dead) end end)
                tell("CONTROLE AERIEN", "Intercepteur hostile sur votre flanc. Protegez la delegation.", "mil_ambush")
            end
            if foes > 0 then
                m.status, m.alert, m.step = "Abattez l'intercepteur", "TIR AUTORISE", 4
                chase_nearest(m)
            else
                m.status, m.alert, m.step = "Restez pres de l'avion de la delegation", nil, 3
                follow(m, vip)
                if left < 700 then X.finish(true, "La delegation est arrivee. Elle vous remercie.", 1 + (m.kills or 0) * 0.15) end
            end
        end,
    }

    -- ---------------------------------------------------------------------------
    -- Vol : reconnaissance, patrouille, ravitaillement
    -- ---------------------------------------------------------------------------
    local function circuit(n: number): { any } -- n lieux, chacun proche du precedent
        local list, x, y, used = {}, P.x, P.y, {}
        for _ = 1, n do
            local best, best_d = nil, math.huge
            for _, p in K.POINTS do
                local d = flat(p.x, p.y, x, y) * range(0.75, 1.25)
                if not used[p] and d < best_d and flat(p.x, p.y, x, y) > 500 then best, best_d = p, d end
            end
            if best == nil then break end
            used[best] = true
            table.insert(list, best)
            x, y = best.x, best.y
        end
        return list
    end

    run.recon = {
        start = function(m)
            m.points, m.at, m.phase, m.step = circuit(4), 1, "go", 3
            tell("RENSEIGNEMENT", "Il nous faut des photos. Volez bas, l'appareil fait le reste.", "mil_recon")
        end,
        tick = function(m)
            local p = m.points[m.at]
            goal(m, p.x, p.y, p.z, p.name)
            local d, high = flat(P.x, P.y, p.x, p.y), P.z - p.z
            m.status = if d < 1200 and high > 330 then "Trop haut : descendez sous 1000 pieds" else "Survolez le site a basse altitude"
            m.sub = string.format("%s  ·  %d / %d", p.name, m.at - 1, #m.points)
            if d < 280 and high <= 330 then
                m.at += 1
                M.flash()
                if m.at > #m.points then
                    X.finish(true, "Photos recues. Le renseignement est ravi.")
                else
                    tell("RENSEIGNEMENT", "Photo prise. Site suivant.", "mil_photo")
                end
            end
        end,
    }

    local CHATTER = { "Vent de mer, visibilite parfaite. Profitez-en.", "Rien au radar de mon cote. Continuez.", "La tour vous salue, Faucon.",
        "Un voilier vous fait signe. Restez pro." }
    run.patrol = {
        start = function(m)
            m.points, m.at, m.phase, m.step = circuit(4), 1, "go", 3
            m.status = "Suivez le circuit de surveillance"
            tell("TOUR DE CONTROLE", "Circuit de surveillance charge. Bon vol, Faucon.", "mil_patrol")
        end,
        tick = function(m)
            local p = m.points[m.at]
            goal(m, p.x, p.y, p.z, p.name)
            m.sub = string.format("%s  ·  %d / %d", p.name, m.at - 1, #m.points)
            if flat(P.x, P.y, p.x, p.y) < 450 then
                m.at += 1
                if m.at > #m.points then
                    X.finish(true, "Circuit termine. Secteur calme.")
                else
                    tell("TOUR DE CONTROLE", CHATTER[(m.at - 2) % #CHATTER + 1])
                end
            end
        end,
    }

    run.refuel = {
        start = function(m)
            local h = P.h
            air(m, { model = K.MODEL.airliner2, ped_model = K.PED.pilot, label = "Ravitailleur", x = P.x - sin(h) * 1300, y = P.y + cos(h) * 1300,
                z = max(P.z + 60, 480), speed = 70, h_rad = h, turn = 0.07 }, function(e) m.e = e end)
            m.fuel, m.phase, m.status = 0, "join", "Rejoignez l'avion ravitailleur"
            m.goal = { x = P.x - sin(h) * 1300, y = P.y + cos(h) * 1300, z = 480 }
            tell("RAVITAILLEUR", "Le panier est sorti. Approchez par l'arriere, doucement.", "mil_refuel")
        end,
        tick = function(m, me, plane, dt)
            local e = m.e
            if e == nil then return end
            if e.dead then
                if e.lost then X.finish(nil, "Contact perdu au radar. Mission annulee, sans penalite.")
                else X.finish(false, "Le ravitailleur est detruit.", 1.4) end
                return
            end
            follow(m, e)
            local f = e.fly
            local d = far_of(e)
            if e.way == nil or A.aim(e, e.way.x, e.way.y, 480, if d > 900 then 52 else 78) < 900 then e.way = place_in(K.POINTS, 3500, 9500) end
            local behind = (P.x - f.x) * sin(f.h) - (P.y - f.y) * cos(f.h) -- metres derriere la queue
            local side = math.abs((P.x - f.x) * cos(f.h) + (P.y - f.y) * sin(f.h))
            local good = behind > 15 and behind < 190 and side < 65 and math.abs(P.z - f.z) < 55
            if good then
                m.step = 4
                m.fuel = min(1, m.fuel + dt / 13)
                m.status = "Position parfaite, tenez bon"
            else
                m.fuel = max(0, m.fuel - dt / 60)
                m.status = if d > 500 then "Rejoignez l'avion ravitailleur" else "Placez-vous juste derriere sa queue"
            end
            m.sub = string.format("Plein : %d %%", math.floor(m.fuel * 100))
            m.progress = m.fuel
            if m.fuel >= 1 then
                M.rearm(plane)
                X.finish(true, "Plein fait. Appareil rearme en vol.")
            end
            local _ = me
        end,
    }

    -- ---------------------------------------------------------------------------
    -- Helicoptere : sauvetage et extraction
    -- ---------------------------------------------------------------------------
    local function landed(plane: string, p: any, r: number): boolean
        return flat(P.x, P.y, p.x, p.y) < r and P.up < 4.5 and P.v < 1.6 and valid(plane)
    end

    local function bring_home(m: any, text: string)
        m.phase, m.step = "back", 5
        m.status, m.sub = "Rentrez et posez-vous a la base", K.BASE.name
        goal(m, K.BASE.x, K.BASE.y, K.BASE.z, K.BASE.name)
        tell("TOUR DE CONTROLE", text)
    end

    run.rescue = {
        start = function(m)
            m.place = place_in(K.SEA, 700, 6000)
            goal(m, m.place.x, m.place.y, m.place.z, m.place.name)
            m.phase, m.status, m.sub, m.hold = "go", "Cherchez le canot de sauvetage", m.place.name, 0
            tell("CONTROLE AERIEN", "Pilote ejecte en mer. Sa balise emet encore, depechez-vous.", "mil_rescue")
        end,
        tick = function(m, _me, plane, dt)
            if m.phase == "back" then
                if landed(plane, K.BASE, 700) then X.finish(true, "Le pilote est sain et sauf. L'infirmerie s'en occupe.") end
                return
            end
            if not m.asked then
                if flat(P.x, P.y, m.place.x, m.place.y) > 850 then return end
                m.asked = true
                sea_spawn(m, { model = K.MODEL.dinghy, ped_model = K.PED.pilot, label = "Canot", on_ready = function(e) m.e = e; A.blip(e, M.YELLOW) end }, 1)
                return
            end
            if gave_up(m) then return end
            local e = m.e
            if e == nil then return end
            if e.dead then
                if e.lost then X.finish(nil, "Contact perdu au radar. Mission annulee, sans penalite.") else X.finish(false, "Le naufrage a disparu.") end
                return
            end
            follow(m, e)
            local ex, ey, ez = pos(e.h)
            if ex == nil then return end
            local d, high = flat(P.x, P.y, ex, ey), P.z - ez
            m.step = 3
            if d < 18 and high > 3 and high < 28 and P.v < 5 then
                m.step = 4
                m.hold += dt
                m.status = "Treuillage en cours, ne bougez plus"
                m.progress = min(1, m.hold / 9)
                m.sub = string.format("%d %%", math.floor(m.progress * 100))
                if m.hold >= 9 then
                    m.progress = nil
                    if e.ped ~= nil and valid(e.ped) then V.delete_entity(e.ped) end
                    e.ped = nil
                    M.remove_blip(e.blip)
                    e.blip = nil
                    bring_home(m, "Il est a bord. Ramenez-le a la base.")
                end
            else
                m.hold = max(0, m.hold - dt * 0.5)
                m.status = if d < 120 then "Stationnaire au-dessus du canot, sous 80 pieds" else "Cherchez le canot de sauvetage"
            end
        end,
    }

    run.extract = {
        start = function(m)
            m.place = place_in(K.LZ, 700, 6500)
            goal(m, m.place.x, m.place.y, m.place.z, m.place.name)
            m.phase, m.status, m.sub, m.team, m.aboard = "go", "Rejoignez la zone d'extraction", m.place.name, {}, 0
            tell("EQUIPE AU SOL", "Mission finie, on vous attend. Fumigene vert sur la zone.", "mil_extract")
        end,
        tick = function(m, _me, plane, dt)
            if m.phase == "back" then
                if landed(plane, K.BASE, 700) then
                    X.finish(true, "Toute l'equipe est rentree. Merci pour le taxi.", 0.7 + 0.15 * max(m.aboard, 2))
                end
                return
            end
            local d = flat(P.x, P.y, m.place.x, m.place.y)
            if not m.asked then
                if d > 420 then return end
                m.asked = true
                local gz = V.ground_z(m.place.x, m.place.y, m.place.z + 6)
                if gz ~= nil then m.place = { name = m.place.name, x = m.place.x, y = m.place.y, z = gz } end
                for i = 1, 3 do
                    local a = i * 2.1
                    local x, y = m.place.x + cos(a) * 9, m.place.y + sin(a) * 9
                    A.request({ model = K.PED.soldier, is_ped = true, x = x, y = y, z = (V.ground_z(x, y, m.place.z + 3) or m.place.z) + 1, h_rad = a,
                        label = "Soldat", owner = m, on_ready = function(e)
                            table.insert(m.team, e)
                            V.scene_friendly = V.scene_friendly or {}
                            V.scene_friendly[e.h] = true
                            V.keep_driver(e.h, true)
                        end })
                end
                return
            end
            m.step, m.status = 3, "Posez-vous pres des soldats"
            if landed(plane, m.place, 60) then
                m.step, m.status = 4, "Embarquement en cours, restez au sol"
                m.board = (m.board or 1.5) - dt
                if m.board <= 0 and not A.busy(m) then
                    m.board = 1.1
                    local e = table.remove(m.team)
                    if e == nil then
                        bring_home(m, "Tout le monde est a bord. Direction la base.")
                        return
                    end
                    if A.alive(e) then
                        m.aboard += 1
                        for seat = 0, 5 do
                            local ok, free = call(M.C.SEAT_FREE_NATIVE, "h,i32->b", plane, seat)
                            if ok and free == true then
                                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", e.h, plane, seat)
                                e.seated = true
                                break
                            end
                        end
                        if not e.seated then A.remove(e) end -- appareil sans place libre : il compte, il ne reste pas dehors
                    end
                end
            end
        end,
    }

    -- ---------------------------------------------------------------------------
    -- Boucle
    -- ---------------------------------------------------------------------------
    X.run = run

    function X.update(me: string, plane: string?, dt: number)
        if X.fade ~= nil then
            X.fade.t -= dt
            if X.fade.t <= 0 then X.drop_fade() end
        end
        local m = X.cur
        if m == nil then return end
        m.t += dt
        if plane == nil then
            m.away_t += dt
            m.grounded = math.ceil(40 - m.away_t)
            if m.away_t > 40 then X.finish(m.begun and false or nil, "Appareil abandonne. Mission terminee.", 0.5) end
            return
        end
        m.away_t, m.grounded = 0, nil
        local x, y, z = pos(plane)
        if x == nil then return end
        P.x, P.y, P.z, P.v = x, y, z, M.speed(plane)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", plane)
        if ok and type(fx) == "number" then P.h = A.heading_to(fx, fy) end
        P.up = M.height(plane, z)
        if not m.begun then
            if P.up < 35 then return end
            m.begun = true
            run[m.def.id].start(m, me, plane)
            return
        end
        run[m.def.id].tick(m, me, plane, dt)
        if X.cur == m and m.missed ~= nil and m.e == nil and #A.of(m) == 0 then gave_up(m) end
    end

    return X
end

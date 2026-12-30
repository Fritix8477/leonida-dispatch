-- Leonida Dispatch, service militaire : les acteurs (avions, helicopteres, vehicules, bateaux, soldats).
--   * creation un par un, sans bloquer l'image ; ce qui arrive trop tard est retire ;
--   * pilotage des aeronefs par le mod : cap, altitude et vitesse a chaque image. Les taches de vol du jeu ne vont pas loin
--     du joueur et l'avion de ligne doit pouvoir battre des ailes, plonger ou se poser sur commande ;
--   * nettoyage par mission.
-- Un acteur : { h = vehicule, ped = pilote, kind, label, hostile, owner, fly = etat de vol, blip }
return function(M: any)
    local C: any, V: any, call, valid, pos, log = M.C, M.V, M.call, M.valid, M.pos, M.log
    local A: any = { list = {}, queue = {}, late = {} }
    local job: any = nil

    local LOAD_S, FIND_S, CREW_S, LATE_S = 12, 2.5, 2.0, 10
    local abs, min, max, sin, cos = math.abs, math.min, math.max, math.sin, math.cos

    function A.angle(a: number): number -- ramene entre -pi et pi
        return (a + math.pi) % (2 * math.pi) - math.pi
    end
    function A.heading_to(dx: number, dy: number): number -- 0 = nord, sens inverse des aiguilles d'une montre
        return math.atan2(-dx, dy)
    end

    -- ---------------------------------------------------------------------------
    -- Recherche : les listes "proches" du jeu s'arretent a ~60 m du joueur. Celle-ci part d'un point quelconque.
    -- ---------------------------------------------------------------------------
    local set_broken = false
    -- what : 1 = personnes, 2 = vehicules
    function A.near(x: number, y: number, z: number, r: number, what: number): { string }
        local out: { string } = {}
        if set_broken then return out end
        local ok, set = call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
        if not ok or type(set) ~= "number" then
            set_broken = true
            log("military: item sets unavailable, nearby lists only")
            return out
        end
        local ok_n, n = call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, r, set, what)
        if ok_n and type(n) == "number" then
            local get = if what == 1 then "MISC::_GET_PED_FROM_INDEXED_ITEM" else "MISC::_GET_VEHICLE_FROM_INDEXED_ITEM"
            for i = 0, min(n, 24) - 1 do
                local ok_i, item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
                if ok_i and type(item) == "number" then
                    local ok_h, h = call(get, "i32->h", item)
                    if ok_h and type(h) == "string" and vise.native.handle_valid(h) then table.insert(out, h) end
                end
            end
        end
        call("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
        return out
    end

    local function around(me: string?, x: number, y: number, z: number, r: number, what: number): { string }
        local list = A.near(x, y, z, r, what)
        if me ~= nil then
            for _, h in (if what == 1 then V.nearby_peds(me) else M.nearby_vehicles(me)) do
                if table.find(list, h) == nil then table.insert(list, h) end
            end
        end
        return list
    end

    local function known(list: { string }): any
        local set = {}
        for _, h in list do set[h] = true end
        return set
    end

    local function find_new(me: string?, j: any, model: string, what: number, seen: any, r: number): string?
        local best, score = nil, r * r
        for _, h in around(me, j.at.x, j.at.y, j.at.z, r, what) do
            if not seen[h] and valid(h) then
                local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
                if ok and type(m) == "string" and string.upper(m) == string.upper(model) then
                    local x, y, z = pos(h)
                    if x ~= nil then
                        local d = (x - j.at.x) ^ 2 + (y - j.at.y) ^ 2 + (z - j.at.z) ^ 2
                        if d <= score then best, score = h, d end
                    end
                end
            end
        end
        return best
    end

    -- ---------------------------------------------------------------------------
    -- Vie d'un acteur
    -- ---------------------------------------------------------------------------
    function A.alive(e: any): boolean
        return e ~= nil and not e.dead and valid(e.h)
    end

    function A.blip(e: any, color: number, icon: string?)
        if e.blip ~= nil then M.remove_blip(e.blip) end
        e.blip = M.follow_blip(e.h, color, icon)
    end

    local drop_blip
    function A.unblip(e: any) drop_blip(e) end
    function drop_blip(e: any)
        if e.blip ~= nil then
            M.remove_blip(e.blip)
            e.blip = nil
        end
    end

    local function forget_ped(ped: string?)
        if ped ~= nil and V.scene_friendly ~= nil then V.scene_friendly[ped] = nil end
    end

    local function delete(e: any)
        drop_blip(e)
        forget_ped(e.ped)
        for _, p in e.crew or {} do
            forget_ped(p)
            if valid(p) then V.delete_entity(p) end
        end
        if e.ped ~= nil and valid(e.ped) then V.delete_entity(e.ped) end
        if e.h ~= nil and valid(e.h) then
            local me = V.tick_me
            if e.is_ped or me == nil or M.vehicle_of(me) ~= e.h then V.delete_entity(e.h) end -- jamais l'appareil du joueur
        end
    end

    function A.remove(e: any)
        local i = table.find(A.list, e)
        if i ~= nil then table.remove(A.list, i) end
        delete(e)
        A.stale = true
    end

    local function put_late(j: any)
        if j.known ~= nil and j.h == nil then
            table.insert(A.late, { at = j.at, model = j.model, seen = j.known, what = if j.is_ped then 1 else 2, t = LATE_S, poll = 0 })
        end
        if j.ped_known ~= nil and j.ped == nil then
            table.insert(A.late, { at = j.at, model = j.ped_model, seen = j.ped_known, what = 1, t = LATE_S, poll = 0 })
        end
    end

    local function abandon(j: any)
        put_late(j)
        if j.h ~= nil then delete({ h = j.h, ped = j.ped, is_ped = j.is_ped }) end
        if j.model ~= nil then call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model) end
    end

    -- owner == nil : tout
    function A.clear(owner: any?)
        for i = #A.queue, 1, -1 do
            if owner == nil or A.queue[i].owner == owner then table.remove(A.queue, i) end
        end
        if job ~= nil and (owner == nil or job.owner == owner) then
            abandon(job)
            job = nil
        end
        for i = #A.list, 1, -1 do
            local e = A.list[i]
            if owner == nil or e.owner == owner then
                table.remove(A.list, i)
                delete(e)
            end
        end
        A.stale = true
    end

    function A.busy(owner: any): boolean
        if job ~= nil and job.owner == owner then return true end
        for _, j in A.queue do
            if j.owner == owner then return true end
        end
        return false
    end

    function A.of(owner: any): { any }
        local out = {}
        for _, e in A.list do
            if e.owner == owner then table.insert(out, e) end
        end
        return out
    end

    -- o : model, ped_model?, x, y, z, h, air?, hold?, is_ped?, owner, label, hostile, on_ready(e), on_fail()
    function A.request(o: any)
        table.insert(A.queue, o)
    end

    -- ---------------------------------------------------------------------------
    -- Creation, une etape a la fois
    -- ---------------------------------------------------------------------------
    local function start(j: any)
        j.phase, j.t, j.poll, j.try = "load", 0, 0, 1
        j.at = { x = j.x, y = j.y, z = j.z }
        call("STREAMING::REQUEST_MODEL", "u64->", j.model)
        if j.ped_model ~= nil then call("STREAMING::REQUEST_MODEL", "u64->", j.ped_model) end
    end

    local function fail(j: any, why: string)
        log("military: actor not made (" .. why .. ", " .. tostring(j.label) .. ")")
        abandon(j)
        job = nil
        if j.on_fail ~= nil then j.on_fail() end
    end

    local function loaded(model: string?): boolean
        if model == nil then return true end
        local ok, yes = call("STREAMING::HAS_MODEL_LOADED", "u64->b", model)
        return ok and yes == true
    end

    local function ready(j: any)
        job = nil
        local e = { h = j.h, ped = j.ped, model = j.model, label = j.label, hostile = j.hostile == true, owner = j.owner, air = j.air,
            is_ped = j.is_ped, born = A.clock, x = j.x, y = j.y, z = j.z, crew = {}, hold = j.hold, kind = j.kind }
        if not j.hold then call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", j.h, false) end
        if j.air then
            e.fly = A.flight(j.x, j.y, j.z, j.h_rad, j.speed or 60)
        end
        table.insert(A.list, e)
        A.stale = true
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
        if j.ped_model ~= nil then call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.ped_model) end
        log(string.format("military: %s ready at (%.0f, %.0f, %.0f), %s, try %d", tostring(j.label), j.x, j.y, j.z,
            if j.ped ~= nil then "crewed" else "empty", j.try))
        if j.on_ready ~= nil then j.on_ready(e) end
    end

    local function make(me: string, j: any)
        j.known = known(around(me, j.at.x, j.at.y, j.at.z, 90, if j.is_ped then 1 else 2))
        local ok, taken
        if j.is_ped then
            ok, taken = pcall(V.create_ped, j.model, j.at.x, j.at.y, j.at.z, j.h_rad)
        else
            ok, taken = call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", j.model, j.at.x, j.at.y, j.at.z, j.h_rad)
        end
        if ok and taken == 1 then
            j.phase, j.t = "find", 0
            A.stale = true
        else
            j.known = nil
            if not ok or taken == -1 or j.t > 6 then fail(j, "refused") end -- 0 = occupe, on redemande
        end
    end

    local function step(me: string, j: any, dt: number)
        j.t += dt
        j.poll -= dt
        if j.poll > 0 then return end
        j.poll = 0.15
        if j.phase == "load" then
            if loaded(j.model) and loaded(j.ped_model) then
                j.phase, j.t = "make", 0
            elseif j.t > LOAD_S then
                fail(j, "model")
            end
        elseif j.phase == "make" then
            make(me, j)
        elseif j.phase == "find" then
            local h = find_new(me, j, j.model, if j.is_ped then 1 else 2, j.known, 90)
            if h ~= nil then
                j.h = h
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
                if j.is_ped then V.show_spawned_ped(h) else call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true) end
                call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, j.x, j.y, j.z, false, false, false, 0.0)
                call("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, math.deg(j.h_rad))
                call("ENTITY::SET_ENTITY_LOD_DIST", "h,i32->", h, 3000)
                if j.air then
                    call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", h, true, true, false)
                    call("VEHICLE::SET_HELI_BLADES_FULL_SPEED", "h->", h)
                    call("VEHICLE::CONTROL_LANDING_GEAR", "h,i32->", h, 1) -- 1 = rentrer
                end
                A.stale = true
                if j.ped_model == nil then ready(j) else j.phase, j.t = "ped", 0 end
            elseif j.t > FIND_S then
                if j.try == 1 then
                    -- introuvable au loin : une seconde fois, pres du joueur (derriere et au-dessus), puis on le deplace
                    put_late(j)
                    local x, y, z = pos(me)
                    local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", M.vehicle_of(me) or me)
                    if x == nil or not ok or type(fx) ~= "number" then fail(j, "no player"); return end
                    j.try, j.known, j.phase, j.t = 2, nil, "make", 0
                    j.at = { x = x - fx * 45, y = y - fy * 45, z = z + 45 }
                else
                    fail(j, "not found")
                end
            end
        elseif j.phase == "ped" then
            local x, y, z = pos(j.h)
            if x == nil then fail(j, "lost"); return end
            j.at = { x = x, y = y, z = z + 3 }
            j.ped_known = known(around(me, x, y, z, 40, 1))
            local ok, taken = pcall(V.create_ped, j.ped_model, x, y, z + 3, j.h_rad)
            if ok and taken == 1 then
                j.phase, j.t = "seat", 0
            elseif j.t > CREW_S then
                j.ped_known = nil
                ready(j) -- sans pilote : le mod conduit quand meme les aeronefs
            end
        elseif j.phase == "seat" then
            local ped = find_new(me, j, j.ped_model, 1, j.ped_known, 60)
            if ped ~= nil then
                j.ped = ped
                V.show_spawned_ped(ped)
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                V.keep_driver(ped, true)
                V.scene_friendly = V.scene_friendly or {}
                V.scene_friendly[ped] = true -- le mod de police l'ignore
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, j.h, -1)
                ready(j)
            elseif j.t > CREW_S then
                put_late(j)
                j.ped_known = nil
                ready(j)
            end
        end
    end

    -- ---------------------------------------------------------------------------
    -- Vol
    -- ---------------------------------------------------------------------------
    function A.flight(x: number, y: number, z: number, h: number, v: number): any
        return { x = x, y = y, z = z, h = h, v = v, roll = 0, vz = 0, want_h = h, want_z = z, want_v = v,
            turn = 0.16, bank = 0.5, climb = 12, accel = 12, wag = 0, stuck = 0, coords = false }
    end

    -- vers un point ; rend la distance a plat
    function A.aim(e: any, x: number, y: number, z: number?, v: number?): number
        local f = e.fly
        local dx, dy = x - f.x, y - f.y
        f.want_h = A.heading_to(dx, dy)
        if z ~= nil then f.want_z = z end
        if v ~= nil then f.want_v = v end
        return math.sqrt(dx * dx + dy * dy)
    end

    -- applique l'etat de vol a un appareil. free = false : la gite et le nez suivent, la physique du jeu porte le reste.
    function A.fly(h: string, f: any, dt: number)
        dt = min(dt, 0.1)
        local rx, ry, rz = pos(h)
        if rx == nil then return end
        local off = (rx - f.x) ^ 2 + (ry - f.y) ^ 2 + (rz - f.z) ^ 2
        if f.coords then
            f.stuck = 0
            -- le joueur s'est approche et le jeu le fait de nouveau avancer tout seul : on lui rend la main, ses armes portent mieux
            f.live = if f.v > 10 and off > (f.v * dt * 0.3) ^ 2 and off < 60 ^ 2 then (f.live or 0) + dt else 0
            if f.live > 0.5 then
                f.coords, f.live = false, 0
                log("military: aircraft back in the simulation")
            end
        elseif off < 60 ^ 2 then
            -- la physique suit : on repart de la vraie position. Immobile alors qu'il devrait avancer = hors simulation.
            local moved = (rx - (f.rx or rx)) ^ 2 + (ry - (f.ry or ry)) ^ 2
            f.stuck = if f.rx ~= nil and f.v > 10 and moved < (f.v * dt * 0.2) ^ 2 then f.stuck + dt else 0
            f.x, f.y, f.z = rx, ry, rz
            if f.stuck > 0.6 then
                f.coords = true
                log("military: aircraft outside the simulation, moved by position")
            end
        end
        f.rx, f.ry = rx, ry
        local dh = A.angle(f.want_h - f.h)
        f.h = A.angle(f.h + math.clamp(dh, -f.turn * dt, f.turn * dt))
        f.v += math.clamp(f.want_v - f.v, -f.accel * dt, f.accel * dt)
        local vz = math.clamp((f.want_z - f.z) * 0.35, -f.climb, f.climb)
        f.vz += (vz - f.vz) * min(1, dt * 1.4)
        local roll = -math.clamp(dh * 1.8, -f.bank, f.bank)
        if f.wag > 0 then
            f.wag -= dt
            roll = sin(f.wag * 4.2) * 0.55
        end
        f.roll += (roll - f.roll) * min(1, dt * 2.2)
        local vx, vy = -sin(f.h) * f.v, cos(f.h) * f.v
        local pitch = math.atan2(f.vz, max(f.v, 5)) + (f.nose or 0)
        if f.coords then
            f.x += vx * dt
            f.y += vy * dt
            f.z += f.vz * dt
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, f.x, f.y, f.z, false, false, false, 0.0)
        elseif off >= 60 ^ 2 then -- emporte ou retombe : remis a sa place
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, f.x, f.y, f.z, false, false, false, 0.0)
        end
        call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", h, pitch, f.roll, f.h, 2, true) -- radians
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, vx, vy, f.vz)
    end

    -- pour l'helicoptere de police (renforts/air_support.luau)
    V.entities_near, V.fly_aircraft, V.new_flight = A.near, A.fly, A.flight

    -- bateau : cap et vitesse a plat, la houle reste au jeu
    function A.sail(e: any, x: number, y: number, v: number, dt: number): number
        local bx, by = pos(e.h)
        if bx == nil then return math.huge end
        local dx, dy = x - bx, y - by
        local want = A.heading_to(dx, dy)
        local dh = A.angle(want - (e.sail_h or want))
        e.sail_h = A.angle((e.sail_h or want) + math.clamp(dh, -0.7 * dt, 0.7 * dt))
        e.sail_v = (e.sail_v or 0) + math.clamp(v - (e.sail_v or 0), -10 * dt, 6 * dt)
        local ok, _, _, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", e.h, 0)
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", e.h, math.deg(e.sail_h))
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", e.h, -sin(e.sail_h) * e.sail_v, cos(e.sail_h) * e.sail_v,
            if ok and type(vz) == "number" then math.clamp(vz, -6, 3) else 0)
        return math.sqrt(dx * dx + dy * dy)
    end

    function A.distance(me: string, e: any): number
        local x, y, z = pos(me)
        local ex, ey, ez = pos(e.h)
        if x == nil or ex == nil then return math.huge end
        return math.sqrt((x - ex) ^ 2 + (y - ey) ^ 2 + (z - ez) ^ 2)
    end

    -- ---------------------------------------------------------------------------
    -- Detruit ?
    -- ---------------------------------------------------------------------------
    local function destroyed(e: any): boolean
        local ok, dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", e.h)
        if ok and dead == true then return true end
        if e.is_ped then return false end
        local ok_e, hp = call("VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "h->f32", e.h)
        if ok_e and type(hp) == "number" and hp <= 0 then return true end
        if e.ped ~= nil and valid(e.ped) and M.is_dead(e.ped) then return true end
        local ok_d, runs = call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", e.h, false, false)
        if ok_d and runs == true then
            e.ran = true
        elseif ok_d and runs == false and e.ran and (e.hostile or e.target) then
            return true -- une epave : il roulait ou volait encore juste avant
        end
        return false
    end

    -- la verite sur l'acteur : detruit (epave gardee un moment) ou disparu
    local function look(e: any)
        if e.dead then return end
        if not valid(e.h) and e.hurt and (e.hostile or e.target) then
            A.kill(e) -- touche par le joueur puis disparu : c'est une victoire
        elseif not valid(e.h) then
            e.dead, e.lost, e.dead_t = true, true, A.clock
            drop_blip(e)
        elseif destroyed(e) then
            A.kill(e)
        end
    end

    function A.kill(e: any)
        if e.dead then return end
        e.dead, e.dead_t = true, A.clock
        drop_blip(e)
        forget_ped(e.ped)
        if valid(e.h) then call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", e.h, false) end
        log("military: " .. tostring(e.label) .. " destroyed")
        if e.on_dead ~= nil then e.on_dead(e) end
    end

    local look_t, blip_t = 0, 0
    function A.update(me: string, dt: number)
        A.clock = (A.clock or 0) + dt
        if job == nil and #A.queue > 0 then
            job = table.remove(A.queue, 1)
            start(job)
        end
        if job ~= nil then step(me, job, dt) end
        for i = #A.late, 1, -1 do
            local l = A.late[i]
            l.t -= dt
            l.poll -= dt
            if l.poll <= 0 then
                l.poll = 0.5
                local h = find_new(me, l, l.model, l.what, l.seen, 90)
                if h ~= nil and A.mine(h) then
                    l.seen[h] = true -- le remplacant du retardataire : on continue de chercher l'autre
                elseif h ~= nil then
                    V.delete_entity(h)
                    log("military: late actor removed")
                    l.t = 0
                end
            end
            if l.t <= 0 then
                table.remove(A.late, i)
                A.stale = true
            end
        end
        look_t -= dt
        if look_t <= 0 then
            look_t = 0.2
            for _, e in A.list do look(e) end
        end
        for i = #A.list, 1, -1 do
            local e = A.list[i]
            if e.dead and A.clock - e.dead_t > 20 then -- l'epave a eu le temps de tomber
                table.remove(A.list, i)
                delete(e)
                A.stale = true
            elseif not e.dead and e.fly ~= nil and not e.grounded then
                A.fly(e.h, e.fly, dt)
            end
        end
        blip_t -= dt
        if blip_t <= 0 then
            blip_t = 0.4
            for _, e in A.list do
                if e.blip ~= nil and not e.dead then M.move_blip(e.blip, e.h) end
            end
        end
        A.save()
    end

    -- un acteur a nous ? (la recherche des retardataires ne doit pas prendre un vrai acteur du meme modele)
    function A.mine(h: string): boolean
        if job ~= nil and (job.h == h or job.ped == h) then return true end
        for _, e in A.list do
            if e.h == h or e.ped == h or table.find(e.crew, h) ~= nil then return true end
        end
        return A.keep ~= nil and A.keep(h)
    end

    -- ---------------------------------------------------------------------------
    -- Rechargement brutal du script : la version suivante retire ce qui reste
    -- ---------------------------------------------------------------------------
    A.stale = false
    function A.save()
        if not A.stale then return end
        A.stale = false
        local ids = {}
        for _, e in A.list do
            if e.h ~= nil then table.insert(ids, V.hex(e.h)) end
            if e.ped ~= nil then table.insert(ids, V.hex(e.ped)) end
            for _, p in e.crew do table.insert(ids, V.hex(p)) end
        end
        if #ids > 0 then V.store.set("mil_actors", ids) else V.store.remove("mil_actors") end
    end

    function A.sweep(same_game: boolean)
        local ids = V.store.get("mil_actors")
        if type(ids) ~= "table" then return end
        local n = 0
        for _, t in ids do
            local h = if same_game then V.unhex(t) else nil
            if h ~= nil and valid(h) and (V.tick_me == nil or M.vehicle_of(V.tick_me) ~= h) then
                V.delete_entity(h)
                n += 1
            end
        end
        V.store.remove("mil_actors")
        if n > 0 then log("military: removed " .. n .. " actor(s) left by an older version") end
    end

    A.clock = 0
    return A
end

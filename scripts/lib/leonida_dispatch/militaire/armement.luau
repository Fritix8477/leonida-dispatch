-- Leonida Dispatch, service militaire : ce que touchent les armes de l'appareil, et les menaces.
-- Les tirs sont ceux du jeu (canon et missiles du LAZER et des helicopteres). Le mod ne tire pas : il regarde ce qui est touche.
--   missile du jeu   suivi jusqu'a la cible ;            explosion  tout pres d'une cible ;
--   degats           la sante de la cible baisse ;       canon      rafale tenue sur la cible (elle peut etre trop loin
--                                                                   pour que le jeu calcule ses impacts)
--   leurres          trompent un missile qui approche ; un virage serre peut suffire
return function(M: any)
    local V: any, call, valid, pos, log = M.V, M.call, M.valid, M.pos, M.log
    local A = M.A
    local W: any = { flares = 0, shots = {}, threats = {}, hull = 100, lock = nil, armed = false, booms = {}, rockets = {} }
    local sqrt, max, min = math.sqrt, math.max, math.min
    local ROCKET = 38 -- numero d'explosion du jeu (GTA VI)

    function W.arm(craft: any)
        W.craft, W.armed = craft, craft.armed == true
        W.flares, W.hull = craft.flares, 100
    end

    function W.calm() -- entre deux missions et en fin de service
        W.shots, W.threats, W.rockets, W.lock, W.points, W.on_impact, W.pulse = {}, {}, {}, nil, nil, nil, nil
    end

    function W.boom(me: string?, x: number, y: number, z: number, tag: number, damage: number, shake: number)
        table.insert(W.booms, { x = x, y = y, z = z, t = M.clock() }) -- pour ne pas prendre nos effets pour un tir du joueur
        if #W.booms > 8 then table.remove(W.booms, 1) end
        if me ~= nil and damage > 0
            and call("FIRE::ADD_OWNED_EXPLOSION", "h,v3,i32,f32,b,b,f32->", me, x, y, z, tag, damage, true, false, shake) then
            return
        end
        call("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", x, y, z, tag, damage, true, false, shake)
    end

    -- la cible : un acteur ({ h = ... }) ou un point ({ x, y, z })
    local function where(t: any): (number?, number, number)
        if t.h ~= nil then
            if not A.alive(t) then return nil, 0, 0 end
            local x, y, z = pos(t.h)
            return x, y, z
        end
        if t.done then return nil, 0, 0 end
        return t.x, t.y, t.z
    end

    -- un acteur perd de la resistance ; a zero il est detruit
    function W.hit(me: string?, e: any, force: number)
        e.hit_at, e.seen, e.loss, e.gun = M.clock(), nil, 0, 0
        e.hp = (e.hp or 1) - force
        if e.hp > 0 then
            call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", e.h, 220.0) -- il fume, il vole encore
            return
        end
        call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", e.h, false)
        if not e.is_ped then call("VEHICLE::EXPLODE_VEHICLE", "h,b,b,h->", e.h, true, false, me or e.h) end
        A.kill(e)
    end

    -- ---------------------------------------------------------------------------
    -- Cadre sur la cible : rouge quand elle est bien dans l'axe
    -- ---------------------------------------------------------------------------
    local function candidates(): { any }
        local out = {}
        for _, e in A.list do
            if e.hostile and not e.dead then table.insert(out, e) end
        end
        for _, p in W.points or {} do
            if not p.done then table.insert(out, p) end
        end
        return out
    end
    W.targets = candidates

    local function update_lock(plane: string, dt: number)
        local x, y, z = pos(plane)
        local ok, fx, fy, fz = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", plane)
        if x == nil or not ok or type(fx) ~= "number" then W.lock, W.nose = nil, nil; return end
        W.nose = { x = x, y = y, z = z, fx = fx, fy = fy, fz = fz }
        local heli = W.craft ~= nil and W.craft.kind == "heli"
        local range, cone = if heli then 1300 else 1900, if heli then 0.80 else 0.86
        local best, score, best_d = nil, -math.huge, 0
        for _, t in candidates() do
            local tx, ty, tz = where(t)
            if tx ~= nil then
                local dx, dy, dz = tx - x, ty - y, tz - z
                local d = sqrt(dx * dx + dy * dy + dz * dz)
                local dot = if d > 1 then (dx * fx + dy * fy + dz * fz) / d else 1
                if d < range and dot > cone then
                    local s = dot - d / range * 0.25 + (if W.lock ~= nil and W.lock.t == t then 0.08 else 0) -- garde sa cible
                    if s > score then best, score, best_d = t, s, d end
                end
            end
        end
        if best == nil then
            W.lock = nil
        elseif W.lock == nil or W.lock.t ~= best then
            W.lock = { t = best, age = 0, d = best_d, on = false }
        else
            local l = W.lock
            l.age += dt
            l.d = best_d
            l.on = l.age >= 0.9
        end
    end

    -- ---------------------------------------------------------------------------
    -- Les tirs du joueur
    -- ---------------------------------------------------------------------------
    -- tout ce qu'un tir peut toucher : cibles, mais aussi l'avion de ligne, qu'il ne fallait pas viser
    local function in_range(): { any }
        local out = {}
        for _, e in A.list do
            if not e.dead and e.owner ~= "wing" and e.owner ~= "craft" then table.insert(out, e) end
        end
        for _, p in W.points or {} do
            if not p.done then table.insert(out, p) end
        end
        return out
    end

    local function touch(me: string, t: any, how: string)
        local now = M.clock()
        if t.cool ~= nil and now < t.cool then return end
        t.cool, t.hurt, t.hit_at = now + 0.8, true, now
        log("military: hit on " .. tostring(t.label or "target") .. " (" .. how .. ")")
        if t.h == nil then
            if W.on_impact ~= nil then W.on_impact(t.x, t.y, t.z) end
        elseif t.hostile or t.target then
            W.hit(me, t, 1)
        end
    end
    W.touch = touch

    function W.recent(seconds: number): boolean -- le joueur vient-il de tirer ?
        return W.fired_at ~= nil and M.clock() - W.fired_at < seconds
    end

    -- distance entre un point et le segment a-b
    local function gap(px: number, py: number, pz: number, ax: number, ay: number, az: number, bx: number, by: number, bz: number): number
        local dx, dy, dz = bx - ax, by - ay, bz - az
        local n = dx * dx + dy * dy + dz * dz
        local k = if n > 0.01 then math.clamp(((px - ax) * dx + (py - ay) * dy + (pz - az) * dz) / n, 0, 1) else 0
        return sqrt((ax + dx * k - px) ^ 2 + (ay + dy * k - py) ^ 2 + (az + dz * k - pz) ^ 2)
    end

    -- missiles du jeu : suivis un par un
    local function update_rockets(me: string, list: { any })
        local ok, h = call("WEAPON::_GET_PROJECTILE_LAUNCHED_BY_PED", "h->h", me)
        if ok and type(h) == "string" and valid(h) then
            local new = #W.rockets < 6
            for _, r in W.rockets do
                if r.h == h then new = false end
            end
            local x, y, z = pos(h)
            if new and x ~= nil then
                if not W.rocket_seen then log("military: following the game's own missiles") end
                W.rocket_seen, W.fired_at = true, M.clock()
                table.insert(W.rockets, { h = h, x = x, y = y, z = z, near = math.huge })
            end
        end
        for i = #W.rockets, 1, -1 do
            local r = W.rockets[i]
            local x, y, z = nil, nil, nil
            if valid(r.h) then x, y, z = pos(r.h) end
            local gone = x == nil
            local done = gone
            for _, t in list do
                local tx, ty, tz = where(t)
                if tx ~= nil then
                    if gone then -- disparu : il a explose la ou il allait
                        if r.t == t and r.near < 70 then touch(me, t, "missile"); break end
                    else
                        local d = gap(tx, ty, tz, r.x, r.y, r.z, x, y, z)
                        if d < r.near then r.near, r.t = d, t end
                        if d < 16 then touch(me, t, "missile"); done = true; break end
                    end
                end
            end
            if done then table.remove(W.rockets, i) else r.x, r.y, r.z = x, y, z end
        end
    end

    -- canon : la ligne de tir passe-t-elle par la cible, ou un peu devant elle ?
    local function aimed(t: any): boolean
        local n = W.nose
        local tx, ty, tz = where(t)
        if n == nil or tx == nil then return false end
        local d = sqrt((tx - n.x) ^ 2 + (ty - n.y) ^ 2 + (tz - n.z) ^ 2)
        if d > 1200 then return false end
        local vx, vy, vz = 0, 0, 0
        if t.fly ~= nil then
            vx, vy, vz = -math.sin(t.fly.h) * t.fly.v, math.cos(t.fly.h) * t.fly.v, t.fly.vz
        end
        for _, lead in { 0, d / 1600, d / 800 } do
            local x, y, z = tx + vx * lead, ty + vy * lead, tz + vz * lead
            if gap(x, y, z, n.x, n.y, n.z, n.x + n.fx * 1300, n.y + n.fy * 1300, n.z + n.fz * 1300) < 7 + d * 0.012 then return true end
        end
        return false
    end

    -- le jeu ne signale pas forcement les armes d'un appareil comme un tir du pilote : la commande de tir compte aussi
    local ATTACK = { 0xE61EDB7C, 0x1D71D7AA, 0xF4330038 } -- INPUT_VEH_PLANE_ATTACK, INPUT_VEH_FLY_ATTACK, INPUT_VEH_ATTACK
    local function firing(me: string, aboard: boolean): string?
        local ok, yes = call("PED::IS_PED_SHOOTING", "h->b", me)
        if ok and yes == true then return "shots" end
        if not aboard or not W.armed or V.panel ~= nil then return nil end
        for _, h in ATTACK do
            local ok_c, down = call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, h)
            if ok_c and down == true then return string.format("control 0x%08X", h) end
        end
        return nil
    end

    local function update_fire(me: string, list: { any }, dt: number, aboard: boolean)
        local now = M.clock()
        local how = firing(me, aboard)
        if how ~= nil then
            if W.fire_seen ~= how then
                W.fire_seen = how
                log("military: player's fire seen by " .. how)
            end
            if W.gun_at == nil or now - W.gun_at > 0.5 then W.pulse = { t = now, lock = if W.lock ~= nil and W.lock.on then W.lock.t else nil } end
            W.gun_at, W.fired_at, W.armed = now, now, true
        end
        if W.gun_at ~= nil and now - W.gun_at < 0.15 then
            for _, t in list do
                -- un appareil a ne pas viser : seul un tir confirme par le jeu l'accuse, pas la simple commande
                if (t.h == nil or t.hostile or t.target or W.fire_seen == "shots") and aimed(t) then
                    t.gun = (t.gun or 0) + dt
                    if t.gun > 0.6 then
                        t.gun = 0
                        touch(me, t, "cannon")
                    end
                end
            end
        end
        -- un tir bref sur une cible encadree en rouge, trop loin pour que le jeu calcule l'impact : un missile, on l'emmene
        local p = W.pulse
        if p ~= nil and now - p.t > 0.4 then
            W.pulse = nil
            if W.gun_at - p.t < 0.2 and not W.rocket_seen and p.lock ~= nil and p.lock.fly ~= nil and p.lock.fly.coords
                and A.alive(p.lock) and W.nose ~= nil then
                table.insert(W.shots, { t = p.lock, x = W.nose.x, y = W.nose.y, z = W.nose.z - 1.5, v = 330, age = 0, quiet = true })
            end
        end
    end

    -- explosions et degats
    local function ours(x: number, y: number, z: number): boolean -- un de nos effets ?
        local now = M.clock()
        for _, b in W.booms do
            if now - b.t < 3 and (b.x - x) ^ 2 + (b.y - y) ^ 2 + (b.z - z) ^ 2 < 70 ^ 2 then return true end
        end
        return false
    end

    local READ = { { "ENTITY::GET_ENTITY_HEALTH", "h->i32" }, { "VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32" },
        { "VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "h->f32" }, { "VEHICLE::GET_VEHICLE_PETROL_TANK_HEALTH", "h->f32" } }
    local function lost_health(e: any): number -- points perdus depuis la derniere lecture, sur 1000
        local seen = e.seen
        local now: { number }, worst = {}, 0
        for i, r in READ do
            if e.is_ped and i > 1 then break end
            local ok, v = call(r[1], r[2], e.h)
            now[i] = if ok and type(v) == "number" then v else 0
            if i == 1 and e.full == nil then e.full = max(now[1], 1) end
            if seen ~= nil and seen[i] ~= nil then
                worst = max(worst, (seen[i] - now[i]) * (if i == 1 then 1000 / e.full else 1))
            end
        end
        e.seen = now
        return worst
    end

    local function by_player(e: any, me: string, plane: string?): boolean
        for _, by in { me, plane or me } do
            local ok, yes = call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", e.h, by, true, false)
            if ok and yes == true then return true end
        end
        return false
    end

    local function update_damage(me: string, plane: string?, list: { any })
        for _, t in list do
            local x, y, z = where(t)
            if x ~= nil then
                local r = if t.h == nil then 24 elseif t.air then 22 else 12
                local ok, yes = call("FIRE::IS_EXPLOSION_IN_SPHERE", "i32,v3,f32->b", -1, x, y, z, r)
                local blast = ok and yes == true and not ours(x, y, z)
                if blast and not t.blast then touch(me, t, "explosion") end
                t.blast = blast
                if t.h ~= nil and not t.dead then
                    local loss = lost_health(t)
                    if t.cool ~= nil and M.clock() < t.cool then loss = 0 end -- le meme coup, deja compte
                    if loss > 1 then
                        if W.recent(8) or by_player(t, me, plane) or (not W.fire_seen and W.lock ~= nil and W.lock.t == t) then
                            t.loss, t.hurt = (t.loss or 0) + loss, true
                            if t.loss >= 180 then touch(me, t, "damage") end
                        elseif not t.noted then
                            t.noted = true
                            log(string.format("military: %s lost %.0f health, not from the player", tostring(t.label), loss))
                        end
                    end
                end
            end
        end
    end

    -- missiles menes par le mod : ceux de l'ailier, et ceux du joueur vers une cible hors de la simulation
    local function update_shots(me: string, dt: number)
        for i = #W.shots, 1, -1 do
            local s = W.shots[i]
            s.age += dt
            local tx, ty, tz = where(s.t)
            local over = tx == nil or s.age > 14
            if not over then
                local dx, dy, dz = (tx :: number) - s.x, ty - s.y, tz - s.z
                local d = sqrt(dx * dx + dy * dy + dz * dz)
                local step = s.v * dt
                if s.miss and d < 90 then
                    W.boom(nil, s.x, s.y, s.z, ROCKET, 0, 0)
                    over = true
                elseif d <= step + 8 then
                    W.boom(me, tx :: number, ty, tz, ROCKET, 1.0, 0.4)
                    if s.quiet then
                        touch(me, s.t, "far missile")
                    elseif s.t.h ~= nil then
                        W.hit(me, s.t, 1)
                    end
                    over = true
                else
                    s.x += dx / d * step
                    s.y += dy / d * step
                    s.z += dz / d * step
                end
            end
            if over then table.remove(W.shots, i) end
        end
    end

    -- ---------------------------------------------------------------------------
    -- Missiles qui visent le joueur
    -- ---------------------------------------------------------------------------
    function W.threat(x: number, y: number, z: number, from: any?)
        if #W.threats >= 2 then return end -- lisible, et evitable
        table.insert(W.threats, { x = x, y = y, z = z, v = 235, age = 0, near = math.huge, away = 0, from = from })
        M.tell("ALERTE", "Missile en approche ! Virage serre ou leurres.", "mil_missile")
        log("military: missile coming in")
    end

    function W.flare(): string?
        if W.flares <= 0 then return "Plus de leurres. Virez serre !" end
        if M.clock() - (W.flared or -9) < 1.2 then return nil end
        W.flared = M.clock()
        W.flares -= 1
        local tricked = false
        for _, t in W.threats do
            if not t.lost and (t.d or 0) < 1100 and M.rand() < 0.88 then t.lost, tricked = true, true end
        end
        return if tricked then "Missile leurre. Bien joue." else "Leurres largues."
    end

    local function update_threats(me: string, plane: string?, dt: number)
        for i = #W.threats, 1, -1 do
            local t = W.threats[i]
            t.age += dt
            local over = plane == nil or t.age > 13
            if plane ~= nil and not over then
                local px, py, pz = pos(plane)
                if px == nil then
                    over = true
                else
                    local dx, dy, dz = px - t.x, py - t.y, pz - t.z
                    local d = max(sqrt(dx * dx + dy * dy + dz * dz), 0.1)
                    t.d = d
                    if t.dx == nil then t.dx, t.dy, t.dz = dx / d, dy / d, dz / d end
                    if not t.lost then -- le missile ne tourne pas plus vite qu'un virage serre
                        local k = min(1, 1.5 * dt)
                        local nx, ny, nz = t.dx + (dx / d - t.dx) * k, t.dy + (dy / d - t.dy) * k, t.dz + (dz / d - t.dz) * k
                        local n = max(sqrt(nx * nx + ny * ny + nz * nz), 0.01)
                        t.dx, t.dy, t.dz = nx / n, ny / n, nz / n
                    end
                    t.x += t.dx * t.v * dt
                    t.y += t.dy * t.v * dt
                    t.z += t.dz * t.v * dt
                    if d < 12 + t.v * dt and not t.lost then
                        over = true
                        W.hull -= 34
                        W.boom(nil, t.x, t.y, t.z, ROCKET, 0, 0.9) -- sans degats : c'est la coque ci-dessous qui compte
                        if W.hull <= 0 then
                            call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", plane, 0.0)
                            M.tell("ALERTE", "Moteur detruit ! Ejectez-vous.", "mil_eject")
                        else
                            call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", plane, 200 + W.hull * 8.0)
                            M.tell("ALERTE", "Appareil touche. Coque a " .. max(0, W.hull) .. " %.")
                        end
                    else
                        t.away = if d > t.near then t.away + dt else 0
                        t.near = min(t.near, d)
                        if t.away > 1.1 or (t.lost and t.age > 2 and t.away > 0.5) then
                            over = true
                            if not t.lost then M.tell("ALERTE", "Missile evite.") end
                        end
                    end
                end
            end
            if over then table.remove(W.threats, i) end
        end
    end

    -- plane = l'appareil dont le joueur tient les commandes
    local poll = 0
    function W.update(me: string, plane: string?, dt: number)
        if plane ~= nil then
            update_lock(plane, dt)
        else
            W.lock, W.nose = nil, nil
        end
        local list = in_range()
        if #list > 0 and (plane ~= nil or W.recent(10)) then
            update_rockets(me, list)
            update_fire(me, list, dt, plane ~= nil)
            poll -= dt
            if poll <= 0 then
                poll = 0.1
                update_damage(me, plane, list)
            end
        end
        update_shots(me, dt)
        update_threats(me, plane, dt)
    end

    -- le joueur (ou son appareil) a-t-il touche cet acteur ?
    function W.shot_at(e: any, me: string, plane: string?): boolean
        return e.hurt == true or by_player(e, me, plane)
    end

    return W
end

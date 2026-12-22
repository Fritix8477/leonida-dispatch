-- Leonida Dispatch, service militaire : l'armement de l'appareil du joueur et les menaces.
--   missile guide  accroche la cible devant le nez, puis la poursuit (stock limite, vise au radar du mod)
--   bombe          tombe selon la vitesse et l'altitude ; le point d'impact est affiche avant le largage
--   leurres        trompent un missile qui approche ; un virage serre peut suffire
-- Les armes propres au jeu (canon, missiles du LAZER) marchent en plus : un acteur detruit compte, peu importe avec quoi.
return function(M: any)
    local V: any, call, valid, pos, log = M.V, M.call, M.valid, M.pos, M.log
    local A = M.A
    local W: any = { missiles = 0, bombs = 0, flares = 0, shots = {}, drops = {}, threats = {}, hull = 100, lock = nil, floor = 0 }
    local sqrt, max, min = math.sqrt, math.max, math.min
    local G = 9.81
    local ROCKET, SHELL = 38, 40 -- numeros d'explosion du jeu (GTA VI)

    function W.arm(craft: any)
        W.craft = craft
        W.missiles, W.bombs, W.flares, W.hull = craft.missiles, craft.bombs, craft.flares, 100
    end

    function W.calm() -- entre deux missions et en fin de service
        W.shots, W.drops, W.threats, W.lock, W.points, W.on_impact, W.floor = {}, {}, {}, nil, nil, nil, 0
    end

    function W.boom(me: string?, x: number, y: number, z: number, tag: number, damage: number, shake: number)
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

    -- un acteur touche par une arme du mod
    function W.hit(me: string?, e: any, force: number)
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
    -- Accrochage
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

    local function update_lock(me: string, plane: string, dt: number)
        if W.missiles <= 0 then W.lock = nil; return end
        local x, y, z = pos(plane)
        local ok, fx, fy, fz = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", plane)
        if x == nil or not ok or type(fx) ~= "number" then W.lock = nil; return end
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

    -- rend la phrase a afficher, ou nil quand le tir est parti
    function W.fire(plane: string): string?
        if W.missiles <= 0 then return "Plus de missiles. Rearmez-vous a la base." end
        local l = W.lock
        if l == nil then return "Aucune cible devant l'appareil." end
        if not l.on then return "Accrochage en cours. Gardez la cible devant vous." end
        if M.clock() - (W.fired or -9) < 0.7 then return nil end
        local x, y, z = pos(plane)
        if x == nil then return nil end
        W.fired = M.clock()
        W.missiles -= 1
        table.insert(W.shots, { t = l.t, x = x, y = y, z = z - 1.5, v = max(M.speed(plane) + 190, 300), age = 0,
            miss = M.rand() < (l.t.evade or 0) })
        log("military: missile fired at " .. tostring(l.t.label or "point"))
        return nil
    end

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
                s.d = d
                if s.miss and d < 90 then
                    W.boom(nil, s.x, s.y, s.z, ROCKET, 0, 0)
                    M.tell("ARMEMENT", "Missile leurre par la cible. Retentez votre chance.")
                    over = true
                elseif d <= step + 8 then
                    W.boom(me, tx :: number, ty, tz, ROCKET, 1.0, 0.4)
                    if s.t.h ~= nil then
                        W.hit(me, s.t, 1)
                    elseif W.on_impact ~= nil then
                        W.on_impact(tx :: number, ty, tz)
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
    -- Bombes
    -- ---------------------------------------------------------------------------
    local function velocity(plane: string): (number, number, number)
        local ok, x, y, z = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", plane, 0)
        if ok and type(x) == "number" then return x, y, z end
        return 0, 0, 0
    end

    -- ou tomberait une bombe lachee maintenant
    function W.impact_point(plane: string): (number?, number, number)
        local x, y, z = pos(plane)
        if x == nil then return nil, 0, 0 end
        local h = z - 2 - W.floor
        if h < 15 then return nil, 0, 0 end
        local vx, vy, vz = velocity(plane)
        local t = (vz + sqrt(vz * vz + 2 * G * h)) / G
        return x + vx * t, y + vy * t, W.floor
    end

    function W.bomb(plane: string): string?
        if W.bombs <= 0 then return "Plus de bombes. Rearmez-vous a la base." end
        if M.clock() - (W.dropped or -9) < 0.3 then return nil end
        local x, y, z = pos(plane)
        if x == nil then return nil end
        if z - W.floor < 40 then return "Trop bas pour larguer. Prenez de l'altitude." end
        W.dropped = M.clock()
        W.bombs -= 1
        local vx, vy, vz = velocity(plane)
        table.insert(W.drops, { x = x, y = y, z = z - 2, vx = vx, vy = vy, vz = vz, poll = 0, g = W.floor, age = 0 })
        log("military: bomb released")
        return nil
    end

    local function burst(me: string, x: number, y: number, z: number)
        W.boom(me, x, y, z + 0.5, SHELL, 1.0, 0.6)
        W.boom(me, x + 6, y + 3, z + 0.5, ROCKET, 1.0, 0)
        W.boom(me, x - 5, y - 5, z + 0.5, ROCKET, 1.0, 0)
        for _, e in A.list do
            if e.hostile and not e.dead then
                local ex, ey, ez = pos(e.h)
                if ex ~= nil and (ex - x) ^ 2 + (ey - y) ^ 2 + (ez - z) ^ 2 < 30 ^ 2 then W.hit(me, e, 3) end
            end
        end
        if W.on_impact ~= nil then W.on_impact(x, y, z) end
    end

    local function update_drops(me: string, dt: number)
        for i = #W.drops, 1, -1 do
            local b = W.drops[i]
            b.age += dt
            b.vz -= G * dt
            b.x += b.vx * dt
            b.y += b.vy * dt
            b.z += b.vz * dt
            b.poll -= dt
            if b.poll <= 0 then
                b.poll = 0.12
                local g = V.ground_z(b.x, b.y, b.z)
                b.g = if g ~= nil then g else W.floor
            end
            if b.z <= b.g + 0.5 or b.age > 25 then
                table.remove(W.drops, i)
                if b.age <= 25 then burst(me, b.x, b.y, max(b.g, b.z)) end
            end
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
    function W.update(me: string, plane: string?, dt: number)
        if plane ~= nil then
            update_lock(me, plane, dt)
        else
            W.lock = nil
        end
        update_shots(me, dt)
        update_drops(me, dt)
        update_threats(me, plane, dt)
    end

    -- le joueur (ou son appareil) a-t-il touche cet acteur ?
    function W.shot_at(e: any, me: string, plane: string?): boolean
        for _, s in W.shots do
            if s.t == e and (s.d or 999) < 60 then return true end
        end
        for _, by in { me, plane or me } do
            local ok, yes = call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", e.h, by, true, false)
            if ok and yes == true then return true end
        end
        return false
    end

    return W
end

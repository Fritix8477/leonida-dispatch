-- Leonida Patrol: traffic makes room (user wish 2026-12-14, "mach es" for new AI natives).
-- On duty, while the player's car runs its light bar, cars ahead of it in the same direction pull to the right and wait
-- until the patrol car has passed; at a traffic stop, cars that drive toward the stopped cars are halted for a few seconds.
-- The game's nearby-vehicle list only reaches 50-66 m, so the range of 100 m is what the list gives (C.YIELD_RANGE_M caps it).
-- Natives: TASK_VEHICLE_DRIVE_TO_COORD (h,h,v3,f32,i32,u64,i32,f32,f32->, as the pull-over), VEHICLE::BRING_VEHICLE_TO_HALT
-- (h,f32,i32,b,b->, as the scene units), TASK_VEHICLE_DRIVE_WANDER (release). An error switches the group off for the session
-- (V.ai "yield" / "yield_halt"). Never touches our own cars (suspect, backup, scene units, waiting suspect, shop cars) or police.
-- Log prefix: "yield:". Untested in game.
-- With the Rust plugin (plugins/leonida_rs.asi) Luau only finds the cars and says which may get orders; the plugin
-- orders them (LeonidaRust/src/yield.rs, its copy of the C.YIELD_* numbers) and reports the held ones into V.yielding.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, pos, valid = M.log, M.call, M.pos, M.valid
    local dist_between, vehicle_of, driver_of, is_dead, is_cop_quiet = M.dist_between, M.vehicle_of, M.driver_of, M.is_dead, M.is_cop_quiet
    local speed = M.speed

    C.YIELD_ON = vise.storage.get("yield_traffic") ~= false
    C.YIELD_RANGE_M = 100 -- (the list itself ends at about 60 m)
    C.YIELD_MIN_M = 7 -- closer than this: no time to pull aside
    C.YIELD_MAX_CARS = 6
    C.YIELD_CHECK_S = 0.3
    C.YIELD_AHEAD_DOT = 0.55 -- the car lies in front of the patrol car (cosine of the angle)
    C.YIELD_SAME_WAY_DOT = 0.2 -- and drives about the same way (oncoming traffic is left alone)
    C.YIELD_SIDE_M = 4 -- it waits this far beside its lane
    C.YIELD_LANE_M = 1.5 -- further left of the patrol car's line than this: it goes left, out of the way
    C.YIELD_STOPPED_M = 5 -- this close to its spot at the side: it stops and waits
    C.YIELD_MAX_S = 20 -- never longer than this in one go
    C.YIELD_AGAIN_S = 15 -- a car that was let go is not asked again for this long
    C.YIELD_STOP_RADIUS_M = 70 -- traffic stop: cars this close to the stopped cars that drive toward them are halted
    C.YIELD_HALT_S = 4 -- (halt duration given to the game; repeated while the stop lasts)

    V.yielding = {} :: { [string]: any } -- vehicle -> { drv, t, mode }
    V.yield_cool = {} :: { [string]: number }
    V.yield_due = {} :: { [string]: number } -- vehicle -> when its driver has noticed us
    local check_t = 0.0
    local seen_n = -1

    local function ours(h: string): boolean
        local s = M.stop()
        if s ~= nil and (h == s.vehicle or h == s.driver) then
            return true
        end
        if V.event ~= nil and (V.event :: any).car == h then
            return true -- the traffic offender is about to be stopped
        end
        if V.is_backup_car(h) then
            return true
        end
        if V.sp ~= nil and h == (V.sp :: any).car then
            return true
        end
        if V.ghost ~= nil and V.ghost.veh == h then
            return true
        end
        for _, sv in V.services do
            for _, u in sv.units do
                if u.car == h then
                    return true
                end
            end
            for _, a in sv.actors do
                if a.car == h then
                    return true
                end
            end
        end
        if V.scene ~= nil then
            for _, a in (V.scene :: any).actors do
                if a.car == h then
                    return true
                end
            end
        end
        for _, p in M.prisoners() do
            if vehicle_of(p.ped) == h then
                return true
            end
        end
        return V.shop_is_stashed ~= nil and V.shop_is_stashed(h)
    end

    local function forward(h: string): (number?, number?)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", h)
        if ok and type(fx) == "number" and type(fy) == "number" then
            return fx, fy
        end
        return nil, nil
    end

    -- let a car go on (it may already be gone)
    local function release(veh: string, y: any, why: string)
        V.yielding[veh] = nil
        V.yield_cool[veh] = M.clock()
        if not ours(veh) and valid(y.drv) and valid(veh) and not is_dead(y.drv) and driver_of(veh) == y.drv then
            V.ai("yield", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", y.drv, veh, 14.0, C.STYLE_NORMAL, false)
        end
        log(string.format("yield: a car is let go (%s, %.0f s)", why, y.t))
    end

    local function lua_release_all(why: string)
        for veh, y in V.yielding do
            release(veh, y, why)
        end
    end

    -- the car the patrol works from: the player's own car with the light bar on, else the car at a traffic stop
    local function source(me: string): (string?, string?)
        local car = vehicle_of(me)
        if car ~= nil and driver_of(car) == me then
            local ok, lit = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
            if ok and lit == true then
                return car, "lights"
            end
        end
        local s = M.stop()
        if s ~= nil and not s.foot and s.stage == "stopped" and s.vehicle ~= nil and valid(s.vehicle) and dist_between(me, s.vehicle) < 45 then
            return s.vehicle, "stop"
        end
        return nil, nil
    end

    local function lua_update(me: string, step: number)
        local now = M.clock()
        local src, mode = source(me)
        -- cars already yielding: time, and when the patrol car has passed
        local mx, my = pos(me)
        for veh, y in V.yielding do
            y.t += step
            local drop: string? = nil
            if not valid(veh) or not valid(y.drv) or is_dead(y.drv) then
                V.yielding[veh] = nil
            elseif ours(veh) then
                V.yielding[veh] = nil -- became the stop's car meanwhile: no more orders from here
            elseif y.t > C.YIELD_MAX_S then
                drop = "time is up"
            elseif src == nil then
                drop = "lights are off"
            elseif y.mode == "stop" then
                V.ai("yield_halt", "VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", veh, 8.0, C.YIELD_HALT_S, false, false) -- the halt runs out: again
            elseif mode == "lights" and mx ~= nil then
                local vx, vy = pos(veh)
                if y.tx ~= nil and vx ~= nil then
                    local ex, ey = (vx :: number) - y.tx, (vy :: number) - y.ty
                    y.parked = y.parked or ex * ex + ey * ey < C.YIELD_STOPPED_M * C.YIELD_STOPPED_M
                    if y.parked then -- short halts, so it drives off soon after the release
                        V.ai("yield_halt", "VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", veh, 8.0, 1, false, false)
                    end
                end
                local fx, fy = forward(src :: string)
                if vx ~= nil and fx ~= nil and (((vx :: number) - (mx :: number)) * (fx :: number) + ((vy :: number) - (my :: number)) * (fy :: number)) < -12 then
                    drop = "the patrol car has passed"
                end
            end
            if drop ~= nil then
                release(veh, y, drop)
            end
        end
        if src == nil then
            table.clear(V.yield_due)
            return
        end
        local sx, sy = pos(src :: string)
        local sfx, sfy = forward(src :: string)
        if sx == nil or sfx == nil then
            return
        end
        local count = 0
        for _ in V.yielding do
            count += 1
        end
        local mine = vehicle_of(me)
        for _, veh in M.nearby_vehicles(me) do
            if count >= C.YIELD_MAX_CARS then
                break
            end
            local last = V.yield_cool[veh]
            if veh ~= mine and veh ~= src and V.yielding[veh] == nil and (last == nil or now - last > C.YIELD_AGAIN_S) then
                local drv = driver_of(veh)
                local vx, vy = pos(veh)
                if drv ~= nil and drv ~= me and vx ~= nil and not is_dead(drv) and not is_cop_quiet(drv) and not ours(veh) and speed(veh) > 1.0 then
                    local dx, dy = (vx :: number) - (sx :: number), (vy :: number) - (sy :: number)
                    local d = math.sqrt(dx * dx + dy * dy)
                    local vfx, vfy = forward(veh)
                    if d >= C.YIELD_MIN_M and d <= C.YIELD_RANGE_M and vfx ~= nil then
                        if mode == "lights" then
                            local ahead = (dx * (sfx :: number) + dy * (sfy :: number)) / d
                            local same = (vfx :: number) * (sfx :: number) + (vfy :: number) * (sfy :: number)
                            if ahead >= C.YIELD_AHEAD_DOT and same >= C.YIELD_SAME_WAY_DOT then
                                -- drivers notice us one after another: near ones first, each a bit differently
                                local due = V.yield_due[veh]
                                if due == nil then
                                    V.yield_due[veh] = now + 0.2 + d / 60 + math.random() * 0.6
                                elseif now >= due then
                                    local z = select(3, pos(veh))
                                    local v = speed(veh)
                                    local step_m = math.clamp(v * 2.5, 18, 45) -- fast cars get more road to slow down
                                    -- cars left of the patrol car must not cross its path to the right
                                    local lat = dx * (sfy :: number) - dy * (sfx :: number) -- > 0: right of the patrol car
                                    local side = if lat < -C.YIELD_LANE_M then -C.YIELD_SIDE_M else C.YIELD_SIDE_M
                                    local tx = (vx :: number) + (vfx :: number) * step_m + (vfy :: number) * side
                                    local ty = (vy :: number) + (vfy :: number) * step_m - (vfx :: number) * side
                                    if V.ai("yield", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
                                        drv, veh, tx, ty, (z :: number), math.clamp(v * 0.7, 5, 14), 1, 0, C.STYLE_NORMAL, 2.5, 12.0) then
                                        V.yield_due[veh] = nil
                                        V.yielding[veh] = { drv = drv, t = 0.0, mode = mode, tx = tx, ty = ty }
                                        count += 1
                                    end
                                end
                            end
                        elseif d <= C.YIELD_STOP_RADIUS_M then
                            -- drives toward the stopped cars: halt it (the game lets it go on after the duration)
                            local toward = (-dx * (vfx :: number) - dy * (vfy :: number)) / d
                            if toward >= C.YIELD_AHEAD_DOT then
                                if V.ai("yield_halt", "VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", veh, 8.0, C.YIELD_HALT_S, false, false) then
                                    V.yielding[veh] = { drv = drv, t = 0.0, mode = mode }
                                    count += 1
                                end
                            end
                        end
                    end
                end
            end
        end
        if count ~= seen_n then
            seen_n = count
            log(string.format("yield: %d car(s) make room (%s)", count, tostring(mode)))
        end
    end

    -- Rust path ---------------------------------------------------------------
    local rs_ready, rs_live, rs_ping = false, false, 0.0
    local rs_drv: { [string]: string } = {} -- vehicle -> the driver it was last sent with
    local rs_had_src = false

    -- "<veh>:<drv>", "<veh>:-" when the driver left the car (held, but no order on release)
    local function entry(veh: string, drv: string): string
        return V.hex(veh) .. ":" .. (if driver_of(veh) == drv then V.hex(drv) else "-")
    end

    -- a held car the plugin may still touch
    local function alive(veh: string, drv: string): boolean
        return valid(veh) and valid(drv) and not is_dead(drv) and not ours(veh)
    end

    local function rs_release_all(why: string)
        local all = table.clone(rs_drv) -- also cars ordered this moment, their report is still on the way
        for veh, y in V.yielding do
            all[veh] = y.drv
        end
        local list: { string } = {}
        for veh, drv in all do
            if alive(veh, drv) then
                table.insert(list, entry(veh, drv))
            end
        end
        table.clear(V.yielding)
        table.clear(rs_drv)
        rs_had_src = false
        vise.events.emit("lp.rs.yield.release", why .. "|" .. table.concat(list, " "))
    end

    local function rs_update(me: string, step: number)
        local src, mode = source(me)
        if src == nil and next(V.yielding) == nil and not rs_had_src then
            return
        end
        rs_had_src = src ~= nil
        table.clear(rs_drv)
        local list: { string } = {}
        for veh, y in V.yielding do
            if alive(veh, y.drv) then
                rs_drv[veh] = y.drv
                table.insert(list, entry(veh, y.drv))
            else
                V.yielding[veh] = nil -- left out of the message: the plugin forgets it too
            end
        end
        if src ~= nil then
            local mine = vehicle_of(me)
            for _, veh in M.nearby_vehicles(me) do
                if veh ~= mine and veh ~= src and V.yielding[veh] == nil then
                    local drv = driver_of(veh)
                    if drv ~= nil and drv ~= me and not is_dead(drv) and not is_cop_quiet(drv) and not ours(veh) then
                        rs_drv[veh] = drv
                        table.insert(list, V.hex(veh) .. ":" .. V.hex(drv))
                    end
                end
            end
        end
        vise.events.emit("lp.rs.yield.step", string.format("%.3f %.3f %s %s %s %s", M.clock(), step, mode or "-",
            V.hex(me), if src ~= nil then V.hex(src) else "-", table.concat(list, " ")))
    end

    function V.yield_release_all(why: string)
        if rs_live then
            rs_release_all(why)
        else
            lua_release_all(why)
        end
    end

    -- the pong carries the names of the plugin's ready modules; the callback only remembers it
    vise.events.on("lp.rs.pong", function(ready: any)
        if not rs_ready and string.find(tostring(ready), "%f[%w_]yield%f[^%w_]") then
            rs_ready = true
            vise.events.emit("lp.rs.yield.reset")
            log("yield: rust plugin ready")
        end
    end)

    -- the cars the plugin holds, after each step (the main script reads V.yielding)
    vise.events.on("lp.rs.yield.state", function(held: any)
        if not rs_live then
            return
        end
        local now_held: { [string]: any } = {}
        for hex in string.gmatch(tostring(held), "%x+") do
            local veh = V.unhex(hex)
            if veh ~= nil then
                local drv = rs_drv[veh] or (V.yielding[veh] ~= nil and V.yielding[veh].drv)
                if drv then
                    now_held[veh] = { drv = drv }
                end
            end
        end
        table.clear(V.yielding)
        for veh, y in now_held do
            V.yielding[veh] = y
        end
    end)

    function V.update_yield(me: string, dt: number)
        if not rs_ready then
            rs_ping -= dt
            if rs_ping <= 0 then
                rs_ping = 5.0
                vise.events.emit("lp.rs.ping")
            end
        elseif not rs_live then
            lua_release_all("rust takes over") -- cars the Lua path still holds
            rs_live = true
        end
        if not C.YIELD_ON or V.ai_off.yield then
            if next(V.yielding) ~= nil then
                V.yield_release_all("switched off")
            end
            return
        end
        check_t += dt
        if check_t < C.YIELD_CHECK_S then
            return
        end
        local step = check_t
        check_t = 0.0
        if rs_live then
            rs_update(me, step)
        else
            lua_update(me, step)
        end
    end
end

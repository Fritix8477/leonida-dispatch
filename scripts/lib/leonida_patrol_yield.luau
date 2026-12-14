-- Leonida Patrol: traffic makes room (user wish 2026-12-14, "mach es" for new AI natives).
-- On duty, while the player's car runs its light bar, cars ahead of it in the same direction pull to the right and wait
-- until the patrol car has passed; at a traffic stop, cars that drive toward the stopped cars are halted for a few seconds.
-- The game's nearby-vehicle list only reaches 50-66 m, so the range of 100 m is what the list gives (C.YIELD_RANGE_M caps it).
-- Natives: TASK_VEHICLE_DRIVE_TO_COORD (h,h,v3,f32,i32,u64,i32,f32,f32->, as the pull-over), VEHICLE::BRING_VEHICLE_TO_HALT
-- (h,f32,i32,b,b->, as the scene units), TASK_VEHICLE_DRIVE_WANDER (release). An error switches the group off for the session
-- (V.ai "yield" / "yield_halt"). Never touches our own cars (suspect, backup, scene units, waiting suspect, shop cars) or police.
-- Log prefix: "yield:". Untested in game.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, pos, valid = M.log, M.call, M.pos, M.valid
    local dist_between, vehicle_of, driver_of, is_dead, is_cop_quiet = M.dist_between, M.vehicle_of, M.driver_of, M.is_dead, M.is_cop_quiet
    local speed = M.speed

    C.YIELD_ON = vise.storage.get("yield_traffic") ~= false
    C.YIELD_RANGE_M = 100 -- (the list itself ends at about 60 m)
    C.YIELD_MIN_M = 7 -- closer than this: no time to pull aside
    C.YIELD_MAX_CARS = 6
    C.YIELD_CHECK_S = 0.6
    C.YIELD_AHEAD_DOT = 0.55 -- the car lies in front of the patrol car (cosine of the angle)
    C.YIELD_SAME_WAY_DOT = 0.2 -- and drives about the same way (oncoming traffic is left alone)
    C.YIELD_SIDE_M = 4 -- it waits this far to the right of its lane
    C.YIELD_STEP_M = 22 -- ... this far ahead
    C.YIELD_MAX_S = 20 -- never longer than this in one go
    C.YIELD_AGAIN_S = 15 -- a car that was let go is not asked again for this long
    C.YIELD_STOP_RADIUS_M = 70 -- traffic stop: cars this close to the stopped cars that drive toward them are halted
    C.YIELD_HALT_S = 4 -- (halt duration given to the game; repeated while the stop lasts)

    V.yielding = {} :: { [string]: any } -- vehicle -> { drv, t, mode }
    V.yield_cool = {} :: { [string]: number }
    local check_t = 0.0
    local seen_n = -1

    local function ours(h: string): boolean
        local s = M.stop()
        if s ~= nil and (h == s.vehicle or h == s.driver) then
            return true
        end
        if V.backup ~= nil and h == (V.backup :: any).car then
            return true
        end
        if V.pre ~= nil and h == (V.pre :: any).car then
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
        if valid(y.drv) and valid(veh) and not is_dead(y.drv) and driver_of(veh) == y.drv then
            V.ai("yield", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", y.drv, veh, 14.0, C.STYLE_NORMAL, false)
        end
        log(string.format("yield: a car is let go (%s, %.0f s)", why, y.t))
    end

    function V.yield_release_all(why: string)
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

    function V.update_yield(me: string, dt: number)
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
        local now = M.clock()
        local src, mode = source(me)
        -- cars already yielding: time, and when the patrol car has passed
        local mx, my = pos(me)
        for veh, y in V.yielding do
            y.t += step
            local drop: string? = nil
            if not valid(veh) or not valid(y.drv) or is_dead(y.drv) then
                V.yielding[veh] = nil
            elseif y.t > C.YIELD_MAX_S then
                drop = "time is up"
            elseif src == nil then
                drop = "lights are off"
            elseif y.mode == "stop" then
                V.ai("yield_halt", "VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", veh, 8.0, C.YIELD_HALT_S, false, false) -- the halt runs out: again
            elseif mode == "lights" and mx ~= nil then
                local vx, vy = pos(veh)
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
                                local z = select(3, pos(veh))
                                local tx = (vx :: number) + (vfx :: number) * C.YIELD_STEP_M + (vfy :: number) * C.YIELD_SIDE_M
                                local ty = (vy :: number) + (vfy :: number) * C.YIELD_STEP_M - (vfx :: number) * C.YIELD_SIDE_M
                                if V.ai("yield", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
                                    drv, veh, tx, ty, (z :: number), 6.0, 1, 0, C.STYLE_NORMAL, 2.5, 12.0) then
                                    V.yielding[veh] = { drv = drv, t = 0.0, mode = mode }
                                    count += 1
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
end

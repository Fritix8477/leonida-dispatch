-- Leonida Dispatch: what drivers do on patrol without a call (blocks for leonida_dispatch/rue/world): run red lights,
-- speed, drive carelessly, floor it when they see you, or lose their car to a thief.
-- Nothing tells the player (user 2026-12-28): no message, no marker. You see it, or it drives on.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local hint, valid, is_dead, pick = M.hint, M.valid, M.is_dead, M.pick
    local dist_between, vehicle_of, speed = M.dist_between, M.vehicle_of, M.speed

    C.TRAFFIC_LIFE_S = 70
    C.TRAFFIC_GONE_M = 180

    local function drive(drv: string, car: string, v: number, style: number): boolean
        return V.ai("event", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", drv, car, v, style, false)
    end

    -- The officer goes after a car that is getting away: the light bar on close behind it, or pulled over.
    -- Only now it is a pursuit.
    local function after_it(e: any, me: string, kind: any): boolean
        local s = M.stop()
        local mine = vehicle_of(me)
        if s == nil and mine ~= nil and V.lights_veh == mine and dist_between(me, e.car) < 60 then
            V.let_go(e, e.car)
            V.let_go(e, e.drv)
            M.begin_stop(kind, e.car, e.drv, "locate")
        elseif s == nil or s.vehicle ~= e.car then
            return false
        else
            V.let_go(e, e.car)
            V.let_go(e, e.drv)
        end
        s = M.stop()
        s.record.stolen = s.record.stolen or kind.stolen == 1
        if s.stage ~= "pursuit" then
            M.start_pursuit(s, me)
        end
        return true
    end
    local function get_away(e: any, dt: number)
        e.again -= dt
        if e.again <= 0 then
            e.again = 6.0
            drive(e.drv, e.car, 30.0, C.STYLE_RUSHED)
        end
    end

    -- the officer sees an offence and pulls the car over
    local function offence(name: string, title: string, v: number)
        V.happening({ name = name, title = title, weight = 1, traffic = true, life = C.TRAFFIC_LIFE_S, far = C.TRAFFIC_GONE_M,
            start = function(e: any, me: string): boolean
                local list: { any } = {}
                for _, c in V.traffic_near(me, 20, 75) do
                    if speed(c.h) > 3 then
                        table.insert(list, c)
                    end
                end
                if #list == 0 then
                    return false
                end
                local c = pick(list)
                V.take(e, c.h)
                V.take(e, c.drv)
                -- rushed style (stops for the car ahead, no ramming), not the flee style (2026-12-14: too hard and odd)
                if not drive(c.drv, c.h, v, C.STYLE_RUSHED) then
                    return false
                end
                e.car, e.drv, e.again = c.h, c.drv, 6.0
                V.plate_of(c.h)
                return true
            end,
            tick = function(e: any, me: string, dt: number): string?
                if not valid(e.car) or not valid(e.drv) then
                    return "car gone"
                end
                local now = speed(e.car)
                if now > v + 8 and not e.too_fast then -- user 2026-12-28: one came "like a rocket"; ordered are v m/s
                    e.too_fast = true
                    M.log(string.format("event: %s: the car does %.0f m/s, ordered %.0f", name, now, v))
                end
                local s = M.stop()
                if s ~= nil and s.vehicle == e.car then
                    -- the officer pulled it over: the stop is justified, the offence is on the record
                    s.record.event_kind = name
                    local xp = C.XP["event_" .. name]
                    M.add_xp(xp, "witnessed " .. name .. ", car stopped")
                    hint("JUSTIFIED STOP", "You saw it yourself. +" .. tostring(xp) .. " XP", 5)
                    V.let_go(e, e.car)
                    V.let_go(e, e.drv)
                    return "stopped by the officer"
                end
                -- the light bar is on and close behind: the driver calms down (slow, normal style) so a stop is easy
                local mine = vehicle_of(me)
                if not e.calm and mine ~= nil and V.lights_veh == mine and dist_between(me, e.car) < 60 then
                    e.calm, e.again = true, 0.0
                end
                e.again -= dt
                if e.again <= 0 then -- keep it driving the same way
                    e.again = 6.0
                    drive(e.drv, e.car, if e.calm then 9.0 else v, if e.calm then C.STYLE_NORMAL else C.STYLE_RUSHED)
                end
                return nil
            end,
            stop = function(e: any, _why: string)
                for _, h in e.held do
                    if h == e.drv and valid(e.car) and not is_dead(h) then
                        drive(h, e.car, 12.0, C.STYLE_NORMAL)
                    end
                end
            end })
    end
    offence("redlight", "Car runs red lights", 14.0)
    offence("speed", "Speeding car", 24.0)
    offence("reckless", "Careless driver", 18.0)

    local PANIC = V.add_kind({ id = "panic", title = "Fleeing driver", flee = 1, warrant = 0.45, contraband = 0.45,
        guilty = true, stopped_title = "Stopped after a chase", stopped_text = "Walk up and find out why they ran" })
    local CARJACK = V.add_kind({ id = "carjack", title = "Carjacking", flee = 1, warrant = 0.4, stolen = 1 })

    -- somebody with a reason sees the patrol car and is gone
    V.happening({ name = "panic", title = "Driver sees you and floors it", weight = 1.2, from = "car", traffic = true, life = C.TRAFFIC_LIFE_S, far = C.TRAFFIC_GONE_M,
        start = function(e: any, me: string): boolean
            local list = V.traffic_near(me, 8, 55)
            if #list == 0 then
                return false
            end
            local c = pick(list)
            V.take(e, c.h)
            V.take(e, c.drv)
            e.car, e.drv, e.again = c.h, c.drv, 0.0
            return true
        end,
        tick = function(e: any, me: string, dt: number): string?
            if not valid(e.car) or not valid(e.drv) or is_dead(e.drv) then
                return "car gone"
            elseif after_it(e, me, PANIC) then
                return "chase"
            end
            get_away(e, dt)
            return nil
        end })

    -- a thief on foot gets into somebody's waiting car
    V.happening({ name = "carjack", title = "Carjacking in front of you", weight = 1, night = 1.5, traffic = true, life = C.TRAFFIC_LIFE_S, far = C.TRAFFIC_GONE_M,
        start = function(e: any, me: string): boolean
            for _, c in V.traffic_near(me, 8, 60) do
                if speed(c.h) < 1 then
                    for _, h in V.passers(me, 5, 65) do
                        if dist_between(h, c.h) < 14 then
                            for _, x in { c.h, c.drv, h } do
                                V.take(e, x)
                            end
                            e.car, e.victim, e.thief, e.again = c.h, c.drv, h, 0.0
                            M.call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", c.h, true)
                            return true
                        end
                    end
                end
            end
            return false
        end,
        tick = function(e: any, me: string, dt: number): string?
            if not valid(e.car) or not valid(e.thief) or is_dead(e.thief) then
                return "it failed"
            elseif e.away then
                if after_it(e, me, CARJACK) then
                    return "chase"
                end
                get_away(e, dt)
                return nil
            end
            if vehicle_of(e.thief) == e.car then
                M.call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", e.car, false)
                M.call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", e.car, true, true, false)
                e.away, e.drv, e.again = true, e.thief, 0.0
                return nil
            end
            e.again -= dt
            if e.again <= 0 then
                e.again = 3.0
                if e.out then
                    V.ai("board", "TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", e.thief, e.car, 10000, -1, 2.0, 1)
                else
                    V.walk_to(e.thief, e.car, 1.5, true)
                end
            end
            if not e.out and dist_between(e.thief, e.car) < 4 then
                e.out, e.again = true, 1.5
                if not V.ai("leave", "TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", e.victim, 0, 0) then
                    return "the driver stays in"
                end
            end
            return nil
        end,
        stop = function(e: any, _why: string)
            if not e.away and valid(e.car) and not V.is_suspect(e.car) then
                M.call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", e.car, false)
                if vehicle_of(e.victim) == nil and valid(e.victim) and not is_dead(e.victim) then
                    V.ai("board", "TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", e.victim, e.car, 20000, -1, 1.0, 1)
                end
            end
        end })
end

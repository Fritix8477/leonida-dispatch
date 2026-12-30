-- Leonida Dispatch: shots out of a moving car in a pursuit. The mind decides (plugins-source/leonida_rs/src/suspect/behaviours/shoot_drive.rs),
-- V.shoot_drive carries it out: a passenger shoots if there is one, else the driver does and then gets the flee order again.
-- TASK_DRIVE_BY (user-approved 2026-12-27), read from the game's code (0x4BFC960): who, target person, target car (one of the
-- two must be empty), a point (with a person: from their middle), reach in metres, a number up to 100 (accuracy or how often: as in
-- the older games), true = a driver keeps driving meanwhile, firing pattern (0 = the game's own for drive-bys).
-- IS_PED_DOING_DRIVEBY "h->b" (same approval) only tells the log why no shot came.

type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, valid, is_dead = M.log, M.hint, M.valid, M.is_dead
    local dist_between, vehicle_of = M.dist_between, M.vehicle_of

    C.CAR_SHOTS_M = 45
    C.CAR_SHOTS_S = 7 -- a passenger
    C.CAR_SHOTS_DRIVER_S = 6 -- the driver
    C.CAR_SHOTS_WAIT_S = 4 -- for the pistol from the plugin
    C.CAR_SHOTS_REACH_M = 80.0
    C.CAR_SHOTS_AIM = 40

    local now: any = nil -- { s, m = who shoots (a stop), t, ready, shooting }

    local function fleeing(s: Stop): boolean
        return M.stop() == s and s.stage == "pursuit" and vehicle_of(s.driver) == s.vehicle
    end
    local function can_shoot(m: Stop, car: string): boolean
        return valid(m.driver) and not is_dead(m.driver) and not m.cuffed and not m.compliant and vehicle_of(m.driver) == car
    end

    local function finish(me: string?)
        local n = now
        now = nil
        if n == nil or not n.shooting or not valid(n.m.driver) or is_dead(n.m.driver) then
            return
        end
        if n.m ~= n.s then
            M.call("TASK::CLEAR_PED_TASKS", "h,b->", n.m.driver, true)
        elseif me ~= nil and fleeing(n.s) then
            n.s.ai_timer = 0
            n.s.ai_ok = V.flee(n.s.vehicle, n.s.driver, me, 0)
        end
    end

    -- true = it started, or somebody is at it already
    function V.shoot_drive(s: Stop, me: string): boolean
        if now ~= nil then
            return true
        end
        if V.ai_off.carshots or V.native_give == nil or not fleeing(s) or dist_between(me, s.vehicle) > C.CAR_SHOTS_M then
            return false
        end
        local who = s
        for _, m in V.mates do
            if m.mate and m.stage == "stopped" and can_shoot(m, s.vehicle) then
                who = m
                break
            end
        end
        local n: any = { s = s, m = who, t = 0.0, ready = false, shooting = false }
        now = n
        V.native_give(who.driver, "pistol", { on_done = function()
            n.ready = true
        end })
        return true
    end

    function V.update_car_shots(me: string, dt: number)
        if V.want_car_shots then -- the test menu
            V.want_car_shots = false
            local s = M.stop()
            if s == nil or not V.shoot_drive(s, me) then
                hint("TEST", "Needs a car that is fleeing from you, close by.", 5)
            end
        end
        local n = now
        if n == nil then
            return
        end
        if not fleeing(n.s) or not can_shoot(n.m, n.s.vehicle) then
            finish(me)
            return
        end
        n.t += dt
        local driver = n.m == n.s
        if n.shooting then
            local ok, fires = M.call("PED::IS_PED_SHOOTING", "h->b", n.m.driver)
            if ok and fires == true and not n.fired then
                n.fired = true
                n.m.record.armed, n.m.record.attacked = true, true
                n.m.record.carry = n.m.record.carry or { text = "a loaded handgun with no permit", arrest = true }
                n.s.record.attacked = true -- the one at the wheel is part of it
                log(string.format("carshots: first shot after %.1f s", n.t))
                hint("SHOTS FIRED", "They are shooting at you from the car!", 5)
            end
            if not n.aimed then
                local ok_a, aims = M.call("PED::IS_PED_DOING_DRIVEBY", "h->b", n.m.driver)
                n.aimed = ok_a and aims == true
            end
            if n.t > (if driver then C.CAR_SHOTS_DRIVER_S else C.CAR_SHOTS_S) then
                if not n.fired then
                    log("carshots: no shot came, " .. (if n.aimed then "but the drive-by ran" else "the drive-by never started"))
                    V.brain_failed(n.s, "shoot_drive")
                end
                finish(me)
            end
            return
        end
        if not n.ready then
            if n.t > C.CAR_SHOTS_WAIT_S then
                log("carshots: no pistol came")
                now = nil
                V.brain_failed(n.s, "shoot_drive")
            end
            return
        end
        -- in the log before the call: a crash would show who did it
        log("carshots: " .. n.m.record.name .. (if driver then " (driver)" else " (passenger)") .. " shoots from the moving car")
        if not V.ai("carshots", "TASK::TASK_DRIVE_BY", "h,h,u64,u64,v3,f32,i32,b,u32->", n.m.driver, me, 0, 0, 0.0, 0.0, 0.0,
            C.CAR_SHOTS_REACH_M, C.CAR_SHOTS_AIM, true, 0) then
            now = nil
            V.brain_failed(n.s, "shoot_drive")
            return
        end
        n.shooting, n.t = true, 0.0
    end

    V.system({ name = "carshots", order = 275, tick = V.update_car_shots, off = function(_reason: string)
        finish(nil)
    end })
end

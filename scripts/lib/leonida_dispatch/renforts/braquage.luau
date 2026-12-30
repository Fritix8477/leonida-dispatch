-- Leonida Dispatch: colleagues who get out and help. After a pursuit they hold the driver at gunpoint, and they fire
-- back when he attacks. Used by the backup units (backup.luau) and the patrol partner (partner.luau).

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, valid = M.log, M.call, M.valid
    local vehicle_of, is_dead = M.vehicle_of, M.is_dead

    C.AIM_STAND_M = 6 -- this far from the suspect's car
    C.AIM_AGAIN_S = 5
    C.HELP_OUT_S = 2.5 -- between two orders to leave the car
    -- Read from the game's own code (1.0.2.1): officer, where to, who to aim at, pace, distance, then six numbers.
    -- All six 0 = the task's own defaults: no shot is fired.
    local AIM, AIM_SIG = "TASK::TASK_GO_TO_ENTITY_WHILE_AIMING_AT_ENTITY", "h,h,h,f32,f32,i32,i32,i32,i32,i32,i32->"

    function V.aim_at(ped: string, to: string, at: string, pace: number, stand: number)
        V.ai("aim", AIM, AIM_SIG, ped, to, at, pace, stand, 0, 0, 0, 0, 0, 0)
    end

    local helpers: { [string]: any } = {}

    -- the driver to help with, his car, and whether he is attacking; nil when nobody is needed
    function V.help_target(): (string?, string?, boolean)
        local s = M.stop()
        if s == nil or s.cuffed or s.driver == nil or not valid(s.driver) or is_dead(s.driver) then
            return nil, nil, false
        end
        local fights = s.stage == "armed_fight" and s.armed ~= nil and s.armed.fight == true and not s.armed.fists
        local held = not s.foot and (s.stage == "halting" or s.stage == "stopped") and s.record.evaded == true
        if not fights and not held then return nil, nil, false end
        return s.driver, s.vehicle, fights
    end

    local function cease_fire(ped: string)
        for _, f in V.native_fights or {} do
            if f.ped == ped then f.dur, f.hold = 0, false end -- update_native ends it on its next tick
        end
    end

    function V.help_stop(ped: string)
        if helpers[ped] == nil then return end
        helpers[ped] = nil
        cease_fire(ped)
        if valid(ped) and not is_dead(ped) and vehicle_of(ped) == nil then
            call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
        end
    end

    -- every tick for one officer near the stop; true while he is busy with the suspect
    function V.help_step(ped: string, dt: number, weapon: string): boolean
        local driver, car, fights = V.help_target()
        if driver == nil or not valid(ped) or is_dead(ped) then
            V.help_stop(ped)
            return false
        end
        local st = helpers[ped]
        if st == nil then
            st = { out_t = 99, outs = 0, t = 99 }
            helpers[ped] = st
        end
        st.t += dt
        local inside = vehicle_of(ped)
        if inside ~= nil then
            st.out_t += dt
            if st.out_t >= C.HELP_OUT_S and M.speed(inside) < 2 then
                st.out_t, st.outs = 0, st.outs + 1
                if st.outs > 2 or not V.ai("leave", "TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", ped, 0, 0) then
                    call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", ped)
                end
            end
            return true
        end
        if st.gun == nil then
            if #(V.native_jobs or {}) > 0 then return true end -- one weapon request at a time
            st.gun, st.t = "asked", 0
            if not V.native_give(ped, weapon, { timeout = 5, on_done = function() st.gun, st.t = "ready", 99 end }) then
                st.gun = "ready"
            end
        elseif st.gun == "asked" and st.t > 8 then
            st.gun, st.t = "ready", 99 -- its answer was lost
        end
        if st.gun ~= "ready" then return true end
        if fights ~= st.fights then
            st.fights, st.t = fights, 99
            if not fights then cease_fire(ped) end
            log("help: officer " .. (if fights then "fires back" else "holds the driver at gunpoint"))
        end
        if fights then
            if st.t >= 2 and not V.native_fighting(ped) and #(V.native_jobs or {}) == 0 then
                st.t = 0
                V.native_give(ped, weapon, { fight = true, target = driver, seconds = 12 })
            end
        elseif st.t >= C.AIM_AGAIN_S and not V.native_fighting(ped) then
            st.t = 0 -- again now and then: the order ends when he has arrived
            V.aim_at(ped, car, driver, 2.0, C.AIM_STAND_M)
        end
        return true
    end
end

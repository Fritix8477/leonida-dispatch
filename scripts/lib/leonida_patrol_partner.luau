-- Leonida Patrol: patrol partner: talk to officers, ride together.
-- Part of leonida_patrol.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.

type Partner = {
    ped: string,
    name: string,
    stage: string, -- "follow" | "boarding" | "in_car"
    timer: number,
    task_timer: number,
    seat_try: number,
    blip: number?,
    waiting: boolean, -- told to wait here
    at_wheel: boolean?, -- moved behind the wheel to keep the light bar on
}

return function(M: any)
    local C: any, V: any = M.C, M.V
    local GameUI = M.GameUI
    local pick = M.pick
    local log = M.log
    local call = M.call
    local valid = M.valid
    local handle_buf = M.handle_buf
    local pos = M.pos
    local dist_between = M.dist_between
    local vehicle_of = M.vehicle_of
    local is_dead = M.is_dead
    local is_cop_quiet = M.is_cop_quiet
    local hint = M.hint
    local follow_blip = M.follow_blip
    local remove_blip = M.remove_blip
    local remove_prompt = M.remove_prompt
    local task_call = M.task_call
    local officer_spots = M.officer_spots
    local scan_officers = M.scan_officers
    local seat_free = M.seat_free

    -- ---------------------------------------------------------------------------
    -- Patrol partner (2026-12-11): on duty and on foot, talk to an officer (game
    -- TALK prompt, or the stop key within C.COP_TALK_M) and ask them to ride along.
    -- They follow you on foot, get into your car (front passenger first) and wait
    -- in it while you work a stop. Same tasks as the prisoners (TASK_GO_TO_ENTITY /
    -- TASK_ENTER_VEHICLE, user-approved experiment); without them they are seated
    -- directly. Officers are found with GET_CLOSEST_PED, ped type 6 (confirmed).
    -- ---------------------------------------------------------------------------
    V.partner = nil :: Partner?
    V.want_combat_test = false
    V.combat_test = nil :: any
    V.cop_near = nil :: string? -- an officer on foot close enough to talk to
    V.cop_scan_timer = 0.0
    V.cop_menu_open = false
    V.want_dismiss = false
    C.COP_TALK_M = 4
    C.PARTNER_SEATS = { 0, 1, 2 } -- front passenger first; prisoners take the back first
    C.PARTNER_LOST_M = 150
    C.COP_SMALL_TALK = {
        "Quiet so far. Too quiet, if you ask me.",
        "Some guy tried to pay a parking ticket with a coupon. Long day.",
        "Watch the causeway, people drive like it's a racetrack.",
        "Coffee's terrible at the station again.",
        "Saw a gator in a pool this morning. Vice City, man.",
        "Stay safe out there, partner.",
    }

    function V.release_partner(why: string?)
        local p = V.partner
        if p == nil then
            return
        end
        V.partner = nil
        remove_blip(p.blip)
        if valid(p.ped) then
            if vehicle_of(p.ped) ~= nil then
                call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p.ped) -- never drive off in your car
            end
            V.keep_driver(p.ped, false)
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(p.ped))
        end
        log("partner: " .. p.name .. " released")
        if why ~= nil then
            hint("PARTNER", why, 5)
        end
    end

    function V.take_partner(cop: string)
        if V.partner ~= nil then
            V.release_partner(nil)
        end
        -- ours now, and deaf to what happens around them, or their own police work
        -- takes them away again (as with the prisoners)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", cop, true, true)
        V.keep_driver(cop, true)
        local name = "Officer " .. pick(C.LAST_NAMES)
        V.partner = {
            ped = cop, name = name, stage = "follow", timer = 0, task_timer = 99, seat_try = 1,
            blip = follow_blip(cop, C.COLOR_WHITE), waiting = false,
        }
        hint("PARTNER", name .. " rides with you. Get in a car and they get in too.", 6)
        log("partner: " .. name .. " joined")
    end

    function V.open_cop_menu(cop: string)
        if V.cop_menu_open or V.talk_open or not valid(cop) then
            return
        end
        local p = V.partner
        local rows: { any } = {}
        local acts: { () -> () } = {}
        if p ~= nil and p.ped == cop then
            table.insert(rows, if p.waiting then "Come with me" else "Wait here")
            table.insert(acts, function()
                p.waiting = not p.waiting
                p.task_timer = 99
                hint("PARTNER", if p.waiting then p.name .. " waits here." else p.name .. " is with you again.", 4)
            end)
            table.insert(rows, "End our patrol")
            table.insert(acts, function()
                V.release_partner(p.name .. " goes back to their beat.")
            end)
        else
            table.insert(rows, if p ~= nil then "Ride with me instead" else "Ride with me on patrol")
            table.insert(acts, function()
                V.take_partner(cop)
            end)
            table.insert(rows, "How's it going out here?")
            table.insert(acts, function()
                hint("OFFICER", pick(C.COP_SMALL_TALK), 5)
            end)
        end
        table.insert(rows, "Never mind")
        local ok, err = GameUI.menu(rows, {
            on_select = function(index: number)
                V.cop_menu_open = false
                local a = acts[index]
                if a ~= nil then
                    a()
                end
            end,
            on_cancel = function()
                V.cop_menu_open = false
            end,
        })
        if ok then
            V.cop_menu_open = true
        else
            log("officer menu: " .. tostring(err))
        end
    end

    -- Officers to talk to: every one on foot within C.COP_PROMPT_M gets the game's
    -- TALK prompt (the game shows it up close and on the LT lock-on), at most
    -- C.COP_PROMPT_MAX. Found with the nearby-people list (the ring scan missed an
    -- officer standing right next to the player, 2026-12-11); ring scan only when
    -- that list is off. V.cop_near = the nearest within C.COP_TALK_M (stop key, HUD).
    C.COP_PROMPT_M = 15
    C.COP_PROMPT_MAX = 4
    V.cop_prompts = {} :: { [string]: any }

    function V.cops_around(me: string): { string }
        local found: { { any } } = {}
        if not V.nearby_peds_broken then
            for _, h in V.nearby_peds(me) do
                if not is_dead(h) and vehicle_of(h) == nil and is_cop_quiet(h) then
                    local d = dist_between(me, h)
                    if d <= C.COP_PROMPT_M then
                        table.insert(found, { h, d })
                    end
                end
            end
        elseif not V.morph_broken then
            local px, py, pz = pos(me)
            if px ~= nil then
                local h = scan_officers(me, px :: number, py :: number, pz :: number, officer_spots({ 2, 3.5 }), 6,
                    V.ped_flags, {}, true)
                if h ~= nil then
                    table.insert(found, { h, dist_between(me, h) })
                end
            end
        end
        table.sort(found, function(x, y)
            return x[2] < y[2]
        end)
        local list: { string } = {}
        for i = 1, math.min(#found, C.COP_PROMPT_MAX) do
            table.insert(list, found[i][1])
        end
        return list
    end

    function V.scan_cop_near(me: string)
        local cops: { string } = if vehicle_of(me) == nil then V.cops_around(me) else {}
        local keep: { [string]: boolean } = {}
        for _, h in cops do
            keep[h] = true
        end
        for h, pr in V.cop_prompts do
            local alive = false
            if type(pr) == "table" then
                local ok, ex = pcall(function()
                    return pr:exists()
                end)
                alive = ok and ex == true
            end
            if not keep[h] or not alive then
                remove_prompt(pr)
                V.cop_prompts[h] = nil
            end
        end
        for _, h in cops do
            if V.cop_prompts[h] == nil then
                local cop = h
                local pr = GameUI.prompt_on(cop, "TALK", { x = 0, y = 0, z = 1 }, function()
                    V.open_cop_menu(cop)
                end)
                if pr ~= nil then
                    V.cop_prompts[h] = pr
                end
            end
        end
        local first = cops[1]
        V.cop_near = if first ~= nil and dist_between(me, first) <= C.COP_TALK_M then first else nil
    end

    -- Officers still drew their guns on the armed player at the station
    -- (2026-12-11), even with the COP group and SET_EVERYONE_IGNORE_PLAYER. On
    -- duty every officer within C.CALM_COP_M gets SET_BLOCKING_OF_NON_TEMPORARY_EVENTS
    -- (the research signature the driver/partner code already uses, V.ai group
    -- "keep"), so a seen gun does not start their threat reaction; released past
    -- C.CALM_FREE_M, off duty and on unload. The partner is left to its own code.
    C.CALM_COP_M = 45
    C.CALM_FREE_M = 90
    V.calmed = {} :: { [string]: boolean }
    function V.calm_cops(me: string)
        if V.nearby_peds_broken then
            return
        end
        local partner = if V.partner ~= nil then (V.partner :: any).ped else nil
        local fresh = 0
        for _, h in V.nearby_peds(me) do
            if not V.calmed[h] and h ~= partner and not (V.ghost ~= nil and h == V.ghost.ped) and not is_dead(h) and is_cop_quiet(h)
                and dist_between(me, h) <= C.CALM_COP_M then
                if V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, true) then
                    V.calmed[h] = true
                    fresh += 1
                end
            end
        end
        for h in V.calmed do
            if not valid(h) or is_dead(h) or dist_between(me, h) > C.CALM_FREE_M then
                if valid(h) and h ~= partner then
                    V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, false)
                end
                V.calmed[h] = nil
            end
        end
        if fresh > 0 then
            local n = 0
            for _ in V.calmed do
                n += 1
            end
            log(string.format("calm cops: %d new, %d kept calm", fresh, n))
        end
    end

    function V.release_calm()
        local partner = if V.partner ~= nil then (V.partner :: any).ped else nil
        for h in V.calmed do
            if valid(h) and h ~= partner then
                V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, false)
            end
        end
        V.calmed = {}
    end

    function V.forget_cop_near()
        for _, pr in V.cop_prompts do
            remove_prompt(pr)
        end
        V.cop_prompts = {}
        V.cop_near = nil
        V.release_calm()
    end

    -- every tick while on duty
    -- ---------------------------------------------------------------------
    -- The partner works the call (2026-12-11, untested): at a stopped car they
    -- run the plate after C.PARTNER_PLATE_S, get out and cover the passenger
    -- side (TASK_GO_TO_ENTITY, as following); in a pursuit they talk on the radio.
    -- Returns true while covering (the normal follow logic waits).
    -- ---------------------------------------------------------------------
    C.PARTNER_PLATE_S = 3
    C.PARTNER_TALK_S = 22
    C.PARTNER_CHASE_LINES = {
        "Stay on him, I've got eyes on the plate!",
        "He's not stopping. Watch the intersection!",
        "Dispatch, we're still in pursuit, speeds are climbing.",
        "Careful, he's cutting through traffic!",
        "He's slowing down, get ready!",
    }
    function V.partner_works(me: string, p: any, d: number, dt: number): boolean
        local s = M.stop()
        if s == nil then
            p.work_stop, p.cover = nil, false
            return false
        end
        if p.work_stop ~= s then
            p.work_stop, p.work_t, p.plate_done, p.cover, p.talk_t = s, 0, false, false, 0
        end
        p.work_t += dt
        if s.stage == "pursuit" then
            p.talk_t += dt
            if p.talk_t >= C.PARTNER_TALK_S and vehicle_of(p.ped) ~= nil then
                p.talk_t = 0
                hint("PARTNER", p.name .. ": " .. pick(C.PARTNER_CHASE_LINES), 4)
            end
            return false
        end
        if s.stage ~= "stopped" or s.foot or p.waiting then
            return false
        end
        if not p.plate_done and p.work_t >= C.PARTNER_PLATE_S then
            p.plate_done = true
            if not s.record.plate_run then
                hint("PARTNER", p.name .. ": I'll run the plate.", 3)
                V.run_plate(s.record)
                log("partner: ran the plate")
            end
        end
        -- cover the stopped car once the player is out
        if vehicle_of(me) ~= nil then
            return false
        end
        if not p.cover then
            p.cover = true
            p.task_timer = 99
            if vehicle_of(p.ped) ~= nil then
                call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p.ped)
                p.at_wheel = false
            end
            log("partner: covering the stopped car")
        end
        if p.task_timer > 3 and valid(s.vehicle) and dist_between(p.ped, s.vehicle) > 4 then
            p.task_timer = 0
            task_call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", p.ped, s.vehicle, -1, 3.0, 1.0)
        end
        return true
    end

    function V.update_partner(me: string, dt: number)
        V.cop_scan_timer -= dt
        if V.cop_scan_timer <= 0 then
            V.cop_scan_timer = 1.5
            V.scan_cop_near(me)
            V.calm_cops(me)
        end
        if V.want_dismiss then
            V.want_dismiss = false
            if V.partner ~= nil then
                V.release_partner((V.partner :: Partner).name .. " goes back to their beat.")
            else
                hint("PARTNER", "You have no partner right now.", 3)
            end
        end
        -- EXPERIMENT (user-approved 2026-12-11, F4 action only, never automatic): the partner
        -- (an armed officer) engages the suspect for a few seconds. TASK_COMBAT_PED has only a
        -- research signature "h,h,u32,i32,i32,i32->" (ped, target, combatFlags, threatFlags,
        -- durationMs, p5); an error switches the "combat" group off for the session.
        if V.want_combat_test then
            V.want_combat_test = false
            local cp, cs = V.partner, M.stop()
            if cp == nil then
                hint("EXPERIMENT", "You need a patrol partner first (talk to an officer on foot).", 5)
            elseif cs == nil or not valid(cs.driver) or cs.driver == cp.ped then
                hint("EXPERIMENT", "Start a call first: the partner engages the suspect.", 5)
            else
                local ok = V.ai("combat", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", cp.ped, cs.driver, 0, 16, 5000, 0)
                log("experiment: partner combat task: " .. tostring(ok))
                V.combat_test = { ped = cp.ped, t = 0.0 }
                hint("EXPERIMENT", if ok then cp.name .. " engages the suspect for 5 seconds." else "The combat task is not available.", 5)
            end
        end
        local ct = V.combat_test
        if ct ~= nil then
            ct.t += dt
            if ct.t > 6 then
                V.combat_test = nil
                if valid(ct.ped) then
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ct.ped, false, false)
                end
                log("experiment: partner combat test over")
            end
        end
        local p = V.partner
        if p == nil then
            return
        end
        if not valid(p.ped) or is_dead(p.ped) then
            remove_blip(p.blip)
            V.partner = nil
            hint("PARTNER", p.name .. " is down.", 5)
            return
        end
        p.timer += dt
        p.task_timer += dt
        local d = dist_between(me, p.ped)
        if d > C.PARTNER_LOST_M then
            V.release_partner("You lost " .. p.name .. ". They went back to their beat.")
            return
        end
        if V.partner_works(me, p, d, dt) then
            return
        end
        local my_car = vehicle_of(me)
        local their_car = vehicle_of(p.ped)
        if my_car ~= nil then
            if their_car == my_car then
                if p.stage ~= "in_car" then
                    p.stage = "in_car"
                    log("partner: in the car")
                end
            elseif p.waiting then
                -- told to wait: stays put
            elseif p.stage == "boarding" then
                if p.timer > 15 then
                    call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, my_car, C.PARTNER_SEATS[p.seat_try])
                    p.stage = "follow"
                    p.timer = 0
                    log("partner: seated directly after 15 s")
                end
            elseif d < 30 then
                p.seat_try = 1
                while p.seat_try <= #C.PARTNER_SEATS and not seat_free(my_car, C.PARTNER_SEATS[p.seat_try]) do
                    p.seat_try += 1
                end
                if p.seat_try <= #C.PARTNER_SEATS then
                    local seat = C.PARTNER_SEATS[p.seat_try]
                    if not task_call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", p.ped, my_car, 15000, seat, 2.0, 1) then
                        call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, my_car, seat)
                    end
                    p.stage = "boarding"
                    p.timer = 0
                end
            end
        elseif their_car ~= nil then
            p.stage = "in_car" -- you got out: they wait in the car
        else
            p.stage = "follow"
            if not p.waiting and p.task_timer > 2.5 and d > 3 then
                p.task_timer = 0
                task_call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", p.ped, me, -1, 2.5, if d > 8 then 2.0 else 1.0)
            end
        end
    end
end

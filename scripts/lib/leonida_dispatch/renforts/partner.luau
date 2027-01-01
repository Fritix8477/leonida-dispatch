-- Leonida Dispatch: patrol partner: talk to officers, ride together.
-- Part of leonida_dispatch.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.

type Partner = {
    ped: string,
    name: string,
    stage: string, -- "follow" | "in_car" (only for the saved state)
    timer: number,
    task_timer: number,
    seat_try: number,
    blip: number?,
    waiting: boolean, -- told to wait here
    at_wheel: boolean?, -- no longer used (the wheel trick for the light bar is gone)
    joined: boolean?, -- in the player's ped group (done in the next tick)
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
    local officer_spots = M.officer_spots
    local scan_officers = M.scan_officers

    -- ---------------------------------------------------------------------------
    -- Patrol partner (2026-12-11): on duty and on foot, talk to an officer (game
    -- TALK prompt, or the stop key within C.COP_TALK_M) and ask them to ride along.
    -- Rebuilt 2026-12-12: they join the player's ped group (lib/leonida_dispatch/renforts/group.luau)
    -- and the game's own AI makes them follow, get in, get out and fight. Our old
    -- follow / enter / cover orders overwrote each other and pulled the player out of
    -- the car: give the partner NO task orders here.
    -- ---------------------------------------------------------------------------
    V.partner = nil :: Partner?
    V.cop_near = nil :: string? -- an officer on foot close enough to talk to
    V.cop_scan_timer = 0.0
    V.cop_menu_open = false
    V.want_dismiss = false
    C.COP_TALK_M = 4
    C.PARTNER_ON = true -- false = officers no longer offer to ride along
    -- what the player reads when the partner is out of the group by themselves
    C.PARTNER_END = {
        dead = "%s is down.",
        lost = "You lost %s. They went back to their beat.",
        wheel = "%s got into the wrong seat and stepped out. Ask them again.",
        attack = "%s turned on you and is off the patrol.",
    }
    C.COP_SMALL_TALK = {
        "Calme jusqu'a present. Trop calme, a mon avis.",
        "Un type a essaye de payer une contravention de stationnement avec un coupon. Longue journee.",
        "Regardez la chaussee, les gens conduisent comme si c'etait une piste de course.",
        "Le cafe est encore une fois horrible au commissariat.",
        "J'ai vu un alligator dans une piscine ce matin. Vice City, mec.",
        "Restez en securite la-bas, collegue.",
    }

    function V.release_partner(why: string?)
        local p = V.partner
        if p == nil then
            return
        end
        V.partner = nil
        remove_blip(p.blip)
        if V.group_test ~= nil and V.group_ped == p.ped then
            V.group_release("partner released")
        elseif valid(p.ped) then
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(p.ped))
        end
        log("partner: " .. p.name .. " released")
        if why ~= nil then
            hint("PARTENAIRE", why, 5)
        end
    end

    function V.take_partner(cop: string)
        if C.PARTNER_ON ~= true then
            hint("PARTENAIRE", "Les partenaires de patrouille sont desactives pour le moment.", 4)
            return
        end
        if V.partner ~= nil then
            V.release_partner(nil)
        end
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", cop, true, true)
        local name = "Officer " .. pick(C.LAST_NAMES)
        V.partner = {
            ped = cop, name = name, stage = "follow", timer = 0, task_timer = 99, seat_try = 1,
            blip = follow_blip(cop, C.COLOR_WHITE, "partner"), waiting = false,
        }
        hint("PARTENAIRE", name .. " roule avec vous. Montez dans une voiture et ils montent aussi.", 6)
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
            table.insert(rows, if p.waiting then "Viens avec moi" else "Attends ici")
            table.insert(acts, function()
                p.waiting = not p.waiting
                p.task_timer = 99
                hint("PARTENAIRE", if p.waiting then p.name .. " attend ici." else p.name .. " est a nouveau avec toi.", 4)
            end)
            table.insert(rows, "Terminons notre patrouille")
            table.insert(acts, function()
                V.release_partner(p.name .. " goes back to their beat.")
            end)
        else
            table.insert(rows, if p ~= nil then "Roule avec moi a la place" else "Montez avec moi en patrouille")
            table.insert(acts, function()
                V.take_partner(cop)
            end)
            table.insert(rows, "Comment ca se passe ici ?")
            table.insert(acts, function()
                hint("OFFICIER", pick(C.COP_SMALL_TALK), 5)
            end)
        end
        table.insert(rows, "Peu importe")
        local opts = {
            valid = function() return valid(cop) and not is_dead(cop) end,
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
        }
        local ok, err
        if V.radio_dialog ~= nil then ok, err = V.radio_dialog("PARTENAIRE DE PATROUILLE", rows, opts)
        else ok, err = GameUI.menu(rows, opts) end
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
                -- the partner carries the player's relationship group and may no longer count as police
                if not is_dead(h) and vehicle_of(h) == nil and (h == V.group_ped or is_cop_quiet(h)) then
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
        local backup: { [string]: boolean } = {} -- a backup unit's officer cannot be taken along
        for _, b in V.backups do
            for _, m in V.backup_members(b) do
                backup[m.ped] = true
            end
        end
        local list: { string } = {}
        for _, f in found do
            if #list < C.COP_PROMPT_MAX and not backup[f[1]] then
                table.insert(list, f[1])
            end
        end
        return list
    end

    -- On the keyboard only the officer in front of the player: a prompt on everyone around took F away from cars and
    -- trunks. The controller keeps the wide reach (lock-on). Next to the player's own car: none.
    C.COP_PROMPT_KEY_M = 3
    V.cops_here = {} :: { string }
    local function wants_prompt(me: string, h: string): boolean
        if not valid(h) then return false end
        local d = dist_between(me, h)
        return (V.pad == true or d <= C.COP_PROMPT_KEY_M) and not V.car_first(me, d)
    end

    function V.scan_cop_near(me: string)
        V.cops_here = if vehicle_of(me) == nil then V.cops_around(me) else {}
        V.show_cop_prompts(me)
    end

    function V.show_cop_prompts(me: string)
        local cops: { string } = V.cops_here
        local keep: { [string]: boolean } = {}
        for _, h in cops do
            keep[h] = wants_prompt(me, h)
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
            if keep[h] and V.cop_prompts[h] == nil then
                local cop = h
                local pr = GameUI.prompt_on(cop, "PARLER", { x = 0, y = 0, z = 1 }, function()
                    V.open_cop_menu(cop)
                end)
                if pr ~= nil then
                    V.cop_prompts[h] = pr
                end
            end
        end
        local first = cops[1]
        V.cop_near = if first ~= nil and valid(first) and dist_between(me, first) <= C.COP_TALK_M then first else nil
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

    -- back to the suspects: the shoot-out, the backup orders and the stage each order again what they see idle
    local function fights_on(h: string)
        local fights = V.native_fights or {}
        for i = #fights, 1, -1 do
            if fights[i].ped == h then table.remove(fights, i) end
        end
        for _, b in V.backups or {} do
            if b.scene_orders ~= nil then b.scene_orders[h] = nil end
        end
        for _, actor in (if V.shootout ~= nil then V.shootout.actors else nil) or {} do
            if actor.ped == h then actor.refresh = 0 end
        end
        if V.stage_again ~= nil then V.stage_again(h) end
    end

    -- An officer who turns on the player is stopped at once and deaf from then on. Ours too: a fight gives the backup and
    -- the officers of a call their ears back, and the player firing beside them made them shoot at the player (2027-01-01).
    C.HOLD_FIRE_S = 0.25 -- they need longer than this to aim
    local hold_t = 0
    function V.cops_hold_fire(me: string)
        for h in V.calmed do
            if h == V.group_ped or (V.partner ~= nil and h == V.partner.ped) or not valid(h) or is_dead(h) then continue end
            local ok, fighting = call("PED::IS_PED_IN_COMBAT", "h,h->b", h, me)
            if not ok or fighting ~= true then continue end
            local ours = V.scene_friendly ~= nil and V.scene_friendly[h] == true
            V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, true)
            if ours and vehicle_of(h) ~= nil then
                call("TASK::CLEAR_PED_TASKS", "h,b->", h, true) -- the immediate one throws them out of the car
            else
                call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
            end
            fights_on(h)
            log("calm cops: " .. (if ours then "one of ours" else "an officer") .. " turned on the player, stopped")
        end
    end

    function V.calm_cops(me: string)
        if V.nearby_peds_broken then
            return
        end
        local partner = if V.partner ~= nil then (V.partner :: any).ped else nil
        local fresh = 0
        for _, h in V.nearby_peds(me) do
            if h == V.group_ped or (V.scene_friendly ~= nil and V.scene_friendly[h]) then
                V.calmed[h] = true -- group test: left alone here, the mark only keeps them out of the suspect search
            elseif h ~= partner and not (V.ghost ~= nil and h == V.ghost.ped) then
                local cop = is_cop_quiet(h)
                if not cop and V.station_area and V.law_models ~= nil then
                    local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
                    cop = ok and type(model) == "string" and V.law_models[string.upper(model)] == true
                end
                if cop and not is_dead(h) and dist_between(me, h) <= (if V.station_area then 85 else C.CALM_COP_M) then
                    if not V.calmed[h] or V.station_area then
                        if V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, true) then
                            if not V.calmed[h] then fresh += 1 end
                            V.calmed[h] = true
                        end
                    end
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
        V.cops_hold_fire(me)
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

    -- Off duty too (2026-12-12): the officers around the station reacted to the player getting into a police car (it looks
    -- like a carjack to the game) and attacked. Calm them as on duty, but only there: done everywhere, no officer in the
    -- city ever reacted to the player off duty.
    function V.calm_off_duty(me: string, dt: number)
        if not V.station_area then
            if next(V.calmed) ~= nil then V.release_calm() end
            return
        end
        V.calm_timer = (V.calm_timer or 0) - dt
        if V.calm_timer <= 0 then
            V.calm_timer = 1.5
            V.calm_cops(me)
        end
    end

    function V.forget_cop_near()
        for _, pr in V.cop_prompts do
            remove_prompt(pr)
        end
        V.cop_prompts = {}
        V.cops_here = {}
        V.cop_near = nil
        V.release_calm()
    end

    -- every tick while on duty
    -- ---------------------------------------------------------------------
    -- The partner works the call: at a stopped car they run the plate after
    -- C.PARTNER_PLATE_S, in a pursuit they talk on the radio. No task orders.
    -- ---------------------------------------------------------------------
    C.PARTNER_PLATE_S = 3
    C.PARTNER_TALK_S = 22
    C.PARTNER_CHASE_LINES = {
        "Restez sur lui, j'ai les yeux rives sur l'assiette !",
        "Il ne s'arrete pas. Attention au carrefour !",
        "Le central, nous sommes toujours a notre poursuite, les vitesses augmentent.",
        "Attention, il coupe la circulation !",
        "Il ralentit, preparez-vous !",
    }
    function V.partner_works(p: any, dt: number)
        local s = M.stop()
        if s == nil then
            p.work_stop = nil
            return
        end
        if p.work_stop ~= s then
            p.work_stop, p.work_t, p.plate_done, p.talk_t = s, 0, false, 0
        end
        p.work_t += dt
        if s.stage == "pursuit" then
            p.talk_t += dt
            if p.talk_t >= C.PARTNER_TALK_S and vehicle_of(p.ped) ~= nil then
                p.talk_t = 0
                hint("PARTENAIRE", p.name .. ": " .. pick(C.PARTNER_CHASE_LINES), 4)
            end
            return
        end
        if s.stage ~= "stopped" or s.foot or p.waiting or p.plate_done or p.work_t < C.PARTNER_PLATE_S then
            return
        end
        p.plate_done = true
        if not s.record.plate_run then
            hint("PARTENAIRE", p.name .. ": je vais executer la plaque.", 3)
            V.run_plate(s.record)
            log("partner: ran the plate")
        end
    end

    -- The group AI sometimes leaves them behind: seated while the player is out and needs help, or on foot while the
    -- player drives off (the plugin's boarding help only runs at a standstill). Only then they are moved.
    C.PARTNER_OUT_S = 3
    C.PARTNER_LEFT_S, C.PARTNER_LEFT_M = 1.5, 15
    function V.partner_keeps_up(me: string, p: any, dt: number)
        local mine, his = vehicle_of(me), vehicle_of(p.ped)
        if p.waiting or not p.joined or mine == his then
            p.out_t, p.out_n, p.left_t = 0, 0, 0
        elseif mine == nil then
            p.out_t, p.left_t = if M.speed(his) < 1 then (p.out_t or 0) + dt else 0, 0
            local danger = V.shootout ~= nil or V.help_target ~= nil and V.help_target() ~= nil
            if p.out_t > (if danger and (p.out_n or 0) == 0 then 0.2 else C.PARTNER_OUT_S) then
                p.out_t, p.out_n = 0, (p.out_n or 0) + 1
                if p.out_n > 2 or not V.ai("leave", "TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", p.ped, 0, 0) then
                    call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p.ped)
                end
                log("partner: told to get out, try " .. tostring(p.out_n))
            end
        else
            p.out_t, p.left_t = 0, if M.speed(mine) >= 4 then (p.left_t or 0) + dt else 0
            if p.left_t > C.PARTNER_LEFT_S and dist_between(me, p.ped) > C.PARTNER_LEFT_M then
                p.left_t = 0
                for seat = 0, 2 do
                    if M.seat_free(mine, seat) then
                        call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, mine, seat)
                        log("partner: left behind, seated in " .. tostring(seat))
                        break
                    end
                end
            end
        end
    end

    -- lights.luau put a partner left in the car behind the wheel to keep the light bar on. The group AI gets out
    -- with the player, so nobody is moved around any more: the hidden driver (V.ghost) keeps the bar on instead.
    function V.partner_in(_veh: string): any
        return nil
    end

    -- into the player's ped group; after a script reload too (V.load_work brings back a partner without `joined`)
    local function join(me: string, p: any)
        p.joined, p.at_wheel = true, false
        local ok = V.group_start(me, p.ped, function(why: string)
            if V.partner ~= p then
                return -- released by us
            end
            V.partner = nil
            remove_blip(p.blip)
            hint("PARTENAIRE", string.format(C.PARTNER_END[why] or "%s revient sur leur rythme.", p.name), 5)
            log("partner: " .. p.name .. " out (" .. why .. ")")
        end)
        if not ok then
            V.release_partner(p.name .. " can't ride along right now.")
        end
    end

    local cop_prompt_t = 0
    function V.update_partner(me: string, dt: number)
        V.cop_scan_timer -= dt
        hold_t -= dt
        if hold_t <= 0 then
            hold_t = C.HOLD_FIRE_S
            V.cops_hold_fire(me)
        end
        if V.cop_scan_timer <= 0 then
            V.cop_scan_timer = 1.5
            V.scan_cop_near(me)
            V.calm_cops(me)
        elseif #V.cops_here > 0 then
            cop_prompt_t -= dt
            if cop_prompt_t <= 0 then
                cop_prompt_t = 0.25
                if vehicle_of(me) ~= nil then V.cops_here = {} end
                V.show_cop_prompts(me)
            end
        end
        if V.want_dismiss then
            V.want_dismiss = false
            if V.partner ~= nil then
                V.release_partner((V.partner :: Partner).name .. " goes back to their beat.")
            else
                hint("PARTENAIRE", "Vous n'avez pas de collegue pour le moment.", 3)
            end
        end
        local p = V.partner
        if p == nil then
            return
        end
        if not p.joined and V.group_ready() then
            join(me, p)
            if V.partner ~= p then
                return
            end
        end
        V.group_hold(p.waiting)
        p.stage = if vehicle_of(p.ped) ~= nil then "in_car" else "follow"
        V.partner_works(p, dt)
        V.partner_keeps_up(me, p, dt)
        -- on foot with you he aims at a driver who fled, and fires back (a shootout gives its own orders: shootout.luau)
        if p.joined and not p.waiting and vehicle_of(me) == nil and vehicle_of(p.ped) == nil and V.shootout == nil then
            V.help_step(p.ped, dt, "pistol")
        else
            V.help_stop(p.ped)
        end
    end
end

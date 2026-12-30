-- Leonida Dispatch: what the street systems (rue/) need from the rest of the mod, and the parts of a stop that came with
-- them: "follow my car", a suspect who is down but can still be saved, passengers who get in with a suspect.

type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, is_dead, pos = M.log, M.hint, M.call, M.valid, M.is_dead, M.pos
    local vehicle_of, dist_between, speed, add_xp = M.vehicle_of, M.dist_between, M.speed, M.add_xp

    C.XP = { ticket_proof = 50, ticket = 35, ticket_contested = -10, dui_scene = 80, dui_scene_untested = 20,
        incident_1 = 50, incident_2 = 80, incident_3 = 140, event_redlight = 30, event_speed = 35, event_reckless = 40 }
    C.CONTROLS.calls = { C.CONTROLS.accept[1], "LB + D-pad Right" }
    -- what the units of a scene drive: every patrol car with a police livery (rue/zones.luau)
    C.UNIT_CARS = table.clone(C.PATROL_CARS)
    for _, id in { "0xBF0A70C52349C98F", "0x090032E09079F6FE", "0x0969E976D376E60B" } do -- vise-validate: model-hash
        table.insert(C.UNIT_CARS, id)
    end
    for _, id in { "0x006FB8715D528CAE", "0x1E4C5B339626C217" } do -- vise-validate: model-hash
        table.insert(C.UNIT_CARS, id)
    end

    V.enter = V.enter or function(s: Stop, stage: string, timer: number?)
        if s.stage ~= stage then
            log(string.format("stage: %s: %s -> %s", s.record.name, s.stage, stage))
        end
        s.stage, s.timer = stage, timer or 0
    end
    V.remove_blip, V.remove_prompt, V.nearby_vehicles, V.seat_free = M.remove_blip, M.remove_prompt, M.nearby_vehicles, M.seat_free
    V.make_visible = function(ped: string, _on_foot: boolean?)
        V.show_spawned_ped(ped)
    end
    V.road_node = function(x: number, y: number, z: number): { number }?
        return V.park_road_node(x, y, z)
    end
    function V.backup_of(ped: string): any
        for _, b in V.backups do
            if b.ped == ped then
                return b
            end
        end
        return nil
    end
    -- somebody else is closer than the person of the stop
    function V.person_first(me: string, s: Stop): boolean
        local h = V.person_near
        return s ~= nil and s.stage == "stopped" and h ~= nil and valid(h) and vehicle_of(me) == nil
            and (not valid(s.driver) or dist_between(me, h) < math.min(dist_between(me, s.driver),
                if valid(s.vehicle) then dist_between(me, s.vehicle) else math.huge)) -- a truck: its driver sits far up
    end
    -- who Y alone talks to: in a call anybody there, on the street only when no car is what Y is meant for
    C.TALK_Y_M = 2.2
    function V.talk_person(me: string, s: Stop?): string?
        local h = V.person_near
        if h == nil or not valid(h) or vehicle_of(me) ~= nil or (s ~= nil and (s :: any).stage ~= "stopped") then
            return nil
        elseif V.incident_actor(h) ~= nil then
            return h
        end
        local d = dist_between(me, h)
        return if d <= C.TALK_Y_M and V.car_reach(me) == nil then h else nil -- next to your own car Y is its door
    end
    -- parts that can be missing (V.part): nothing of theirs is there then
    V.incident_actor = V.incident_actor or function() return nil end
    V.incident_let_go = V.incident_let_go or function() end
    V.mates_clear = V.mates_clear or function() end
    V.brain_ready = V.brain_ready or function() return false end
    V.board_count = V.board_count or function() return 0 end
    V.mates = V.mates or {}
    V.run_moves = V.run_moves or function() return false end

    -- ---------------------------------------------------------------------
    -- Street level around a place
    -- ---------------------------------------------------------------------
    C.STREET_SAME_M, C.STREET_ABOVE_M, C.STREET_BELOW_M, C.STREET_MIN_Z = 0.6, 1.5, 20, 0.2
    C.STREET_ROAD_M, C.STREET_OVER_ROAD_M = 60, 2.0

    -- samples = { { x, y, z = ground } }. The lowest one whose level a second probe confirms; nil = none (only a single
    -- low outlier, roofs above the officer, sea bed, nothing known). `ceil`: nothing higher than this is the street
    function V.pick_street(samples: { any }, zref: number, ceil: number?): any?
        local top = math.min(zref + C.STREET_ABOVE_M, ceil or math.huge)
        local low = {}
        for _, p in samples do
            if p.z >= C.STREET_MIN_Z and p.z >= zref - C.STREET_BELOW_M and p.z <= top then
                table.insert(low, p)
            end
        end
        table.sort(low, function(a, b)
            return a.z < b.z
        end)
        for i = 1, #low - 1 do
            if low[i + 1].z - low[i].z <= C.STREET_SAME_M then
                return low[i]
            end
        end
        return nil
    end

    -- Probes on a widening spiral: the place point is inside the building, a few metres around it is still roof.
    -- x, y, ground z, or nil (not loaded, or no street found). The officer's height and the nearest road cap it.
    V.street_at = {} :: { [any]: number }
    function V.street_spot(me: string, place: any): (number?, number?, number?)
        local samples = {}
        local turn = M.rand() * 6.2832
        for i = 1, 16 do
            local a, r = turn + i * 2.4, 2.0 + i * 0.75
            local x, y = place.x + math.cos(a) * r, place.y + math.sin(a) * r
            local gz = V.ground_z(x, y, place.z)
            if gz ~= nil then
                table.insert(samples, { x = x, y = y, z = gz })
            end
        end
        local _, _, mz = pos(me)
        local cap = if mz ~= nil then (mz :: number) + 1.5 else math.huge
        local node = V.road_node(place.x, place.y, place.z)
        local nd = if node ~= nil then math.sqrt((place.x - node[1]) ^ 2 + (place.y - node[2]) ^ 2) else math.huge
        if node ~= nil and nd <= C.STREET_ROAD_M then
            cap = math.min(cap, node[3] + C.STREET_OVER_ROAD_M)
        end
        local best = V.pick_street(samples, place.z, cap)
        local function kerb(far: number): any -- of that road, towards the place
            for _, r in if node ~= nil and nd <= far then { 7, 10, 5 } else {} do
                local n = node :: { number }
                local x, y = n[1] + (place.x - n[1]) * r / nd, n[2] + (place.y - n[2]) * r / nd
                local gz = if r < nd then V.ground_z(x, y, n[3]) else nil
                if gz ~= nil and math.abs(gz - n[3]) <= C.STREET_ABOVE_M then
                    return { x = x, y = y, z = gz }
                end
            end
            return nil
        end
        best = best or kerb(C.STREET_ROAD_M) -- all roof
        if best == nil then
            log(string.format("street: no level found (%d grounds, place z %.1f, cap %.1f)", #samples, place.z, cap))
            return nil
        end
        local rank, inside = math.huge, false -- of all on street level the one where a person can stand best
        for _, s in samples do
            if rank > 0 and math.abs(s.z - best.z) <= C.STREET_SAME_M then
                local why, r = V.spot_bad(me, "ped", s.x, s.y, s.z)
                inside = inside or why == "inside"
                if r < rank then
                    best, rank = s, r
                end
            end
        end
        if inside and rank == 9 then
            best = kerb(C.SPOT_STREET_M + 14) -- as far as V.spot_bad asks for a road, from a sample up to 14 m away
            log("street: only spots inside the building, " .. (if best ~= nil then "to the kerb" else "nobody is put there"))
            if best == nil then
                return nil
            end
        end
        V.street_at[place] = best.z
        return best.x, best.y, best.z
    end

    -- ---------------------------------------------------------------------
    -- "Follow my car": the stopped car drives behind the officer's until the stop key, then pulls over there.
    -- s.lead: "wait" (the officer is still on foot) | "drive"; the stage is "halting" meanwhile
    -- ---------------------------------------------------------------------
    C.LEAD_BEHIND_M, C.LEAD_MAX_M = 8, 120
    C.LEAD_FOLLOW_M = 4 -- asked of the follow order; with 10 it keeps 21-25 m
    C.LEAD_CLOSE_M = 15 -- standing further behind than this: it closes up
    C.LEAD_SPEED = 30.0
    C.STYLE_LEAD = 786475 -- C.STYLE_NORMAL without 128: obeys traffic, but does not wait at red lights behind the officer
    C.LEAD_TEXT = "Rejoignez un endroit sur : le conducteur vous suit"

    function V.can_lead(s: Stop): boolean
        return not s.foot and s.stage == "stopped" and not s.cuffed and not s.driver_out and vehicle_of(s.driver) == s.vehicle
    end
    local function pull_over(s: Stop)
        V.enter(s, "halting")
        s.pull = nil
        s.ai_ok = V.pull_aside(s)
        s.held = not s.ai_ok
        if s.held then
            M.hold_vehicle(s.vehicle)
        end
    end
    function V.lead_start(s: Stop)
        V.enter(s, "halting")
        s.lead, s.lead_t, s.lead_try, s.pull = "wait", 0, 0, nil
        M.remove_prompt(s.prompt)
        s.prompt = nil
        hint("ARRET DE CIRCULATION", s.record.name .. " va vous suivre. Rejoignez un endroit sur, puis appuyez sur " .. M.ctl("stop") .. ".", 9)
    end
    function V.lead_end(s: Stop)
        local drove = s.lead == "drive"
        s.lead = nil
        if drove then
            pull_over(s)
            hint("ARRET DE CIRCULATION", "Le chauffeur s'arrete.", 4)
        else
            V.enter(s, "stopped")
        end
    end
    function V.lead_tick(s: Stop, me: string, dt: number)
        local car = vehicle_of(me)
        if s.lead == "wait" then
            if car == nil then
                if dist_between(me, s.vehicle) > C.LEAD_MAX_M then
                    V.lead_end(s)
                end
                return
            end
            s.lead = "drive"
            M.release_vehicle(s.vehicle)
            V.keep_driver(s.driver, true)
        end
        local d = dist_between(me, s.vehicle)
        if car == nil or d > C.LEAD_MAX_M then
            V.lead_end(s)
            return
        end
        s.lead_t -= dt
        -- one lasting order: a new one every second makes it brake and start over. Again only when it stands far behind
        if s.lead_t > 0 or (s.lead_try > 0 and (d < C.LEAD_CLOSE_M or speed(s.vehicle) > 1.5)) then
            return
        end
        s.lead_t = 5
        s.lead_try += 1
        log(string.format("lead: order %d, %.0f m behind", s.lead_try, d))
        -- mission 7 = follow (8 = flee)
        if s.lead_try % 2 == 1 and V.ai("lead", "TASK::TASK_VEHICLE_MISSION_PED_TARGET", "h,h,h,i32,f32,u32,f32,f32,b->",
            s.driver, s.vehicle, me, 7, C.LEAD_SPEED, C.STYLE_LEAD, C.LEAD_FOLLOW_M, -1.0, false) then
            return
        end
        -- the follow order did not get it moving: drive to the spot behind the officer
        local x, y, z = pos(car)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", car)
        if x == nil or not ok or type(fx) ~= "number" then
            return
        end
        if not V.ai("lead_spot", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->", s.driver, s.vehicle,
            x - fx * C.LEAD_BEHIND_M, (y :: number) - fy * C.LEAD_BEHIND_M, z, math.clamp(speed(car) + 3, 8, C.LEAD_SPEED), 1, 0,
            C.STYLE_LEAD, 3.0, 12.0) then
            V.lead_end(s)
        end
    end

    -- a fleeing driver pulls over
    function V.yield_car(s: Stop)
        V.pursuit_won(s)
        pull_over(s)
        s.surprise, s.mood_done = nil, true
        hint("PURSUIT", s.record.name .. " se range et abandonne.", 6)
    end
    -- a stopped driver drives off
    function V.floor_it(s: Stop, me: string)
        M.remove_prompt(s.prompt)
        s.prompt = nil
        M.release_vehicle(s.vehicle)
        s.max_v, s.boxed_timer, s.lost_timer, s.held = 0, 0, 0, false -- of the chase before
        hint("PURSUIT", "Le conducteur redemarre en trombe !", 5)
        M.start_pursuit(s, me)
    end

    -- ---------------------------------------------------------------------
    -- A dead suspect: the stop stays open so an ambulance can save them. The consequences (V.use_of_force) come when it
    -- is decided: the medic gave up, no ambulance came, you left, or the stop is ended any other way (clear_stop).
    -- ---------------------------------------------------------------------
    C.FALLEN_CALL_S = 60 -- this long to call an ambulance
    C.FALLEN_MAX_S = 420
    C.FALLEN_M = 150
    for _, list in { C.STAGE_TEXT, C.STAGE_NEXT, C.FOOT_STAGE_NEXT } do
        list.fallen = "Suspect a terre : appelez une ambulance"
    end

    function V.settle_fallen(s: Stop)
        local f = s.fallen
        s.fallen = nil
        if f == nil then
            return
        elseif f.shot then
            V.use_of_force(f.me, f.stage, s.record)
        else
            add_xp(-25, "le suspect n'a pas survecu")
        end
    end

    -- true = the suspect is dead, nothing else to do in this stop
    function V.update_fallen(s: Stop, me: string, dt: number): boolean
        local f = s.fallen
        if is_dead(s.driver) then
            if f == nil then
                -- an armed suspect who is still fighting (s.armed set) counts as armed_fight whatever the stage says
                f = { me = me, t = 0, wait_t = 0, shot = V.shot_by_player(me, s.driver), stage = if V.just_quit(s) then "armed_fight"
                    elseif s.armed == nil then s.stage elseif s.armed.unarmed then "foot_chase" else "armed_fight" }
                s.fallen = f
                V.enter(s, "fallen")
                s.lead, s.move, s.surprise = nil, nil, nil
                M.remove_prompt(s.prompt)
                s.prompt = nil
                if not V.background then
                    V.close_talk()
                end
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", s.driver, true, true) -- the body stays
                log(string.format("suspect down (%s, shot by you: %s)", f.stage, tostring(f.shot)))
                hint("DISPATCH", "Le suspect est a terre. Appelez une ambulance dans la minute : il peut encore etre sauve.", 8)
            end
            f.t += dt
            -- should an ambulance not make it here, the minute starts again: another one can be called
            f.wait_t = if V.service_active("ems") then 0 else f.wait_t + dt
            if f.over or f.t > C.FALLEN_MAX_S or f.wait_t > C.FALLEN_CALL_S or dist_between(me, s.driver) > C.FALLEN_M then
                M.clear_stop(false)
            end
            return true
        end
        if f ~= nil then -- saved: an ordinary stop with the person on foot again
            log("suspect saved")
            s.fallen = nil
            V.enter(s, "stopped")
            s.armed, s.armed_done, s.leaving, s.compliant = nil, true, nil, true
            s.mood, s.mood_done, s.stype = "comply", true, nil
            s.driver_out = vehicle_of(s.driver) == nil
            V.keep_driver(s.driver, true)
            hint("AMBULANCE", "Le suspect est de nouveau debout. Vous pouvez l'arreter.", 6)
            if f.shot then
                V.use_of_force(me, f.stage, s.record, true)
            end
        end
        return false
    end

    -- ---------------------------------------------------------------------
    -- Passengers who come along with a suspect the mod makes (suspects/suspect.luau, before the car drives off).
    -- j.boarding stays true until the last one sits; j.mates = who does
    -- ---------------------------------------------------------------------
    function V.board_mates(me: string, j: any)
        j.mates = {}
        local want = if V.light_mode or V.make == nil or V.mates_count == nil then 0 else V.mates_count(j.kind)
        if want == 0 then
            return
        end
        j.boarding = true
        local rear: boolean? = nil
        local function add(at: number)
            local seat = C.MATES_SEATS[at]
            if #j.mates < want and seat ~= nil and seat > 0 and rear == nil then
                rear = V.rear_doors(j.car)
            end
            local model = if #j.mates < want and seat ~= nil and (seat <= 0 or rear) then V.pick_suspect_ped() else nil
            j.sub = if model == nil or not valid(j.car) then nil else V.make(me, { who = "passenger", ped = model, seat = seat, tries = 1,
                check = if seat > 0 then V.not_inside else nil,
                spot = function()
                    local x, y, z = pos(j.car)
                    return x, y, z, 0.0, j.car
                end,
                done = function(_: string?, ped: string)
                    table.insert(j.mates, ped)
                    add(at + 1)
                end,
                failed = function()
                    rear = if seat > 0 then false else rear -- the other back seat is no better
                    add(at + 1)
                end })
            j.boarding = j.sub ~= nil
        end
        add(1)
    end
    -- the driver is a suspect now: so are they
    function V.mates_found(peds: { string }?)
        local s = M.stop()
        if peds ~= nil and peds[1] ~= nil and s ~= nil and V.mates_add ~= nil then
            V.mates_add(peds, s)
        end
    end
    function V.drop_mates(j: any)
        if j.sub ~= nil then
            V.make_cancel(j.sub)
        end
        for _, ped in j.mates or {} do
            if valid(ped) then
                V.keep_driver(ped, false)
                V.delete_entity(ped)
            end
        end
        j.mates, j.sub, j.boarding = nil, nil, nil
    end

    -- ---------------------------------------------------------------------
    -- Rows that any part can add to our own stop menus: { { label, fn } }. reopen = back to the menu they belong to
    -- ---------------------------------------------------------------------
    function V.stop_extras(s: Stop, reopen: () -> ()): { any }
        local rows: { any } = {}
        if s.foot and not s.cuffed and vehicle_of(s.driver) ~= nil then
            table.insert(rows, { "Faire sortir du vehicule", function()
                V.order_out(s)
                hint("ARRET DE CIRCULATION", s.record.name .. " sort de la voiture.", 5)
            end })
        end
        if V.can_lead(s) then
            table.insert(rows, { "Suivez ma voiture", function()
                V.lead_start(s)
            end })
        end
        local ctx = { s = s, r = s.record, alive = function(): boolean
            return M.stop() == s and s.stage == "stopped"
        end }
        for _, t in V.topics("stop", ctx) do
            table.insert(rows, { t.label, function()
                V.menu_next = function()
                    V.sub_list(if s.foot then "CONTROLE CITOYEN" else "CONTROLE ROUTIER", t.topic, ctx, reopen)
                end
            end })
        end
        return rows
    end
    -- the questions that fit this moment, for the question menus of a stop
    function V.stop_asks(s: Stop): { any }
        return if V.ask_list ~= nil then V.ask_list({ s = s, r = s.record }) else {}
    end

    -- ---------------------------------------------------------------------
    -- What keeps the officer busy, in this order
    -- ---------------------------------------------------------------------
    for _, j: any in {
        { name = "stop", order = 100, on = function(): any
            return M.stop() ~= nil or #V.mates > 0
        end },
        { name = "search", order = 200, on = function(): any
            return V.search ~= nil or V.sp ~= nil
        end },
        { name = "scene", order = 300, on = function(): any
            return V.scene
        end },
        { name = "shootout", order = 320, on = function(): any
            return V.shootout
        end },
        { name = "respond", order = 400, on = function(): any
            return V.respond
        end,
        finish = function(_me: string)
            V.give_back_call()
        end },
        { name = "offer", order = 500, on = function(): any
            return V.offer
        end },
    } do
        V.job(j)
    end

    V.system({ name = "make", order = 250, tick = "update_makes", always = true }) -- what was asked for may arrive after the shift
    V.system({ name = "mates", order = 280, tick = "update_mates" })
    V.system({ name = "medic", order = 282, tick = "update_medic" })
end

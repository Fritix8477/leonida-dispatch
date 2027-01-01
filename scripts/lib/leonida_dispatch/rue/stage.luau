-- Leonida Dispatch: the kit for scenes with armed people (officer in distress, shoot-outs). A call plans who stands where
-- (V.stage_new, V.stage_add); the kit builds it one car or ped per step so the game does not stutter, keeps everybody
-- frozen until V.stage_engage, hands out the weapons and clears up (V.stage_clear). Who shoots at whom is decided in the
-- Rust plugin (plugins-source/leonida_rs/src/fight.rs). Texts, XP and the end of the call are up to the call.
-- Sides: 0 = police (the player's side), 1, 2, .. = everybody else.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, valid, is_dead, pos, pick = M.log, M.call, M.valid, M.is_dead, M.pos, M.pick
    local nearby_vehicles, vehicle_of, driver_of = M.nearby_vehicles, M.vehicle_of, M.driver_of
    local POOL = require("leonida_dispatch/suspects/pool").cars

    C.STAGE_PARKED_M = 20 -- an empty car of the world this near the planned spot is used instead of a new one
    C.STAGE_WAIT_M = 60 -- farther away than this a spot without ground is waited for, not given up
    C.STAGE_STEP_S = 0.15 -- one car or ped per step
    C.STAGE_ARM_S = 0.15 -- one weapon per step
    C.STAGE_ARM_OLD_S = 0.7 -- the same with a plugin that only sees the newest command

    local fight_ready = false
    vise.events.on("lp.rs.pong", function(names: any)
        if not fight_ready and string.find(tostring(names), "%f[%w_]fight%f[^%w_]") then
            fight_ready = true
            vise.events.emit("lp.rs.fight.stop") -- a fight from before a reload
            log("stage: rust plugin ready")
        end
    end)

    local live: { [any]: boolean } = {} -- the scenes that are standing

    -- Who hates whom. Without it the game lets nobody shoot at somebody their own people do not mind: the gang stood in
    -- front of the truck crew for three minutes (Fritix, 2026-12-30). Same steps as missions/shootout.
    local COP, PLAYER = 0xA49E591C, 0x6F0783F5
    local SIDES = { 0xA85C4D72, 0xA125BF05 } -- joaat("lp_scene_1"), joaat("lp_scene_2"); kept for the session
    local function set_group(h: string, group: number)
        call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", h, group)
    end
    local function make_foes()
        for i, group in SIDES do
            call("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", group, buffer.create(16)) -- there already: changes nothing
            for _, other in { COP, PLAYER, SIDES[3 - i] } do
                call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 5, group, other)
                call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 5, other, group)
            end
        end
    end
    -- everybody on side 0 counts as police, a truck crew too
    local function take_side(e: any, h: string, side: number)
        local ok, was = call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", h)
        local group = if side == 0 then COP else SIDES[side]
        if group ~= nil and ok and type(was) == "number" and was % 0x100000000 ~= group then
            e.groups[h] = was % 0x100000000
            set_group(h, group)
        end
        V.keep_driver(h, false)
        for attribute, on in { [5] = true, [7] = true, [8] = false, [43] = true } do -- fights, does not flee
            call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", h, attribute, on)
        end
    end
    local function leave_side(e: any, h: string)
        if e.groups[h] ~= nil and valid(h) then
            set_group(h, e.groups[h])
        end
        e.groups[h] = nil
    end

    -- a person or car of a scene
    function V.on_stage(h: string): boolean
        for e in live do
            if e.own[h] then
                return true
            end
        end
        return false
    end

    -- the scene is given up: what is still on its way is deleted when it turns up (leonida_dispatch/rue/create)
    function V.stage_over(e: any)
        live[e] = nil
        for _, w in e.wants do
            V.make_late(w.kind, w.model, w.x, w.y, e.z, e.claimed)
        end
        e.queue, e.wants = {}, {}
    end

    -- the nearby entity of this model at (x, y) that is not claimed yet; a car only without a driver
    local function near_model(list: { string }, model: string, x: number, y: number, r: number, claimed: { [string]: boolean },
        car: boolean): string?
        for _, h in list do
            if not claimed[h] and not (car and driver_of(h) ~= nil) then
                local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
                if ok and type(m) == "string" and m:upper() == model:upper() then
                    local hx, hy = pos(h)
                    if hx ~= nil and ((hx :: number) - x) ^ 2 + ((hy :: number) - y) ^ 2 < r * r then
                        return h
                    end
                end
            end
        end
        return nil
    end

    function V.stage_alive(list: { string }): number
        local n = 0
        for _, h in list do
            if valid(h) and not is_dead(h) then
                n += 1
            end
        end
        return n
    end

    -- a civilian car: never a model that is (or was made) a police car
    function V.stage_civil_car(): string
        local list = {}
        for _, kind in { "suv", "sedan", "coupe" } do
            for _, hex in POOL[kind] do
                local model = "0x" .. hex
                if not V.police_models[model] and table.find(C.UNIT_CARS, model) == nil then
                    table.insert(list, model)
                end
            end
        end
        return pick(list)
    end

    -- the planned spot, or the best free one near it (V.spot_bad, leonida_dispatch/rue/spot); nil = none (third value: some of the ground there is not loaded)
    local TRIES = { { 0, 0 }, { 3, 0 }, { -3, 0 }, { 0, 3 }, { 0, -3 }, { 6, 0 }, { -6, 0 }, { 0, 6 }, { 0, -6 } }
    -- the second look, a step later so one tick does not carry both (bank fronts have ramps and railings)
    local WIDE = { { 10, 0 }, { -10, 0 }, { 0, 10 }, { 0, -10 }, { 6, 6 }, { -6, 6 }, { 6, -6 }, { -6, -6 }, { 14, 0 }, { -14, 0 } }
    local function free_spot(me: string, e: any, w: any): (number?, number?, boolean, string?)
        local car, no_ground = w.kind == "car", false
        local cars = if car then nearby_vehicles(me) else {}
        local bx, by, best = nil :: number?, nil :: number?, 9
        local bad: string? = nil
        for _, o in if w.wide then WIDE else TRIES do
            local x, y = w.x + e.fx * o[1] - e.fy * o[2], w.y + e.fy * o[1] + e.fx * o[2]
            local ok = true
            for _, u in e.used do
                local need = if car and u.car then 5.5 elseif car or u.car then 2.8 else 1.8
                if (u.x - x) ^ 2 + (u.y - y) ^ 2 < need * need then
                    ok = false
                    break
                end
            end
            for _, v in cars do
                local vx, vy = pos(v)
                if vx ~= nil and ((vx :: number) - x) ^ 2 + ((vy :: number) - y) ^ 2 < 25 then
                    ok = false
                    break
                end
            end
            if ok then
                local why, rank = V.spot_bad(me, w.kind, x, y, e.z, w.opts.side == 0) -- officers may stand on the road
                if rank == 0 then
                    return x, y, false
                elseif rank < best then
                    bx, by, best = x, y, rank
                end
                bad = why
                no_ground = no_ground or why == "ground"
            end
        end
        return bx, by, no_ground, bad
    end

    -- A scene around (sx, sy), along the road there if there is one (not with off_road). name = for the log.
    -- e.people[role] and e.cars fill up as the entities appear.
    function V.stage_new(me: string, name: string, sx: number, sy: number, z: number, off_road: boolean?): any
        local px, py = pos(me)
        local dx, dy = sx - (px or sx - 1) :: number, sy - (py or sy) :: number
        local len = math.max(math.sqrt(dx * dx + dy * dy), 0.1)
        local fx, fy = dx / len, dy / len
        local node = if V.road_node ~= nil and not off_road then V.road_node(sx, sy, z) else nil
        if node ~= nil and math.abs(node[3] - z) < 3 then -- along the road, centred on it
            local rx, ry = -math.sin(math.rad(node[4])), math.cos(math.rad(node[4]))
            if rx * fx + ry * fy < 0 then
                rx, ry = -rx, -ry
            end
            sx, sy, z, fx, fy = node[1], node[2], node[3], rx, ry
        end
        local e: any = { name = name, x = sx, y = sy, z = z, fx = fx, fy = fy, next_t = 0, look_t = 0, arm_t = 0,
            queue = {}, wants = {}, arms = {}, dress = {}, people = {}, cars = {}, claimed = {}, used = {},
            held = {}, sides = {}, kept = {}, own = {}, engaged = false, -- kept: cars of the world, never deleted
            car_of = {}, groups = {} } -- car_of[role]; groups[h] = the one they had before the fight
        for _, v in nearby_vehicles(me) do
            e.claimed[v] = true -- never take a car of the traffic for one of ours
        end
        live[e] = true
        return e
    end

    -- kind "car" | "ped"; along = metres from the officer's side (12 = the middle), side = to the left, turn = radians.
    -- opts: police (a car gets livery and lights); for peds side (nil = no part in a fight), weapons = { ids }, on_player =
    -- goes for the player, nerves = may give up when their side loses ("lp.rs.fight.over"), on_made(h)
    function V.stage_add(e: any, kind: string, role: string, model: string, along: number, side: number, turn: number, opts: any?)
        local a = along - 12
        table.insert(e.queue, { kind = kind, role = role, model = model, h = math.atan2(-e.fx, e.fy) + turn, opts = opts or {},
            x = e.x + e.fx * a - e.fy * side, y = e.y + e.fy * a + e.fx * side })
        if kind == "ped" and e.people[role] == nil then
            e.people[role] = {}
        end
    end

    function V.stage_built(e: any): boolean
        return #e.queue == 0 and #e.wants == 0
    end

    local function freeze(h: string, on: boolean)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, on)
    end

    -- the nearest empty, not-police car around a planned car, taken over as it stands
    local function take_parked(me: string, e: any, w: any): boolean
        local best, bx, by, bd = nil :: string?, 0, 0, C.STAGE_PARKED_M ^ 2
        local mine = vehicle_of(me)
        for _, v in nearby_vehicles(me) do
            local x, y = pos(v)
            if x ~= nil and y ~= nil and v ~= mine and table.find(e.cars, v) == nil and driver_of(v) == nil
                and not V.is_police_car(v) and V.is_free(v) then
                local d = (x - w.x) ^ 2 + (y - w.y) ^ 2
                if d < bd then
                    best, bx, by, bd = v, x, y, d
                end
            end
        end
        if best == nil then
            return false
        end
        table.insert(e.cars, best)
        e.kept[best], e.claimed[best], e.own[best] = true, true, true
        e.car_of[w.role] = best
        table.insert(e.used, { x = bx, y = by, car = true })
        log(string.format("%s: uses a parked car as %s", e.name, w.role))
        return true
    end

    -- the next car or ped of the plan
    local function spawn_step(me: string, e: any, dt: number)
        e.next_t -= dt
        local w = e.queue[1]
        if w == nil or e.next_t > 0 then
            return
        end
        e.next_t = C.STAGE_STEP_S
        if w.opts.parked and not w.placed and take_parked(me, e, w) then
            table.remove(e.queue, 1)
            return
        end
        w.age = (w.age or 0) + C.STAGE_STEP_S
        -- asked for one at a time: all models of a scene in one tick made the game hitch
        if not w.asked then
            w.asked = true
            call("STREAMING::REQUEST_MODEL", "u64->", w.model)
        end
        local ok_l, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", w.model)
        if not ok_l or loaded ~= true then
            if w.age > 5 then
                log(e.name .. ": model did not load " .. w.model)
                table.remove(e.queue, 1)
            end
            return
        end
        if not w.placed then
            local x, y, no_ground, why = free_spot(me, e, w)
            if x == nil or y == nil then
                local mx, my = pos(me)
                if no_ground and mx ~= nil and ((mx :: number) - e.x) ^ 2 + ((my :: number) - e.y) ^ 2 > C.STAGE_WAIT_M ^ 2 then
                    e.next_t, w.age = 0.5, 0 -- the officer is still far away: wait for the ground
                    return
                end
                if not w.wide then
                    w.wide = true
                    return
                end
                e.missed = true
                log(string.format("%s: no free spot for a %s %s, left out (%s)", e.name, w.role, w.kind, why or "used"))
                table.remove(e.queue, 1)
                return
            end
            w.x, w.y, w.placed = x :: number, y :: number, true
            table.insert(e.used, { x = w.x, y = w.y, car = w.kind == "car" })
        end
        if w.kind == "car" then
            local same = false
            for _, o in e.wants do
                same = same or o.model == w.model
            end
            local old = if same then nil else V.find_new("car", me, w.model, w.x, w.y, e.z, 15, e.claimed)
            if old ~= nil then
                e.claimed[old] = true -- from an earlier call here: not the one asked for now
            end
            local ok, taken = pcall(vise.native.call, "VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", w.model, w.x, w.y,
                e.z + 0.5, w.h)
            if ok and taken == 0 and w.age < 5 then
                return -- the game's create queue is busy
            end
        else
            V.create_ped(w.model, w.x, w.y, e.z + 0.5, w.h)
        end
        table.remove(e.queue, 1)
        table.insert(e.wants, w)
    end

    -- they may fight now: into the queue for a weapon, the officers first
    local function let_go(e: any, h: string, o: any)
        if o.side == nil then
            return
        end
        e.sides[h] = o.side
        take_side(e, h, o.side)
        if o.weapons ~= nil then
            local a = { ped = h, weapon = pick(o.weapons), side = e.sides[h], on_player = o.on_player == true, nerves = o.nerves == true }
            table.insert(e.arms, if a.side == 0 then 1 else #e.arms + 1, a)
        end
    end

    local function setup(e: any, w: any, h: string)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
        if w.kind == "car" then
            table.insert(e.cars, h)
            e.car_of[w.role] = h
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, w.x, w.y, e.z + 0.3, false, false, false, 0.0)
            call("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, math.deg(w.h))
            call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", h, false, 0, false)
            if w.opts.police and V.shop_dress_fast ~= nil then
                V.shop_touched[h] = true -- the shop's own fix must not work on the same car
                local ok, job = pcall(V.shop_dress_fast, h, w.model, nil, V.cop_livery(e.x, e.y, w.model))
                if ok and job ~= nil then
                    table.insert(e.dress, job)
                end
            end
            return
        end
        table.insert(e.people[w.role], h)
        V.make_visible(h, false) -- spawned peds can arrive hidden (2026-12-19: invisible gunmen)
        if w.opts.side == 0 then
            if V.calmed ~= nil then
                V.calmed[h] = true -- V.calm_cops leaves them alone
            end
        end
        if w.opts.on_made ~= nil then
            w.opts.on_made(h)
        end
        if e.engaged then
            let_go(e, h, w.opts)
        else
            e.held[h] = w.opts
            freeze(h, true) -- the ground may not be loaded yet
        end
    end

    C.STAGE_LOOKS = 35 -- times 0.3 s
    -- far away the game's lists do not reach the spot: not seen does not mean lost
    local function near_spot(me: string, w: any): boolean
        local x, y = pos(me)
        return x ~= nil and y ~= nil and (x - w.x) ^ 2 + (y - w.y) ^ 2 < 45 ^ 2
    end

    local function look(me: string, e: any)
        local peds, cars = V.nearby_peds(me), nearby_vehicles(me)
        for i = #e.wants, 1, -1 do
            local w = e.wants[i]
            local car = w.kind == "car"
            local h = near_model(if car then cars else peds, w.model, w.x, w.y, if car then 60 else 10, e.claimed, car)
                or V.find_new(w.kind, me, w.model, w.x, w.y, e.z, if car then 15 else 10, e.claimed)
            if h ~= nil then
                e.claimed[h], e.own[h] = true, true
                table.remove(e.wants, i)
                setup(e, w, h)
            elseif near_spot(me, w) then
                w.looks = (w.looks or 0) + 1
                if w.looks > C.STAGE_LOOKS then
                    log(string.format("%s: the %s %s never turned up", e.name, w.role, w.kind))
                    table.remove(e.wants, i)
                    e.missed = true
                    V.make_late(w.kind, w.model, w.x, w.y, e.z, e.claimed)
                end
            end
        end
    end

    -- the cruisers get their livery and light bar, then the lights go on (as at an accident scene)
    local function dress_step(e: any)
        local job = e.dress[1]
        if job == nil then
            return
        end
        if not valid(job.car) then
            table.remove(e.dress, 1)
            return
        end
        local ok, done = pcall(V.shop_dress_fast_step, job, 1)
        if not ok or done then
            table.remove(e.dress, 1)
            V.engine_on(job.car)
            local ok_s, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", job.car)
            if ok_s and on ~= true then
                call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", job.car, true) -- toggle
            end
            pcall(vise.native.call, "VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE", "h,i32,i32,i32->", job.car, 1, 0, 0)
            call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", job.car, true)
        end
    end

    -- without the Rust plugin: one fixed target, a living enemy
    local function old_target(me: string, e: any, side: number): string?
        for h, s in e.sides do
            if s ~= side and valid(h) and not is_dead(h) then
                return h
            end
        end
        return if side == 0 then nil else me
    end

    local function arm_step(me: string, e: any, dt: number)
        e.arm_t -= dt
        local a = e.arms[1]
        if a == nil or e.arm_t > 0 then
            return
        end
        e.arm_t = if V.give_channel then C.STAGE_ARM_S else C.STAGE_ARM_OLD_S
        table.remove(e.arms, 1)
        if not valid(a.ped) or is_dead(a.ped) or e.sides[a.ped] == nil then
            return
        end
        e.armed = e.armed or {}
        e.armed[a.ped] = a
        if fight_ready then
            V.native_give(a.ped, a.weapon, { on_done = function()
                if e.engaged and e.sides[a.ped] ~= nil then
                    V.use_cover(a.ped, a.side == 0 or M.rand() < 0.5) -- half of the others push forward
                    vise.events.emit("lp.rs.fight.join", string.format("%s %d %s", V.hex(a.ped), a.side,
                        (if a.on_player then "player" else "any") .. (if a.nerves then "+" else "")))
                end
            end })
            return
        end
        local target = if a.on_player then me else old_target(me, e, a.side)
        if target ~= nil then
            V.native_give(a.ped, a.weapon, { fight = true, target = target, seconds = 180 })
        end
    end

    -- their fight was broken off (V.cops_hold_fire): the weapon and the next enemy once more
    function V.stage_again(h: string)
        for e in live do
            local a = if e.armed ~= nil then e.armed[h] else nil
            if a ~= nil then
                e.armed[h] = nil
                table.insert(e.arms, 1, a)
            end
        end
    end

    -- the shooting starts: everybody is let go and gets their weapon
    function V.stage_engage(me: string, e: any)
        e.engaged = true
        make_foes()
        vise.events.emit("lp.rs.fight.start", V.hex(me))
        for h, o in e.held do
            if valid(h) then
                freeze(h, false)
                let_go(e, h, o)
            end
        end
        e.held = {}
    end

    -- every tick while the scene exists
    function V.stage_tick(me: string, e: any, dt: number)
        spawn_step(me, e, dt)
        dress_step(e)
        e.look_t -= dt
        if #e.wants > 0 and e.look_t <= 0 then
            e.look_t = 0.3
            look(me, e)
        end
        if e.engaged then
            arm_step(me, e, dt)
        end
    end

    -- one of them may move before (or without) a fight
    function V.stage_free(e: any, h: string)
        if e.held[h] ~= nil and valid(h) then
            freeze(h, false)
        end
    end
    -- takes no part in the fight any more, but the police still shoot at them
    function V.stage_leave(e: any, h: string)
        V.stage_free(e, h)
        if e.sides[h] ~= nil then
            vise.events.emit("lp.rs.fight.leave", V.hex(h))
        end
        e.held[h], e.sides[h] = nil, nil
    end
    -- one of them is somebody else's business now (a suspect, sent away): not cleared up, no part in a fight
    function V.stage_drop(e: any, h: string)
        V.stage_leave(e, h)
        leave_side(e, h)
        e.own[h] = nil
        for _, list in e.people do
            local i = table.find(list, h)
            if i ~= nil then
                table.remove(list, i)
            end
        end
    end
    -- over, with the officer there: nobody vanishes, the game takes them back
    function V.stage_release(_me: string?, e: any)
        if e.engaged then
            vise.events.emit("lp.rs.fight.stop")
        end
        e.engaged = false
        V.stage_over(e)
        for _, job in e.dress do
            V.shop_dress_cancel(job)
        end
        for _, list in e.people do
            for _, h in list do
                if valid(h) then
                    V.stage_free(e, h)
                    leave_side(e, h)
                    if not is_dead(h) then
                        call("TASK::CLEAR_PED_TASKS", "h,b->", h, true)
                    end
                    V.keep_driver(h, false)
                    call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", M.handle_buf(h))
                end
            end
        end
        for _, h in e.cars do
            if valid(h) and not e.kept[h] then
                call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", M.handle_buf(h))
            end
        end
    end

    -- everybody and every car goes, except the car you sit in
    function V.stage_clear(me: string?, e: any)
        if e.engaged then -- a scene without a fight must not end somebody else's
            vise.events.emit("lp.rs.fight.stop")
        end
        e.engaged = false -- a weapon that arrives now starts no fight
        V.stage_over(e)
        for _, job in e.dress do
            V.shop_dress_cancel(job)
        end
        local mine = if me ~= nil then vehicle_of(me) else nil
        local function drop(list: { string })
            for _, h in list do
                if valid(h) and h ~= mine and not e.kept[h] then
                    V.delete_entity(h)
                end
            end
        end
        for _, list in e.people do
            drop(list)
        end
        drop(e.cars)
    end
end

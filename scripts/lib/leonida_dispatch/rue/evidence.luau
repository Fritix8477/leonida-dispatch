-- Leonida Dispatch: guns that suspects drop are evidence (user 2026-12-26). The officer does not pick them up (the game's
-- PICKUP button is off next to one) but secures them: kneels down (scenario picked by the user), the gun is gone and
-- counts in court.
-- VISE has no list of what lies on the ground, so everybody armed near the officer is watched: when the gun leaves the
-- hand, the object of the same model at their feet is the one. In Luau because the prompt and the court are here.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, pos, valid = M.log, M.hint, M.call, M.pos, M.valid

    C.GUN_POSE = 0x0E726ECF -- "Kneel & Squat"
    C.GUN_SECURE_S = 4
    C.GUN_LOOK_S = 0.25 -- one look at everybody's hands
    C.GUN_SEARCH_S = 3 -- a gun that left the hand is searched for this long (put away: never found)
    C.GUN_FIND_M = 5
    C.GUN_WATCH_M = 40
    C.GUN_BLOCK_M = 4
    C.GUN_KEEP_S = 420
    C.GUN_MOST = 8
    C.GUN_XP = 15
    local PICKUP = 0xE6360A8E

    local held: { [string]: any } = {} -- person -> { gun, model, lost = seconds since it left the hand }
    local guns: { any } = {} -- on the ground: { h, x, y, z, r = record, prompt, t }
    V.dropped_guns = guns
    local look_t = 0.0
    local securing: any = nil

    local function in_hand(gun: string, h: string): boolean
        local ok, yes = call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", gun, h)
        return ok and yes == true
    end

    local function model_of(h: string): string?
        local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
        return if ok and type(m) == "string" then m else nil
    end

    local function record_of(h: string): any
        for _, s in V.suspects() do
            if s.driver == h then
                return s.record
            end
        end
        local a = if V.incident_actor ~= nil then V.incident_actor(h) else nil
        return if a ~= nil then V.person(h).r else nil
    end

    local function known(gun: string): boolean
        for _, g in guns do
            if g.h == gun then
                return true
            end
        end
        for h, e in held do
            if e.gun == gun and valid(h) and in_hand(gun, h) then
                return true
            end
        end
        return false
    end

    -- the gun this person has just lost, on the ground near them
    local function find(h: string, e: any): string?
        if valid(e.gun) and not in_hand(e.gun, h) and not known(e.gun) then
            return e.gun
        end
        local x, y, z = pos(h)
        if x == nil then
            return nil
        end
        for _, mission in { true, false } do -- signature from VISE's body_prop.luau
            local ok, gun = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", x, y, z, C.GUN_FIND_M, e.model, 0, mission)
            if ok and type(gun) == "string" and valid(gun) and model_of(gun) == e.model and not in_hand(gun, h) and not known(gun) then
                return gun
            end
        end
        return nil
    end

    -- nobody can take it, the game's own hint should go too. Read in the game code (0x4C19110: one flag on the pickup, null
    -- checked), approved by the user 2026-12-26; an error switches it off and the blocked button is what is left
    local function no_loot(gun: string, on: boolean): boolean
        return V.ai("noloot", "OBJECT::SET_PICKUP_NOT_LOOTABLE", "h,b->", gun, on)
    end

    local function drop_prompt(g: any)
        if g.prompt ~= nil then
            pcall(function()
                g.prompt:remove()
            end)
            g.prompt = nil
        end
    end

    local function forget(i: number)
        local g = table.remove(guns, i) :: any
        drop_prompt(g)
        if valid(g.h) then
            no_loot(g.h, false)
        end
        if securing == g then
            securing = nil
        end
    end

    local function watch(me: string)
        for _, h in V.nearby_peds(me) do
            if h ~= me and not M.is_cop_quiet(h) and V.backup_of(h) == nil and (V.partner == nil or V.partner.ped ~= h)
                and M.dist_between(me, h) < C.GUN_WATCH_M then
                local ok, gun = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", h, 0)
                if ok and type(gun) == "string" and valid(gun) and in_hand(gun, h) then
                    local e = held[h]
                    if e == nil or e.gun ~= gun then
                        local model = model_of(gun)
                        held[h] = if model ~= nil then { gun = gun, model = model } else nil
                    else
                        e.lost = nil
                    end
                    if held[h] ~= nil then
                        held[h].r = record_of(h) or held[h].r
                    end
                end
            end
        end
        for h, e in held do
            if e.lost == nil and not (valid(h) and valid(e.gun) and in_hand(e.gun, h)) then
                e.lost = 0
            end
            if e.lost ~= nil then
                local gun = find(h, e)
                if gun ~= nil then
                    local r = record_of(h) or e.r
                    log("evidence: a gun on the ground, model " .. e.model .. (if r ~= nil then ", " .. r.name else ""))
                    if r ~= nil then
                        r.gun_dropped, r.gun_secured = true, false
                        if V.text_has_gun(r.carry) then
                            r.carry = nil -- it is not on them any more: one charge, not two
                        end
                    end
                    log("evidence: locked for the player: " .. tostring(no_loot(gun, true)))
                    table.insert(guns, { h = gun, r = r, t = 0 })
                    if #guns > C.GUN_MOST then
                        forget(1)
                    end
                    held[h] = nil
                else
                    e.lost += C.GUN_LOOK_S
                    if e.lost > C.GUN_SEARCH_S then
                        held[h] = nil
                    end
                end
            end
        end
    end

    local function start(me: string, g: any)
        local x, y = pos(me)
        if x ~= nil then
            call("ENTITY::SET_ENTITY_HEADING", "h,f32->", me, math.deg(math.atan2(-(g.x - (x :: number)), g.y - (y :: number))))
        end
        V.pose(me, C.GUN_POSE, C.GUN_SECURE_S)
        securing, g.left = g, C.GUN_SECURE_S
        hint("EVIDENCE", "Securing the weapon ...", C.GUN_SECURE_S)
    end

    local function secured(me: string, i: number)
        local g = guns[i]
        call("TASK::CLEAR_PED_TASKS", "h,b->", me, true)
        V.delete_entity(g.h)
        if g.r ~= nil then
            g.r.gun_secured = true
            V.evidence_found(g.r, "secured weapon")
        end
        forget(i)
        log("evidence: gun secured" .. (if g.r ~= nil then ", " .. g.r.name else ""))
        hint("EVIDENCE", "Weapon secured. It counts in court.", 5)
        M.add_xp(C.GUN_XP, "weapon secured")
    end

    local function tick(me: string, dt: number)
        look_t -= dt
        if look_t <= 0 then
            look_t = C.GUN_LOOK_S
            watch(me)
        end
        local mx, my = pos(me)
        if mx == nil then
            return
        end
        local block = false
        for i = #guns, 1, -1 do
            local g = guns[i]
            g.t += dt
            local x, y, z = nil :: number?, nil :: number?, nil :: number?
            if valid(g.h) then
                x, y, z = pos(g.h)
            end
            if x == nil or g.t > C.GUN_KEEP_S then
                log("evidence: gun gone after " .. math.floor(g.t) .. " s")
                forget(i)
                continue
            end
            if not g.locked and g.t > 1 then
                g.locked = no_loot(g.h, true) -- again once it lies still, in case it was not a pickup yet
            end
            g.x, g.y = x, y
            local d = math.sqrt((x - (mx :: number)) ^ 2 + ((y :: number) - (my :: number)) ^ 2)
            local near = d < C.GUN_BLOCK_M and M.vehicle_of(me) == nil
            block = block or near
            if securing == g then
                g.left -= dt
                if d > C.GUN_BLOCK_M or M.is_dead(me) then
                    call("TASK::CLEAR_PED_TASKS", "h,b->", me, true)
                    securing = nil
                elseif g.left <= 0 then
                    secured(me, i)
                    continue
                end
            elseif g.want then
                g.want = false
                if near and securing == nil then
                    start(me, g)
                end
            end
            if g.prompt == nil and g.t > 1 and near then -- it lies still by now
                g.prompt = M.GameUI.prompt_at(x, y, (z :: number) + 0.3, "SECURE EVIDENCE", function()
                    g.want = true
                end)
            elseif not near then
                drop_prompt(g)
            end
        end
        if block then
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, PICKUP, false)
        end
    end

    V.system({ name = "evidence", order = 316, tick = tick, off = function(_reason: string)
        for i = #guns, 1, -1 do
            forget(i)
        end
        table.clear(held)
    end })
end

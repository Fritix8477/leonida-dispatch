-- Leonida Dispatch: makes the people of a call look at home where they stand. Three helpers for the scene kit
-- (leonida_dispatch/rue/incident):
--   V.near_place(me, kinds, from, to)   a shop, bank, bar .. of leonida_dispatch/missions/places between two distances
--   V.wall_near(x, y, z)                the nearest building wall, felt with ground probes (a roof is high ground)
--   V.keep_busy(h, who, role)           something to do: phone, coffee, broom, clipboard .. (Library: catalog "scenariodef")
--   V.give_bag(h)                       a backpack (VISE body_prop), at most C.BAGS_MOST at a time
--   V.speak(h, mood)                    they say something in the game's own voice (plugins-source/leonida_rs/src/speech.rs)
-- In Luau: body_prop is a Luau part of VISE, the rest only strings existing helpers together.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, valid, pos, rand, pick, dist_between = M.log, M.call, M.valid, M.pos, M.rand, M.pick, M.dist_between

    -- names of lines the game has (Library: conversation_lines.code); one the voice does not know stays silent
    C.SPEECH = {
        angry = { "GENERIC_CURSE_HIGH", "GENERIC_OUTRAGE_INSULT" },
        scared = { "GENERIC_FRIGHTENED_HIGH", "GENERIC_SHOCKED_HIGH" },
        clueless = { "GENERIC_NO_IDEA" },
        fine = { "GENERIC_NO_PROBLEM", "GENERIC_AGREE" },
    }
    C.SPEECH_AGAIN_S = 4
    local spoke: { [string]: number } = {}

    function V.speak(h: string, mood: string)
        local now = M.clock()
        for who, t in spoke do
            if now - t >= C.SPEECH_AGAIN_S then
                spoke[who] = nil
            end
        end
        if spoke[h] == nil then
            spoke[h] = now
            vise.events.emit("lp.rs.speech", V.hex(h) .. " " .. pick(C.SPEECH[mood]))
        end
    end

    C.WALL_FIND_M = 12
    C.WALL_HIGH_M = 2.3 -- higher than this above the street: a building
    C.BAGS_MOST = 2
    C.BAG_CHANCE = 0.35
    C.BAG_FAR_M = 90

    function V.near_place(me: string, kinds: { string }?, from: number, to: number): any
        local px, py = pos(me)
        local fits = {}
        for _, pl in if px ~= nil then V.places or {} else {} do
            local d = math.sqrt((pl[2] - px) ^ 2 + (pl[3] - py) ^ 2)
            if d >= from and d <= to and (kinds == nil or table.find(kinds, pl[5]) ~= nil) then
                table.insert(fits, pl)
            end
        end
        if #fits == 0 then
            return nil
        end
        local pl = pick(fits)
        return { name = pl[1], x = pl[2], y = pl[3], z = pl[4], kind = pl[5] }
    end

    -- { x, y = the foot of the wall, dx, dy = towards it, d }; nil = none, or a roof / bridge overhead
    -- shortcut: only what the ground probe hits counts, a thin sign or fence is skipped by asking 2 m further in
    function V.wall_near(x: number, y: number, z: number): any
        local function high(px: number, py: number): boolean
            local gz = V.ground_z(px, py, z + 8.5)
            return gz ~= nil and gz - z > C.WALL_HIGH_M
        end
        if high(x, y) then
            return nil
        end
        local best: any = nil
        for i = 0, 11 do
            local dx, dy = math.cos(i * math.pi / 6), math.sin(i * math.pi / 6)
            local d = 1.0
            while d <= C.WALL_FIND_M and (best == nil or d < best.d) do
                if high(x + dx * d, y + dy * d) then
                    if high(x + dx * (d + 2), y + dy * (d + 2)) then
                        best = { x = x + dx * d, y = y + dy * d, dx = dx, dy = dy, d = d }
                    end
                    break
                end
                d += 1.0
            end
        end
        return best
    end

    -- { scenario, men only }
    local PHONE, PHONE2, PHONE3 = { 0x924F0761 }, { 0x8EC5546E }, { 0xA98783F1 }
    local COFFEE, COFFEE_PHONE, SMOKE, ARMS = { 0x68AA60CB }, { 0xF65E45FB }, { 0x53C5566F }, { 0x7D7D1A98 }
    local CLIPBOARD, DUSTPAN, BROOM = { 0xD5BA327D, true }, { 0x5D59F505, true }, { 0x359B2A4B, true }
    local POLICE, GUARD = { 0x797321EB }, { 0xAD5C9085, true }
    local TO_DO: { [string]: { any } } = {
        street = { PHONE, PHONE2, PHONE3, COFFEE, COFFEE_PHONE, SMOKE, ARMS },
        witness = { { 0x8DCC66AD }, { 0xF7356024 }, PHONE, ARMS, COFFEE }, -- the first two film it
        clerk = { CLIPBOARD, DUSTPAN, BROOM, SMOKE, PHONE },
        guard = { GUARD, POLICE, PHONE },
        trucker = { CLIPBOARD, SMOKE, COFFEE },
        police = { POLICE, COFFEE },
        swat = { POLICE },
        party = { { 0x0B063999 }, { 0x4F0067B6 }, COFFEE, SMOKE },
    }
    function V.keep_busy(h: string, who: string, role: string)
        local ok, man = call("PED::IS_PED_MALE", "h->b", h)
        local list = {}
        for _, t in TO_DO[role] or TO_DO[who] or TO_DO.street do
            if not t[2] or ok and man == true then
                table.insert(list, t[1])
            end
        end
        V.pose(h, pick(list), nil)
    end

    -- ---------------------------------------------------------------------
    -- Backpacks
    -- ---------------------------------------------------------------------
    local has_lib, BodyProp = pcall(require, "body_prop")
    local slots: { any } = {} -- { prop, h }: h = nil is free
    function V.give_bag(h: string)
        if not has_lib or rand() > C.BAG_CHANCE then
            return
        end
        local slot = nil
        for _, s in slots do
            slot = if s.h == nil then s else slot
        end
        if slot == nil then
            if #slots >= C.BAGS_MOST then
                return
            end
            slot = { prop = (BodyProp :: any).new({ models = { "prop_am_backpack_01a", "prop_am_backpack_01b" },
                forward = -0.2, height = 0.28, lift = 0.22, yaw = 180, storage_key = "life_bag_fit",
                place_key = "life_bag_place", log = function(t: string) log("bag: " .. t) end }) }
            table.insert(slots, slot)
        end
        slot.h = h
    end
    local function tick(me: string, dt: number)
        for _, s in slots do
            if s.h ~= nil then
                if valid(s.h) and dist_between(me, s.h) < C.BAG_FAR_M then
                    s.prop:update(dt, true, s.h)
                else
                    s.prop:remove("far away")
                    s.h = nil
                end
            end
        end
    end
    local function off(reason: string)
        for _, s in slots do
            s.prop:remove(reason)
            s.h = nil
        end
    end
    V.system({ name = "bags", order = 320, tick = tick, off = off })
end

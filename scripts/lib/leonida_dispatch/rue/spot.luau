-- Leonida Dispatch: can somebody be put here? One check for everybody the mod brings into the world (user 2026-12-26).
--   V.spot_bad(me, kind, x, y, z, road_ok?) -> why not, rank   kind = "ped" | "car", z = street level there; nil = a good spot
--                    rank 1-3: possible but not nice (road, roof, walk), 9: never (ground, level, taken, inside)
--   V.spot_near(me, kind, x, y, z, h) -> x, y, z               the nearest good spot, else the one that was asked for
-- In Luau because the plan of a scene and VISE's create calls are here; it only asks the game a few questions.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, pos = M.log, M.pos

    C.SPOT_LEVEL_M = 0.9 -- a kerb is fine, a wall or a hole is not
    C.SPOT_ROOF_M = 2.3
    C.SPOT_SKY_M = 40 -- a roof is looked for up to this high (a hall is higher than a house)
    C.SPOT_STREET_M = 80 -- the road that has to be in sight of a spot under a roof
    C.SPOT_WALK_M = 2.0 -- the game's walking map has a point this near

    -- Two natives known only from VISE's example script: each has to prove itself where the answer is known, and is
    -- not asked again after five wrong answers.
    local proof: { [string]: { ok: boolean, wrong: number } } = { walk = { ok = false, wrong = 0 }, road = { ok = false, wrong = 0 } }
    local function trusted(name: string, test: () -> boolean?): boolean
        local p = proof[name]
        if not p.ok and p.wrong < 5 then
            local right = test()
            if right == true then
                p.ok = true
                log("spot: check '" .. name .. "' works")
            elseif right == false then
                p.wrong += 1
                if p.wrong == 5 then
                    log("spot: check '" .. name .. "' gives wrong answers, not used")
                end
            end
        end
        return p.ok
    end

    -- nil = not known (not loaded that far away)
    local function walkable(x: number, y: number, z: number): boolean?
        local ok, nx, ny, nz = pcall(vise.native.call, "PATH::_FIND_CLOSEST_NAVMESH_POINT", "v3,f32,i32->v3", x, y, z, 6.0, 0)
        if not ok then
            return false
        elseif type(nz) ~= "number" or (nx == 0 and ny == 0) then
            return nil
        end
        return (nx - x) ^ 2 + (ny - y) ^ 2 < C.SPOT_WALK_M ^ 2 and math.abs(nz - z) < 2.5
    end
    local function on_road(x: number, y: number, z: number): boolean
        local ok, yes = pcall(vise.native.call, "PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z)
        return ok and yes == true
    end

    -- under a roof: is a wall between the spot and the road? (user 2026-12-28: suspects in a closed hall at the Nova Auto
    -- Junkyard, its floor is as high as the street). Same ray as V.show_clear in the showroom. nil = no road to ask
    local hit, hit_at, hit_normal, hit_ent = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    local ray_off = false
    local function walled(me: string, x: number, y: number, z: number): boolean?
        local n = if V.road_node ~= nil and not ray_off then V.road_node(x, y, z) else nil
        if n == nil or math.abs(n[3] - z) > 4 or (n[1] - x) ^ 2 + (n[2] - y) ^ 2 > C.SPOT_STREET_M ^ 2 then
            return nil
        end
        buffer.fill(hit, 0, 0)
        local ok, status = pcall(function(): any
            local ray = vise.native.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
                x, y, z + 1.6, n[1], n[2], n[3] + 1.6, -1, me, 4)
            return vise.native.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", ray, hit, hit_at, hit_normal, hit_ent, false)
        end)
        if not ok then
            ray_off = true
            log("spot: wall check off: " .. tostring(status))
            return nil
        end
        return status == 2 and buffer.readi32(hit, 0) ~= 0
    end

    local function taken(me: string, car: boolean, x: number, y: number, z: number): boolean
        local mx, my = pos(me)
        local gap = if car then 4 else 1.5
        if mx ~= nil and ((mx :: number) - x) ^ 2 + ((my :: number) - y) ^ 2 < gap * gap then
            return true
        end
        local ok, yes = pcall(vise.native.call, "MISC::IS_POSITION_OCCUPIED", "v3,f32,b,b,b,b,b,h,b->b",
            x, y, z + 1.0, if car then 1.8 else 0.6, false, true, true, false, false, me, false)
        return ok and yes == true
    end

    function V.spot_bad(me: string, kind: string, x: number, y: number, z: number, road_ok: boolean?): (string?, number)
        local car = kind == "car"
        local r = if car then 2.4 else 0.6
        -- the probe starts high enough to hit a house roof: a spot in or against a building fails (2026-12-19: a car in a wall)
        for _, o in { { 0, 0 }, { r, 0 }, { -r, 0 }, { 0, r }, { 0, -r } } do
            local gz = V.ground_z(x + o[1], y + o[2], z + 4.0)
            if gz == nil then
                return "ground", 9
            elseif math.abs(gz - z) > C.SPOT_LEVEL_M then
                return "level", 9
            end
        end
        if taken(me, car, x, y, z) then
            return "taken", 9
        end
        local top = V.ground_z(x, y, z + C.SPOT_SKY_M)
        local roof = top ~= nil and top - z > C.SPOT_ROOF_M
        if roof and walled(me, x, y, z) then
            return "inside", 9
        end
        if not car and trusted("walk", function(): boolean?
            local mx, my, mz = pos(me)
            return if mx == nil then nil else walkable(mx :: number, my :: number, mz :: number)
        end) and walkable(x, y, z) == false then
            return "walk", 3
        end
        if roof then
            return "roof", 2
        end
        if not car and not road_ok and trusted("road", function(): boolean?
            local n = if V.road_node ~= nil then V.road_node(x, y, z) else nil
            return if n == nil then nil else on_road(n[1], n[2], n[3])
        end) and on_road(x, y, z) then
            return "road", 1
        end
        return nil, 0
    end

    function V.spot_near(me: string, kind: string, x: number, y: number, z: number, h: number): (number, number, number)
        local street = V.ground_z(x, y, z)
        if street == nil then
            return x, y, z -- not loaded yet: whoever asked puts them on the ground later
        end
        local car = kind == "car"
        local bx, by, best, first = x, y, 9, nil :: string?
        local function try(tx: number, ty: number): boolean
            local why, rank = V.spot_bad(me, kind, tx, ty, street)
            first = first or why or "fine"
            if rank < best then
                bx, by, best = tx, ty, rank
            end
            return rank == 0
        end
        local found = try(x, y)
        for _, d in if car then { 5, -5, 10, -10 } else { 3, 6, 9, 12 } do
            for i = 0, if car then 0 else 7 do -- a car stays in its lane
                local a = if car then h else h + i * math.pi / 4
                found = found or try(x - math.sin(a) * d, y + math.cos(a) * d)
            end
        end
        if first ~= "fine" then
            log(string.format("spot: %s not good (%s), %s", kind, first :: string,
                if best == 9 then "nothing better near" else string.format("moved %.0f m", math.sqrt((bx - x) ^ 2 + (by - y) ^ 2))))
        end
        return bx, by, z
    end
end

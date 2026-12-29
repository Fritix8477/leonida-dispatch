-- Leonida Dispatch: where a stopped driver parks. The real right edge of the road, and the shoulder beside it when it is free.
-- Part of leonida_dispatch.luau; the main script calls the returned function once.
-- V.road_edge and V.shoulder: from Leonida Patrol 1.1.18 (Zockernext, GPL-3.0).
return function(M: any)
    local C: any, V: any, log = M.C, M.V, M.log
    local call, pos, speed = M.call, M.pos, M.speed

    C.PULL_ASIDE_RIGHT_M = 4.0 -- how far right of its lane a stopped car parks when the road edge is unknown
    C.PULL_HALF_CAR_M = 1.1 -- the middle of the parked car stays this far inside the road edge
    C.PULL_EDGE_SHORT_M = 1.5 -- known road edge: this much short of it still counts as pulled over
    C.PULL_SHOULDER_M = 2.5 -- no kerb: at most this far past the edge of the lanes
    C.PULL_KERB_M = 0.07 -- ground that rises or drops this much within half a metre is a kerb
    C.PULL_STOP_SHORT_M = 2.5 -- the drive task stops this much before its target
    C.PULL_TIME_S = 12 -- longer than this and the car is halted where it is
    C.PULL_NEAR_M = 4.0 -- this close to the target counts as arrived
    C.PULL_OK_RIGHT_M = 2.0 -- less than this to the right = still in the lane, steer once more

    -- right of the heading (fx, fy) is (fy, -fx)
    function V.pull_target(x: number, y: number, fx: number, fy: number, ahead: number, right: number): (number, number)
        return x + fx * ahead + fy * right, y + fy * ahead - fx * right
    end

    -- metres (px, py) lies right of the line through (x, y) along (fx, fy)
    function V.lateral(px: number, py: number, x: number, y: number, fx: number, fy: number): number
        return (px - x) * fy - (py - y) * fx
    end

    do -- sign check: a mistake here rejects the reload instead of steering into oncoming traffic
        local nx, ny = V.pull_target(0, 0, 0, 1, 10, 4)
        local ex, ey = V.pull_target(0, 0, 1, 0, 10, 4)
        assert(nx == 4 and ny == 10 and ex == 10 and ey == -4 and V.lateral(nx, ny, 0, 0, 0, 1) == 4
            and V.lateral(ex, ey, 0, 0, 1, 0) == 4, "pull aside: right side sign")
    end

    -- The right edge of the road near a point, for traffic along (fx, fy): edge x, y and the road's own direction there.
    -- Heading goes in as radians and comes out as degrees (VISE vise_game.hpp, checked in Ghidra); nil = unknown.
    V.edge_pos, V.edge_head = buffer.create(32), buffer.create(16)
    function V.road_edge(x: number, y: number, z: number, fx: number, fy: number): (number?, number?, number?, number?)
        if V.ai_off.edge then
            return nil
        end
        buffer.fill(V.edge_pos, 0, 0)
        buffer.fill(V.edge_head, 0, 0)
        local ok, found = pcall(vise.native.call, "PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING", "v3,f32,buf,buf->b",
            x, y, z, math.atan2(-fx, fy), V.edge_pos, V.edge_head)
        if not ok then
            V.ai_off.edge = true
            log("pull aside: road edge off for this session: " .. tostring(found))
            return nil
        end
        if found ~= true then
            return nil
        end
        local ex, ey, ez = buffer.readf32(V.edge_pos, 0), buffer.readf32(V.edge_pos, 4), buffer.readf32(V.edge_pos, 8)
        local h = math.rad(buffer.readf32(V.edge_head, 0))
        local rx, ry = -math.sin(h), math.cos(h)
        local lat = V.lateral(ex, ey, x, y, rx, ry)
        -- a crossing road, the other side, or a bridge above: not our edge (written so that NaN fails too)
        if not (rx * fx + ry * fy > 0.8 and lat > -3 and lat < 14 and math.abs(ez - z) < 6) then
            log(string.format("pull aside: road edge not usable (%.1f m right, same way %.2f)", lat, rx * fx + ry * fy))
            return nil
        end
        return ex, ey, rx, ry
    end

    -- The game's road edge is only the end of the lanes. Metres a car parked at (tx, ty) can go further right on flat, free
    -- ground, felt out at its rear, middle and front. shortcut: poles and bins are not seen, only cars and people.
    function V.shoulder(tx: number, ty: number, z: number, fx: number, fy: number, veh: string): number
        local free = C.PULL_SHOULDER_M
        for _, along in { -3, 0, 3 } do
            local gx, gy = V.pull_target(tx, ty, fx, fy, along, 0)
            local mid = V.ground_z(gx, gy, z)
            gx, gy = V.pull_target(tx, ty, fx, fy, along, C.PULL_HALF_CAR_M - 0.5)
            local last = V.ground_z(gx, gy, z)
            if mid == nil or last == nil or math.abs(last - mid) > C.PULL_KERB_M then
                return 0 -- a kerb right under the car, or ground not known
            end
            local got = 0
            while got < free do
                gx, gy = V.pull_target(tx, ty, fx, fy, along, C.PULL_HALF_CAR_M + got)
                local g = V.ground_z(gx, gy, last)
                if g == nil or math.abs(g - last) > C.PULL_KERB_M then
                    break
                end
                local cx, cy = V.pull_target(tx, ty, fx, fy, along, got + 0.5)
                local ok, taken = pcall(vise.native.call, "MISC::IS_POSITION_OCCUPIED", "v3,f32,b,b,b,b,b,h,b->b",
                    cx, cy, g + 0.8, 1.2, false, true, true, false, false, veh, false)
                if not ok or taken == true then
                    break
                end
                last = g
                got += 0.5
            end
            if got < free then -- something is in the way: stay half a metre off it
                free = math.max(got - 0.5, 0)
            end
        end
        return free
    end

    -- drive a little ahead to the right edge of the road, then stop there. A second call for the same stop
    -- (s.pull.retried) measures again from where the car stands now.
    -- shortcut: edge unknown = a fixed distance right of the heading at the start, so a bend skews it.
    function V.pull_aside(s: any): boolean
        local veh, drv = s.vehicle, s.driver
        local x, y, z = pos(veh)
        local p = s.pull
        local retry = p ~= nil and p.retried
        local fx, fy
        if retry then
            fx, fy = p.fx, p.fy
        else
            local ok, hx, hy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
            if ok and type(hx) == "number" and type(hy) == "number" then
                fx, fy = hx, hy
            end
        end
        if x == nil or fx == nil then
            return false
        end
        local ahead = if retry then 10.0 else math.clamp(speed(veh) * 2, 12, 30)
        local right
        local ax, ay = V.pull_target(x :: number, y :: number, fx, fy, ahead, 0)
        local ex, ey, rx, ry = V.road_edge(ax, ay, z :: number, fx, fy)
        if ex ~= nil then
            fx, fy = rx, ry
            right = math.max(V.lateral(ex, ey :: number, x :: number, y :: number, fx, fy) - C.PULL_HALF_CAR_M, 0)
            ahead = math.clamp((right + C.PULL_SHOULDER_M) * 3, ahead, 35) -- from an inner lane: a flat angle, not across the road
            local sx, sy = V.pull_target(x :: number, y :: number, fx, fy, ahead, right)
            local more = V.shoulder(sx, sy, z :: number, fx, fy, veh)
            log(string.format("pull aside: lane edge %.1f m right, %.1f m free beside it", right, more))
            right += more
        elseif retry then
            right = math.clamp(C.PULL_ASIDE_RIGHT_M - V.lateral(x :: number, y :: number, p.x, p.y, fx, fy), 0, C.PULL_ASIDE_RIGHT_M)
        else
            right = C.PULL_ASIDE_RIGHT_M
        end
        local tx, ty = V.pull_target(x :: number, y :: number, fx, fy, ahead, right)
        if retry and ex == nil then
            p.tx, p.ty = tx, ty
        else
            local v, yielding = speed(veh), V.yielding[veh] ~= nil
            s.pull = { x = x, y = y, fx = fx, fy = fy, tx = tx, ty = ty, retried = retry,
                ok_right = if ex ~= nil then right - C.PULL_EDGE_SHORT_M else C.PULL_OK_RIGHT_M,
                -- edge unknown and standing or already sent to the kerb by yield: "not moved right" says nothing, never push it further
                skip = ex == nil and (v < 2.0 or yielding) }
            log(string.format("pull aside: from %.1f m/s, was yielding %s, road edge %s", v, tostring(yielding), tostring(ex ~= nil)))
        end
        V.keep_driver(drv, true)
        if ex ~= nil then -- aim past the parking place on the same line, the car stops short of it
            local k = 1 + C.PULL_STOP_SHORT_M / math.sqrt(ahead * ahead + right * right)
            tx, ty = x + (tx - x) * k, y + (ty - y) * k
        end
        -- the last number is the distance from which the car leaves its lane and drives straight at the target
        local done = V.ai("pull", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
            drv, veh, tx, ty, z :: number, 8.0, 1, 0, C.STYLE_NORMAL, 1.5, if ex ~= nil then ahead + right else 12.0)
        log(string.format("pull aside: task %s, target %.1f m ahead, %.1f m right", tostring(done), ahead, right))
        return done
    end
end

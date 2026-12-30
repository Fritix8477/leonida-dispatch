-- Leonida Dispatch: a car nobody sits in: walk up, press the stop key. Check the plate, put a ticket on the windshield, have it
-- towed, or both. Topics of the talk "vehicle", ctx = { car, p }.
-- In Luau: menu, texts, XP and the tow job (leonida_dispatch/units) are all here, the plugins have none of it.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local hint, valid, pos, dist_between, vehicle_of, driver_of = M.hint, M.valid, M.pos, M.dist_between, M.vehicle_of, M.driver_of

    C.PARKED_NEAR_M = 4 -- to the middle of the car
    C.PARKED_LANE_M = 3 -- this close to the middle of the road it is in the way
    C.PARKED_SCAN_S = 0.5
    C.PARKED_TICKETS = {
        { text = "Blocking traffic", fine = 120, check = "blocks" },
        { text = "Parked in a no-parking zone", fine = 60 },
        { text = "Handicapped spot without a permit", fine = 250 },
        { text = "Blocking a fire hydrant", fine = 150 },
        { text = "Expired registration", fine = 90, check = "expired" },
    }

    V.parked_near = nil :: string?
    V.parked_blocks = false
    local cars: { [string]: any } = {} -- car -> { r, ticket, towing }
    local mine: { [string]: boolean } = {} -- the officer drove these
    local scan_t = 0.0
    C.PARKED_SPARE = 5 -- tickets for things nobody can check that earn XP; one more every C.PARKED_SPARE_S
    C.PARKED_SPARE_S = 300
    local spare = C.PARKED_SPARE

    -- shortcut: a straight road through the nearest road point; in a bend it may be wrong, then the ticket is contested
    local function in_the_way(car: string): boolean
        local x, y, z = pos(car)
        local n = if x ~= nil and V.road_node ~= nil then V.road_node(x, y, z) else nil
        if n == nil or x == nil or y == nil or z == nil then
            return false
        end
        local dx, dy, h = x - n[1], y - n[2], math.rad(n[4])
        return dx * dx + dy * dy < 25 * 25 and math.abs(z - n[3]) < 3 and math.abs(dx * math.cos(h) + dy * math.sin(h)) < C.PARKED_LANE_M
    end

    local function parked(car: any): boolean
        return car ~= nil and valid(car) and driver_of(car) == nil
    end

    local function find(me: string): string?
        if vehicle_of(me) ~= nil or V.busy() ~= nil then
            return nil
        end
        local best, best_d = nil :: string?, C.PARKED_NEAR_M
        for _, car in V.nearby_vehicles(me) do
            local d = dist_between(me, car)
            if d < best_d and not mine[car] and not (V.on_truck ~= nil and V.on_truck(car)) and parked(car) and not V.is_police_car(car) and M.speed(car) < 0.5 then
                best, best_d = car, d
            end
        end
        return best
    end

    local function about(car: string): any
        local p = cars[car]
        if p == nil then
            p = { r = V.record_for(car, { warrant = 0.04, stolen = M.rand() < 0.03 }, car) }
            cars[car] = p
        end
        p.blocks = in_the_way(car)
        return p
    end

    local function write(ctx: any, o: any)
        local p = ctx.p
        p.ticket = true
        local fits = o.check == nil or o.check == "blocks" and p.blocks or o.check == "expired" and p.r.registration == "Expired"
        if o.check == nil and spare < 1 then
            V.add_prior(ctx.car, o.text) -- counts for the car, but five in a row are enough
        elseif fits then
            spare -= if o.check == nil then 1 else 0
            V.add_prior(ctx.car, o.text)
            V.citations += 1
            V.store.set("citations", V.citations)
            M.add_xp(if o.check ~= nil then C.XP.ticket_proof else C.XP.ticket, "Parking ticket")
        else
            M.add_xp(C.XP.ticket_contested, "Parking ticket gets contested")
        end
        M.log(string.format("parked: ticket '%s', in the way %s, fits %s", o.text, tostring(p.blocks), tostring(fits)))
        hint("CITATION", string.format("$%d ticket on the windshield.", o.fine), 5)
    end

    for _, t: any in {
        { name = "plate", order = 10, again = true, label = "Check the plate", run = function(ctx: any)
            V.run_plate(ctx.p.r)
        end },
        { name = "ticket", order = 20, label = "Put a ticket on the windshield", enabled = function(ctx: any): boolean
            return not ctx.p.ticket
        end,
        run = function(ctx: any)
            local names = {}
            for _, o in C.PARKED_TICKETS do
                table.insert(names, o.text)
            end
            table.insert(names, "Retour")
            local function back()
                V.menu_next = function()
                    V.dialog("vehicle", ctx)
                end
            end
            V.menu_next = function()
                V.open_list("CONTRAVENTION", names, function(i: number)
                    if C.PARKED_TICKETS[i] ~= nil and ctx.alive() then
                        write(ctx, C.PARKED_TICKETS[i])
                    end
                    back() -- the tow truck is still to be asked for
                end, back, ctx.alive)
            end
        end },
        { name = "tow", order = 30, label = "Have it towed", enabled = function(ctx: any): boolean
            return not ctx.p.towing and not V.service_active("tow")
        end,
        run = function(ctx: any)
            local p = ctx.p
            p.towing = V.request_service(ctx.me, "tow", ctx.car, function()
                cars[ctx.car] = nil
                if p.ticket or p.blocks or p.r.stolen then
                    M.add_xp(C.XP.ticket, "Vehicle towed")
                end
            end)
        end },
        { name = "leave", order = 90, label = "Leave it", run = function() end },
    } do
        V.topic("vehicle", t)
    end

    V.talker({ name = "vehicle", order = 450, open = function(me: string): boolean
        local car = V.parked_near
        if car == nil or not parked(car) or vehicle_of(me) ~= nil or dist_between(me, car) > C.PARKED_NEAR_M + 1 then
            return false
        end
        return V.dialog("vehicle", { car = car, me = me, p = about(car), alive = function(): boolean
            return parked(car)
        end })
    end })
    V.system({ name = "parked", order = 315, tick = function(me: string, dt: number)
        spare = math.min(C.PARKED_SPARE, spare + dt / C.PARKED_SPARE_S)
        scan_t -= dt
        if scan_t > 0 then
            return
        end
        scan_t = C.PARKED_SCAN_S
        local own = vehicle_of(me)
        if own ~= nil then
            mine[own] = true
        end
        V.parked_near = find(me)
        V.parked_blocks = V.parked_near ~= nil and in_the_way(V.parked_near :: string)
        for car in cars do
            if not valid(car) then
                cars[car] = nil
            end
        end
        for car in mine do
            if not valid(car) then
                mine[car] = nil
            end
        end
    end,
    off = function(_reason: string)
        V.parked_near = nil -- cars stays: no second ticket for the same car after a new shift
    end })
end

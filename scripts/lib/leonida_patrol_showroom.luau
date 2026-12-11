-- Leonida Patrol: patrol car showroom, v2 (2026-12-11, untested in game).
-- Locker room -> "Patrol car showroom": the camera visits the real patrol cars
-- parked around you (they have the police look; a spawned model has none), LB / RB
-- picks the next one, A buys it (it is unlocked and marked white and is yours),
-- B leaves. Nothing is spawned or deleted. Each model has a price and a rank (XP),
-- by its place in the list of models the mod has learned (V.police_models).
-- Natives: CAMERA::CREATE_CAMERA_WITH_PARAMS / SET_CAM_COORD / SET_CAM_ROT /
-- SET_CAM_ACTIVE / RENDER_SCRIPT_CAMS / DESTROY_CAM (verified; rotations in RADIANS),
-- ENTITY::FREEZE_ENTITY_POSITION on the player (verified), GET_ENTITY_FORWARD_VECTOR.
-- Part of leonida_patrol.luau; the main script calls the returned function once.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, pos, valid = M.log, M.hint, M.call, M.pos, M.valid
    local vehicle_of, is_dead, driver_of = M.vehicle_of, M.is_dead, M.driver_of
    local nearby_vehicles = M.nearby_vehicles

    C.SHOW_CAM_HASH = 0x19286A9 -- joaat("DEFAULT_SCRIPTED_CAMERA")
    C.SHOW_RANGE_M = 70 -- cars this close to the player are on show
    C.SHOW_PRICE = { 300, 500, 800, 1200, 2000 }
    C.SHOW_UNLOCK_XP = { 0, 250, 750, 1500, 3000 }
    C.SHOW_INPUT_DELAY_S = 0.7 -- the A press that picked the menu row must not buy

    V.show = nil :: any -- { me, cam, cars, idx, t, frozen }
    V.want_showroom = false
    V.fav_model = vise.storage.get("fav_police_model") -- the model you bought last

    local function rank_name(xp_needed: number): string
        local name = C.RANKS[1].name
        for _, r in C.RANKS do
            if r.xp <= xp_needed then
                name = r.name
            end
        end
        return name
    end

    -- price and rank of a model: its place among the learned models
    local function offer_of(model: string): any
        local models: { string } = {}
        for m in V.police_models do
            table.insert(models, m)
        end
        table.sort(models)
        local at = 1
        for i, m in models do
            if m:upper() == model:upper() then
                at = i
            end
        end
        local k = math.min(at, #C.SHOW_PRICE)
        return { n = at, price = C.SHOW_PRICE[k], xp = C.SHOW_UNLOCK_XP[k] }
    end

    -- aims the camera at a car (diagonally in front of it)
    local function aim(s: any, car: string): boolean
        local x, y, z = pos(car)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", car)
        if x == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then
            return false
        end
        local px, py, pz = x :: number, y :: number, z :: number
        local rx, ry = fy :: number, -(fx :: number)
        local cx, cy, cz = px + (fx :: number) * 7 + rx * 4, py + (fy :: number) * 7 + ry * 4, pz + 1.6
        local dx, dy, dz = px - cx, py - cy, (pz + 0.9) - cz
        local yaw = math.atan2(-dx, dy)
        local pitch = math.atan2(dz, math.sqrt(dx * dx + dy * dy))
        if s.cam == nil then
            local ok_c, cam = call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
                C.SHOW_CAM_HASH, cx, cy, cz, pitch, 0.0, yaw, 45.0, true, 2)
            if not ok_c or type(cam) ~= "number" or cam <= 0 then
                log("showroom: camera refused: " .. tostring(cam))
                return false
            end
            s.cam = cam
            call("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
            call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 800, true, false, 0)
        else
            call("CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, cx, cy, cz, false)
            call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, pitch, 0.0, yaw, 2, false)
        end
        return true
    end

    function V.close_showroom(_keep: boolean?)
        local s = V.show
        if s == nil then
            return
        end
        V.show = nil
        if s.cam ~= nil then
            call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 600, true, false, 0)
            call("CAMERA::SET_CAM_ACTIVE", "i32,b->", s.cam, false)
            call("CAMERA::DESTROY_CAM", "i32,b->", s.cam, false)
        end
        if s.frozen and valid(s.me) then
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.me, false)
        end
        log("showroom: closed")
    end

    local function model_of(car: string): string?
        local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
        if ok and type(m) == "string" then
            return m
        end
        return nil
    end

    local function open(me: string)
        if V.show ~= nil then
            return
        end
        if vehicle_of(me) ~= nil then
            hint("SHOWROOM", "Get out of the car first.", 4)
            return
        end
        local x, y = pos(me)
        if x == nil then
            return
        end
        local cars: { any } = {}
        for _, veh in nearby_vehicles(me) do
            if V.is_police_car(veh) and driver_of(veh) == nil then
                local vx, vy = pos(veh)
                local model = model_of(veh)
                if vx ~= nil and model ~= nil then
                    local d2 = ((vx :: number) - (x :: number)) ^ 2 + ((vy :: number) - (y :: number)) ^ 2
                    if d2 <= C.SHOW_RANGE_M ^ 2 then
                        table.insert(cars, { h = veh, d2 = d2, model = model })
                    end
                end
            end
        end
        table.sort(cars, function(a: any, b: any): boolean
            return a.d2 < b.d2
        end)
        if #cars == 0 then
            hint("SHOWROOM", string.format("No parked patrol car within %d m. Walk to the station parking lot.", C.SHOW_RANGE_M), 6)
            return
        end
        local s: any = { me = me, cam = nil, cars = cars, idx = 1, t = 0, frozen = false }
        if not aim(s, cars[1].h) then
            hint("SHOWROOM", "The camera could not be created.", 5)
            return
        end
        s.frozen = call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", me, true)
        V.show = s
        log(string.format("showroom: open, %d patrol car(s) on show, camera %d", #cars, s.cam))
    end

    local function buy(me: string, s: any)
        local car = s.cars[s.idx]
        if car == nil or not valid(car.h) then
            return
        end
        local offer = offer_of(car.model)
        local name = string.format("Patrol car %d", offer.n)
        if M.xp() < offer.xp then
            hint("SHOWROOM", string.format("%s needs the rank %s.", name, rank_name(offer.xp)), 5)
            return
        end
        if not V.charge(offer.price, name) then
            return
        end
        call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car.h, 1)
        V.own_model(car.model)
        V.my_car = car.h
        V.fav_model = car.model
        vise.storage.set("fav_police_model", car.model)
        log("showroom: bought " .. name .. " model " .. car.model)
        V.close_showroom(true)
        hint("SHOWROOM", string.format("%s is yours. Unlocked and marked white. $%d left.", name, V.pay), 6)
        if V.mark_car ~= nil then
            V.mark_car(me, car.h)
        end
    end

    local function step(me: string, dt: number, s: any)
        s.t += dt
        -- cars that were driven off or are gone drop out of the list
        local cur = s.cars[s.idx]
        if cur == nil or not valid(cur.h) or driver_of(cur.h) ~= nil then
            table.remove(s.cars, s.idx)
            if #s.cars == 0 then
                V.close_showroom(false)
                return
            end
            s.idx = math.min(s.idx, #s.cars)
            aim(s, s.cars[s.idx].h)
            return
        end
        if s.t < C.SHOW_INPUT_DELAY_S then
            return
        end
        local inp = vise.input
        local nxt = inp.pad_just_pressed("RB") or inp.just_pressed("RIGHT")
        local prv = inp.pad_just_pressed("LB") or inp.just_pressed("LEFT")
        if (nxt or prv) and #s.cars > 1 then
            s.idx = if nxt then s.idx % #s.cars + 1 else (s.idx - 2) % #s.cars + 1
            aim(s, s.cars[s.idx].h)
        elseif inp.pad_just_pressed("A") or inp.just_pressed("ENTER") then
            buy(me, s)
        elseif inp.pad_just_pressed("B") or inp.just_pressed("BACKSPACE") then
            V.close_showroom(false)
        end
    end

    -- every tick on duty
    function V.update_showroom(me: string, dt: number)
        if V.want_showroom then
            V.want_showroom = false
            local ok, err = pcall(open, me)
            if not ok then
                log("showroom: open failed: " .. tostring(err))
                V.close_showroom(false)
            end
        end
        local s = V.show
        if s == nil then
            return
        end
        if is_dead(me) or vehicle_of(me) ~= nil then
            V.close_showroom(false)
            return
        end
        local ok, err = pcall(step, me, dt, s)
        if not ok then
            log("showroom: error, closing: " .. tostring(err))
            V.close_showroom(false)
            hint("SHOWROOM", "The showroom closed after an error.", 4)
        end
    end

    -- The panel in the game's own look (UI kit, called from V.kit_hud).
    function V.draw_showroom_kit()
        local s = V.show
        if s == nil then
            return
        end
        local car = s.cars[s.idx]
        if car == nil then
            return
        end
        local offer = offer_of(car.model)
        local locked = M.xp() < offer.xp
        local UI = V.UI
        local Draw = UI.draw
        local cx = Draw.width() / 2
        local top = Draw.height() - 330
        V.draw_shade("mid", cx - 520, 1040, top - 40, top + 250, 0.7)
        local kicker = string.format("PATROL CAR SHOWROOM  ·  %d / %d", s.idx, #s.cars)
        local kw = V.draw_chip(kicker, 0, 0, 13, C.HUD_CHIP_BLUE, false, true)
        V.draw_chip(kicker, cx - kw / 2, top, 13, C.HUD_CHIP_BLUE, false)
        UI.text(string.format("PATROL CAR %d", offer.n), cx, top + 54, { size = Draw.cap_size(34, "condensed"),
            face = "condensed", capline = true, tracking = 1.0, align = "center" })
        local price = string.format("$%d", offer.price)
        local rank = "RANK  " .. string.upper(rank_name(offer.xp))
        local csize = Draw.cap_size(18, "condensed")
        UI.text(price .. "     ·     " .. rank, cx, top + 112, { size = csize, face = "condensed", capline = true,
            tracking = 1.4, align = "center", color = if locked then C.HUD_RED else C.HUD_SOFT })
        local owned = V.owned_models[car.model] == true
        local state = if owned then "YOURS" elseif locked then "LOCKED" else string.format("YOU HAVE $%d", V.pay)
        UI.text(state, cx, top + 146, { size = csize, face = "condensed", capline = true, tracking = 1.4,
            align = "center", color = if locked and not owned then C.HUD_RED else { 120, 220, 150, 1 } })
        local psize = Draw.cap_size(15, "plain")
        UI.text("LB / RB  change      A  buy      B  leave", cx, top + 200, { size = psize, capline = true,
            align = "center", color = C.HUD_SOFT })
    end

    -- plain overlay panel, only when the kit HUD is off
    function V.draw_showroom()
        local s = V.show
        if s == nil or (V.kit_hud_on and not V.hud_failed and V.UI ~= nil) then
            return
        end
        local car = s.cars[s.idx]
        if car == nil then
            return
        end
        local offer = offer_of(car.model)
        local vw, vh = vise.ui.viewport_size()
        if vw <= 0 then
            vw, vh = 1920, 1080
        end
        local x0, y0 = math.floor((vw - 520) / 2), vh - 170
        vise.ui.draw_rect(x0, y0, 520, 110, 0.03, 0.04, 0.055, 0.82, 10)
        vise.ui.draw_text(x0 + 20, y0 + 14, string.format("PATROL CAR %d   ·   $%d   ·   rank %s", offer.n, offer.price,
            rank_name(offer.xp)), 0.95, 0.957, 0.969, 1)
        vise.ui.draw_text(x0 + 20, y0 + 70, "LB / RB change   ·   A buy   ·   B leave", 0.79, 0.81, 0.83, 1)
    end
end

-- Leonida Dispatch: when a fixed place (station, garage, military base) shows on the maps.
-- Part of leonida_dispatch.luau; the main script calls the returned function once.
--   The game keeps a far marker stuck to the rim of the minimap: with every station and garage that made a crown of
--   icons. So a place gets its marker when the player comes close, and all of them while the big map is up.
--   The pause menu stops the game's frames, and VISE runs no script then: nothing can be added once it is open. So the
--   far markers are made on the very tick its button goes down, and removed when the game runs again.
return function(M: any)
    local C: any, V: any, log = M.C, M.V, M.log
    local call, pos = M.call, M.pos

    C.PLACE_SHOW_M = 500
    C.PLACE_HIDE_M = 550 -- a little further, so a marker does not blink at the limit
    C.MAP_OPEN_S = 1.5 -- the menu has this long to open after the button
    C.MAP_GAP_S = 0.4 -- no tick for this long: the game was stopped
    C.MAP_CONTROLS = { 0xD82E0BD2, 0x4A903C11, 0xE31C6A41 } -- joaat: INPUT_FRONTEND_PAUSE, _ALTERNATE, INPUT_MAP

    local px: number?, py: number? = nil, nil
    local open_t, was_down, seen = 0.0, false, false
    local last_t: number? = nil
    local frame, frame_t, moves = nil :: number?, 0.0, 0

    -- `busy`: a menu of the mod is open and the raw button closes it; the game's own control still counts
    local function button_down(busy: boolean): boolean
        local input = vise.input
        if not busy then
            if input.is_down("ESCAPE") or input.pad_is_down("START") then return true end
            if input.just_pressed("ESCAPE") or input.pad_just_pressed("START") then return true end -- a very short tap
        end
        for _, control in C.MAP_CONTROLS do
            local ok, down = call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, control)
            if ok and down == true then return true end
        end
        return false
    end

    -- every tick, first thing: where the player is, and must the big map be ready? True when that changed.
    function V.read_places(me: string, busy: boolean, dt: number): boolean
        local now = M.clock() -- real time: the game's own timer stands still in the pause menu
        local x, y = pos(me)
        if x ~= nil then px, py = x, y end
        local before = V.big_map == true
        local gap = if last_t ~= nil then now - last_t else 0
        last_t = now
        local down = button_down(busy)
        open_t = math.max(0, open_t - dt)
        if before and gap > C.MAP_GAP_S then
            open_t = 0 -- back from the menu; the button that closed it does not count
            if not seen then
                seen = true
                log("map: back from the pause menu, every station and garage was on the big map")
            end
        elseif down and (not was_down or open_t > 0) then
            open_t = C.MAP_OPEN_S
        end
        was_down = down
        -- a VISE set to `game_tick = fixed` keeps ticking in the menu: the frame number stands still
        local ok, n = call("MISC::GET_FRAME_COUNT", "->i32")
        if not ok or n ~= frame then
            frame, frame_t, moves = n, 0, moves + 1
        else
            frame_t += dt
        end
        V.big_map = open_t > 0 or (ok and moves > 60 and frame_t > 0.25) -- a counter that never moved proves nothing
        return V.big_map ~= before
    end

    function V.place_shown(x: number, y: number, shown: boolean): boolean
        if V.big_map then return true end
        if px == nil then return false end
        local limit = if shown then C.PLACE_HIDE_M else C.PLACE_SHOW_M
        return (x - px) ^ 2 + (y - (py :: number)) ^ 2 <= limit ^ 2
    end

    function V.nearest_place(list: { any }): any
        local best, best_d = nil, math.huge
        if px == nil then return nil end
        for _, p in list do
            local d = (p.x - px) ^ 2 + (p.y - (py :: number)) ^ 2
            if d < best_d then best, best_d = p, d end
        end
        return best
    end

    -- the marker a place should have now: kept, made or removed. `check`: a loaded save can wipe markers
    function V.place_blip(id: number?, p: any, check: boolean, make: () -> number?, remove: (number) -> any): number?
        if id ~= nil and check then
            local ok, bx, by = call("MAP::GET_BLIP_COORDS", "i32->v3", id)
            if not ok or type(bx) ~= "number" or math.abs(bx - p.x) > 5 or math.abs((by :: number) - p.y) > 5 then
                remove(id)
                id = nil
            end
        end
        local want = p == V.place_pin or V.place_shown(p.x, p.y, id ~= nil)
        if want and id == nil then return make() end
        if not want and id ~= nil then
            remove(id)
            return nil
        end
        return id
    end
end

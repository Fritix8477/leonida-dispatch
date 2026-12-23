-- Leonida Dispatch: when a fixed place (station, garage, military base) shows on the maps.
-- Part of leonida_dispatch.luau; the main script calls the returned function once.
--   The game keeps a far marker stuck to the rim of the minimap: with every station and garage that made a crown of
--   icons. So a place gets its marker when the player comes close, and all of them while the pause menu (big map) is up.
--   VISE knows `_GET_PAUSE_STATE_FLAGS` from the game's code only: it is believed once it has answered "no" during play.
return function(M: any)
    local C: any, V: any, log = M.C, M.V, M.log
    local call, pos = M.call, M.pos

    C.PLACE_SHOW_M = 350
    C.PLACE_HIDE_M = 400 -- a little further, so a marker does not blink at the limit

    local px: number?, py: number? = nil, nil
    local big_map, trusted, seen = false, false, false

    -- before the places are looked at: where the player is, and is the big map up
    function V.read_places(me: string)
        local x, y = pos(me)
        if x ~= nil then px, py = x, y end
        local ok, paused = call("MISC::_GET_PAUSE_STATE_FLAGS", "->b")
        paused = ok and paused == true
        if ok and not paused then trusted = true end
        big_map = trusted and paused
        if big_map and not seen then
            seen = true
            log("map: pause menu seen, every station and garage is on the big map")
        end
    end

    function V.place_shown(x: number, y: number, shown: boolean): boolean
        if big_map then return true end
        if px == nil then return false end
        local limit = if shown then C.PLACE_HIDE_M else C.PLACE_SHOW_M
        return (x - px) ^ 2 + (y - (py :: number)) ^ 2 <= limit ^ 2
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
        local want = V.place_shown(p.x, p.y, id ~= nil)
        if want and id == nil then return make() end
        if not want and id ~= nil then
            remove(id)
            return nil
        end
        return id
    end
end

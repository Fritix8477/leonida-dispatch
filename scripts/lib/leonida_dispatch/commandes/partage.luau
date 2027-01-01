-- Leonida Dispatch: sharing the controls with the game.
-- Part of leonida_dispatch.luau; the main script calls the returned function once.
--   menus      VISE's UI kit switches the game's actions off (enter a car, interact, jump, shoot) while a menu has the
--              focus. On the keyboard walking stays on, so with the radio left open the player walked up to a car and F
--              did nothing. The keyboard radio only needs the arrows, Enter and Backspace: the rest goes to the game.
--              After a menu closes the kit waits until its buttons are let go; one that reads as held (a worn stick, a
--              key kept down) kept the game's actions off with nothing on screen, so that wait is short now.
--   prompts    the game has one interaction at a time: with a TALK prompt on a colleague, or a door prompt, near the
--              player's own car, F and the trunk went to the wrong one unless the player walked into the car.
--   phone      with the game's phone in hand its buttons (D-pad, Y, X) are for the phone, not for the mod; and LB +
--              D-pad must not take the phone out.
--   aiming     the kit reads "back" and "accept" from the game too, where the mouse has them: aiming closed the radio
--              page and a shot chose a line of it.
--   Alt+P      LARP and VISE's keyboard module turn P into the pause button: the game's menu opened over the duty choice.
return function(M: any)
    local C: any, V: any, log = M.C, M.V, M.log
    local call, valid, pos = M.call, M.valid, M.pos

    -- the game's actions behind the arrow keys: phone, radar mode, character wheel, multiplayer info, HUD special
    C.RADIO_KEY_BLOCK = { 0x4CF871D0, 0x0F39B3D4, 0x972F8D1E, 0xE8342FF2, 0x580C4473 }
    C.MENU_RELEASE_S = 0.6 -- the closing press must not reach the game; longer than that is a stuck button
    C.CAR_REACH_M = 4.5 -- from the middle of the car: its doors and its trunk
    C.CAR_REACH_OUT_M = 5.5
    C.PROMPT_FIRST_M = 2 -- right at the prompt it stays, car or not

    C.PAUSE_CONTROLS = { 0xD82E0BD2, 0x4A903C11 } -- joaat: INPUT_FRONTEND_PAUSE, _ALTERNATE

    C.MOUSE_ACTIONS = { accept = { 1, "RETURN", "A" }, back = { 2, "BACK", "B" } } -- mouse button, then the real key and button

    -- a controller button on its own, while the phone is not out
    function V.pad_plain(button: string): boolean
        local inp = vise.input
        return inp.pad_just_pressed(button) and not inp.pad_is_down("LB") and not inp.pad_is_down("RB") and not V.phone_open()
    end

    function V.phone_open(): boolean
        local ok, open = pcall(function() return vise.gameui.phone.is_open() end) -- not in every VISE
        return ok and open == true
    end

    local tamed: any = nil
    local back_key = "BACKSPACE" -- what the kit reads now
    local closed_at: number? = nil
    -- every tick once the kit is there: the kit calls Input.block_game through its table
    function V.share_controls()
        if vise.input.is_down("ALT") then -- from Alt down, so before the letter
            for _, h in C.PAUSE_CONTROLS do
                call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, true)
                call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 2, h, true)
            end
        end
        if vise.input.pad_is_down("LB") then -- from LB down, so before the D-pad
            for _, h in C.RADIO_KEY_BLOCK do
                call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, false)
            end
        end
        local input = V.UI ~= nil and V.UI.input
        local back = if V.binds ~= nil then V.binds.back.key else back_key
        if input and back ~= back_key and type(input.bind) == "function" then
            back_key = back
            input.bind("back", if back == "BACKSPACE" then { "BACK" } else { "BACK", back }, nil, if back == "BACKSPACE" then "Backspace" else back)
        end
        if not input or input == tamed or type(input.block_game) ~= "function" then return end
        tamed = input
        local block = input.block_game
        input.block_game = function()
            if V.UI ~= nil and V.UI.busy() then
                closed_at = nil
                if V.pad ~= true and V.radio_active ~= nil and V.radio_active() then
                    for _, h in C.RADIO_KEY_BLOCK do
                        call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, false)
                    end
                    return
                end
                block()
                return
            end
            local now = M.now_s()
            if closed_at == nil then closed_at = now end
            if now - (closed_at :: number) < C.MENU_RELEASE_S then block() end
        end
        local pressed = input.pressed
        input.pressed = function(action: string): boolean
            local m = C.MOUSE_ACTIONS[action]
            if m ~= nil and V.radio_active ~= nil and V.radio_active() and vise.input.is_down(m[1]) then
                return vise.input.just_pressed(m[2]) or vise.input.pad_just_pressed(m[3])
            end
            return pressed(action)
        end
        log("input: controls shared with the game")
    end

    -- the player's own car (or the last one driven) within reach, on foot; read four times a second
    local reach: number? = nil
    local read_t = -10
    function V.car_reach(me: string): number?
        local now = M.now_s()
        if now - read_t < 0.25 and now >= read_t then return reach end
        read_t = now
        local limit = if reach ~= nil then C.CAR_REACH_OUT_M else C.CAR_REACH_M
        reach = nil
        local x, y, z = pos(me)
        if x == nil or M.vehicle_of(me) ~= nil then return nil end
        local ok, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
        for _, car in { if ok and last ~= nil then last else false, V.my_car or false } do
            if car and valid(car) then
                local cx, cy, cz = pos(car)
                if cx ~= nil then
                    local d = math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2 + (cz - z) ^ 2)
                    if d <= limit and (reach == nil or d < reach) then reach = d end
                end
            end
        end
        return reach
    end

    -- must a prompt at this distance leave the button to the player's car?
    function V.car_first(me: string, d: number): boolean
        return d > C.PROMPT_FIRST_M and V.car_reach(me) ~= nil
    end
end

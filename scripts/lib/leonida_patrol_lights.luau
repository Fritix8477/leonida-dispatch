-- Leonida Patrol: emergency lights and siren, light bar kept on while the player is out.
-- Part of leonida_patrol.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log = M.log
    local call = M.call
    local valid = M.valid
    local dist_between = M.dist_between
    local vehicle_of = M.vehicle_of
    local is_dead = M.is_dead
    local hint = M.hint

    -- ---------------------------------------------------------------------------
    -- Emergency lights and siren (separately)
    -- ---------------------------------------------------------------------------

    -- The game ties the siren sound to the light bar: SET_VEHICLE_SIREN turns both
    -- on, SET_VEHICLE_HAS_MUTED_SIRENS silences the sound and keeps the lights.
    -- Signatures as vise-menu 0.3.2 calls them (natives.hpp: Vehicle, bool).
    V.siren_sound = false -- the player's choice, kept across cars
    V.siren_check_timer = -1.0 -- one more read-back a second later
    V.siren_check_veh = nil
    V.mute_veh = nil -- car whose siren is kept muted (lights only)
    V.mute_timer = 0.0
    -- the game turns the light bar off when the player gets out; keep it on
    -- (siren muted while nobody is inside, the player's choice back on return)
    V.lights_veh = nil -- car whose lights the player switched on
    V.lights_left = false -- player is out of that car
    V.lights_tries = 0
    V.lights_timer = 0.0
    V.lights_out_s = 0.0 -- seconds since the player got out
    C.LIGHTS_KEEP_M = 250

    -- The game darkens the light bar when the driver gets out, and while nobody sits
    -- at the wheel it ignores every switch (2026-12-11: SET_VEHICLE_SIREN "off ->
    -- car says true"; SET_SIREN_WITH_NO_DRIVER and SET_SIREN_BYPASS_MP_DRIVER_CHECK
    -- ran without error and changed nothing, so they are gone). With the patrol
    -- partner in the car, the partner slides behind the wheel and the bar is
    -- restarted with a driver present (off, then on at the next check:
    -- SET_VEHICLE_SIREN is a toggle). Back to the passenger side when the player
    -- comes within C.WHEEL_BACK_M; getting in restarts the bar once more.
    C.WHEEL_BACK_M = 3.5
    V.lights_restart_veh = nil :: string? -- second half of a restart due
    V.wheel_pending = false -- partner just took the wheel: restart at the next check

    function V.partner_in(veh: string): any
        local p: any = V.partner
        if p ~= nil and valid(p.ped) and not is_dead(p.ped) and vehicle_of(p.ped) == veh then
            return p
        end
        return nil
    end

    function V.restart_lights(veh: string, why: string)
        call("VEHICLE::SET_VEHICLE_SIREN", "h,b->", veh, false) -- toggle: off
        local _, now = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
        V.lights_restart_veh = veh
        log("lights: restart (" .. why .. "), off -> car says " .. tostring(now))
    end

    -- the partner leaves the wheel for a free passenger seat
    function V.partner_off_wheel(p: any, veh: string)
        for _, seat in { 0, 1, 2 } do
            local ok, free = call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", veh, seat)
            if ok and free == true then
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, veh, seat)
                p.at_wheel = false
                log("lights: partner back to seat " .. seat)
                return
            end
        end
    end

    -- every 0.5 s while on duty
    function V.keep_lights(me: string)
        local veh = V.lights_veh
        if veh == nil then
            return
        end
        if not valid(veh) or dist_between(me, veh) > C.LIGHTS_KEEP_M then
            V.lights_veh = nil
            return
        end
        if V.lights_restart_veh == veh then
            V.lights_restart_veh = nil
            local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
            if ok and on ~= true then
                call("VEHICLE::SET_VEHICLE_SIREN", "h,b->", veh, true) -- toggle: on
            end
            local _, now = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
            log("lights: restart, on -> car says " .. tostring(now))
            return
        end
        if vehicle_of(me) == veh then
            if V.lights_left then
                V.lights_left = false
                local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
                if ok and on == true then
                    call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", veh, not V.siren_sound)
                    V.mute_veh = if V.siren_sound then nil else veh
                    V.restart_lights(veh, "back in") -- the bar went dark when the driver left
                else
                    V.lights_veh = nil -- the player switched them off on the way in
                end
            end
            return
        end
        if not V.lights_left then
            V.lights_left, V.lights_out_s = true, 0.0
            log("lights: player out, nobody at the wheel keeps the bar dark")
        end
        V.lights_out_s += 0.5
        call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", veh, true)
        local p = V.partner_in(veh)
        if p == nil then
            return
        end
        local d = dist_between(me, veh)
        if p.at_wheel then
            if V.wheel_pending then
                V.wheel_pending = false
                V.restart_lights(veh, "partner at the wheel")
            elseif d <= C.WHEEL_BACK_M then
                V.partner_off_wheel(p, veh) -- make room: the player is about to get in
            end
            return
        end
        if V.lights_out_s >= 1.0 and d > C.WHEEL_BACK_M + 1 then
            local ok, free = call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", veh, -1)
            if ok and free == true then
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, veh, -1)
                p.at_wheel = true
                V.wheel_pending = true -- the seat change shows a frame later
                log("lights: partner takes the wheel to keep the bar on")
            end
        end
    end

    -- L3 in a car: once = lights only (or all off when on), twice = lights + siren
    -- (or siren off when it is on). On foot L3 stays the game's.
    C.DOUBLE_TAP_S = 0.35
    V.l3_taps = 0
    V.l3_timer = 0.0

    -- `taps` (L3) sets a state; else lights_key / siren_key toggle
    local function toggle_emergency(me: string, lights_key: boolean, siren_key: boolean, taps: number?)
        local veh = vehicle_of(me)
        if veh == nil then
            hint("PATROL", "Get in a police car first.", 3)
            return
        end
        local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
        local lights_on = ok and on == true
        -- L3 in a police car is the game's own light bar button: each press has
        -- already flipped the lights by now. Undo that in our view of "before".
        if taps ~= nil and taps % 2 == 1 then
            lights_on = not lights_on
        end
        local now_on = ok and on == true -- what the car shows right now
        if taps == 1 then
            if lights_on then
                lights_on, V.siren_sound = false, false
            else
                lights_on, V.siren_sound = true, false
            end
        elseif taps ~= nil and taps >= 2 then
            if lights_on and V.siren_sound then
                V.siren_sound = false -- siren off, lights stay
            else
                lights_on, V.siren_sound = true, true
            end
        end
        if lights_key then
            lights_on = not lights_on
        end
        if siren_key then
            V.siren_sound = not V.siren_sound
            if V.siren_sound then
                lights_on = true -- a siren without lights is not a thing
            end
        end
        -- vise-menu's toggle (only SET_VEHICLE_SIREN, unmuted) works in game; muting
        -- first left the car dark. So: unmute, switch, and mute only afterwards.
        local function says(): string
            local ok_l, now_l = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
            local ok_a, now_a = call("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON", "h->b", veh)
            return string.format("lights=%s sound=%s", if ok_l then tostring(now_l) else "?", if ok_a then tostring(now_a) else "?")
        end
        -- mute first when only the lights are wanted (and again after the switch)
        call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", veh, lights_on and not V.siren_sound)
        -- In game 2026-12-11 SET_VEHICLE_SIREN turned out to be a TOGGLE: every call
        -- flips the light bar whatever bool it gets (once per frame; a second call in
        -- the same frame does nothing). IS_VEHICLE_SIREN_ON matches the screen. So
        -- call it only when the car is not already in the wanted state.
        local after_switch = "unchanged"
        if now_on ~= lights_on then
            call("VEHICLE::SET_VEHICLE_SIREN", "h,b->", veh, lights_on)
            after_switch = says()
        end
        local after_mute = "-"
        if lights_on and not V.siren_sound then
            call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", veh, true)
            after_mute = says()
        end
        log(string.format("siren: asked lights=%s sound=%s; after switch %s; after mute %s",
            tostring(lights_on), tostring(V.siren_sound), after_switch, after_mute))
        V.siren_check_timer = 1.0
        V.siren_check_veh = veh
        V.mute_veh = if lights_on and not V.siren_sound then veh else nil
        V.mute_timer = 1.0
        V.lights_veh = if lights_on then veh else nil
        V.lights_left, V.lights_tries = false, 0
        if lights_on then
            V.learn_car(veh) -- a car with a light bar is a police car
        end
        local text = if not lights_on then "Lights off." elseif V.siren_sound then "Lights and siren on." else "Lights on, siren off."
        hint("PATROL", text, 2)
    end
    M.toggle_emergency = toggle_emergency
end

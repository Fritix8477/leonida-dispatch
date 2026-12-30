-- Leonida Dispatch: a call from the offer to the scene. Offered -> accepted -> drive there -> started.
-- A kind of call with its own way to start is a block:  V.call_type{ name, order, match = fn(kind) -> bool, arrive_m,
--   start = fn(me, kind, place?) -> bool (place nil: right here), none = fn(place?) -> text when nothing is there }
-- Everything else (accidents, armed groups, suspects) starts the way it always did, see V.start_call.
-- State: V.offer (waiting for an answer), V.offer_place, V.offer_timer, V.respond (on the way), V.next_call (seconds).
-- Several open calls at once: rue/board.luau (V.offer_call / V.respond.call = the number there).

return function(M: any)
    local C: any, V: any = M.C, M.V
    local GameUI, log, hint, call, pos = M.GameUI, M.log, M.hint, M.call, M.pos
    local rand, rand_int = M.rand, M.rand_int

    -- a real place (missions/places) between these distances; within the arrive distance the call starts
    C.CALL_MIN_M, C.CALL_MAX_M = 300, 1500
    C.CALL_ARRIVE_M = 50
    C.CALL_ARRIVE_FOOT_M = 45 -- calls on foot: the suspect is picked near the place itself
    C.CALL_PREPARE_SHOOTOUT_M = 135 -- prepare actors while the player is still driving toward the scene
    C.CALL_ARRIVE_SHOOTOUT_M = 36 -- last try when the ground around a scene is not yet available
    C.CALL_RESPOND_S = 300
    C.BLIP_YELLOW = 0x96085F9C

    V.offer, V.offer_place, V.offer_call, V.respond = nil, nil, nil, nil
    V.offer_timer, V.next_call = 0, 30
    -- without the board (its part or the plugin is off) there is one offer at a time
    function V.board_active(): boolean
        return false
    end
    function V.board_gap(_x: number, _y: number): number
        return math.huge
    end
    for _, name in { "board_take", "board_back", "board_drop", "board_arrive", "board_now", "open_board", "board_rumour" } do
        V[name] = function() end
    end
    function V.next_call_in(min: number?, max: number?)
        V.next_call = rand_int(min or C.CALLOUT_MIN_S, max or C.CALLOUT_MAX_S)
    end

    -- ---------------------------------------------------------------------
    -- Kinds of calls
    -- ---------------------------------------------------------------------
    local types, add_type = V.registry()
    V.call_type = add_type
    -- kinds that are not dispatched but still name a stop (street events, the people of a call)
    V.kinds = {} :: { [string]: any }
    function V.add_kind(kind: any): any
        V.kinds[kind.id] = kind
        return kind
    end
    function V.kind_by_id(id: any): any
        for _, k in C.CALLOUTS do
            if k.id == id then
                return k
            end
        end
        return V.kinds[id] or C.SELF_STOP
    end
    local function type_of(kind: any): any
        for _, t in types do
            if t.match(kind) then
                return t
            end
        end
        return nil
    end

    function V.is_night(): boolean -- CLOCK::GET_CLOCK_HOURS, verified "->i32"
        local ok, hour = call("CLOCK::GET_CLOCK_HOURS", "->i32")
        return ok and type(hour) == "number" and (hour >= 21 or hour < 5)
    end
    -- a call by weight (C.CALLOUTS[i].weight, default 1); `night` / `day` scale it by the game clock
    function V.kind_weight(k: any, night: boolean): number
        return (k.weight or 1) * ((if night then k.night else k.day) or 1)
    end
    -- one of a list by weight; never the one named `last` unless it is the only one
    function V.pick_weighted(list: { any }, weight: (any) -> number, last: any?): any
        local total = 0
        for _, k in list do
            total += if k == last then 0 else weight(k)
        end
        if total <= 0 then
            return list[1]
        end
        local r = rand() * total
        for _, k in list do
            r -= if k == last then 0 else weight(k)
            if r <= 0 and k ~= last then
                return k
            end
        end
        return list[1]
    end
    -- the next call and its place. skip = fn(kind): not this one. nil = nothing fits
    function V.pick_call(me: string, skip: ((any) -> boolean)?): (any, any)
        local kinds: { any } = {}
        for _, k in if V.duty_mode == "swat" then C.SWAT_CALLOUTS else C.CALLOUTS do
            if (skip == nil or not skip(k)) and V.rep_weight(k) > 0 then
                table.insert(kinds, k)
            end
        end
        local night = V.is_night()
        for _ = 1, 4 do
            local kind, place = V.dispatch_rotation.choose(me, kinds, night)
            if kind == nil then
                return nil, nil
            elseif place == nil or V.board_gap(place.x, place.y) > 0 then
                if kind.require_place and place == nil then
                    return nil, nil
                end
                V.dispatch_rotation.record(kind, place) -- also the ones on the board that are never offered
                log("dispatch rotation: " .. kind.id .. " at " .. (if place ~= nil then place.name else "local"))
                return kind, place
            end
        end
        return nil, nil -- everything in reach already has an open call
    end

    -- ---------------------------------------------------------------------
    -- The call begins, at its place or right here
    -- ---------------------------------------------------------------------
    -- The dispatcher makes its own suspect (suspects/suspect); the old search of the traffic / the people around is the
    -- fallback. true: a suspect or a search is under way.
    function V.hunt(me: string, kind: any, place: any?): boolean
        if V.spawn_suspect ~= nil and V.spawn_suspect(me, kind, place) then
            return true
        end
        return V.hunt_old(me, kind, place)
    end
    function V.hunt_old(me: string, kind: any, place: any?): boolean
        if kind.on_foot then
            return V.find_foot_suspect(me, kind, place)
                or (place ~= nil and not kind.require_place and V.find_foot_suspect(me, kind))
        end
        return M.start_search(me, "callout", kind)
    end
    -- false = nothing there, dispatch said so
    function V.start_call(me: string, kind: any, place: any?): boolean
        local at = if place ~= nil then "Sur scene a " .. place.name else nil
        local t = type_of(kind)
        local ok, none = false, nil :: string?
        if t ~= nil then
            ok = t.start(me, kind, place)
            none = if ok then nil else t.none(place)
        elseif kind.scene then
            ok = V.begin_scene(me, kind, place)
            none = if at ~= nil then at .. ", mais l'accident a deja ete eclairci. Appel ferme." else "Rien trouve sur place. Appel ferme."
        else
            ok = place ~= nil and V.use_pre_suspect ~= nil and V.use_pre_suspect(me, kind) -- the suspect was waiting there
            if ok then
                return true
            end
            ok = V.hunt(me, kind, place)
            if kind.on_foot then
                none = if at ~= nil then at .. ", mais personne ne correspond a la description. Appel ferme."
                    else "Personne ne correspond a la description ici. Appel ferme."
            else
                none = "Le central ne parvient pas a localiser les suspects pour le moment."
                if ok and M.stop() == nil then
                    hint("DISPATCH", if at ~= nil then at .. ". La depeche localise le suspect..."
                        else "Repondre. La depeche localise le suspect...", 4)
                end
            end
        end
        if not ok then
            hint("DISPATCH", none, 6)
            V.next_call_in()
        end
        return ok
    end

    -- ---------------------------------------------------------------------
    -- On the way
    -- ---------------------------------------------------------------------
    -- call_n: its number on the board. Already on the way to another one: that one is open again
    function V.begin_respond(me: string, kind: any, place: any, call_n: number?)
        local old = V.respond
        if old ~= nil then
            V.cancel_respond(nil, true)
            V.drop_prepared(old)
            V.board_back(old.call)
        end
        local id, err = GameUI.blip({ coords = { x = place.x, y = place.y, z = place.z },
            style = C.BLIP_STYLE_WAYPOINT, color = C.BLIP_YELLOW, icon = "callout" })
        if id == nil then
            log("call marker failed: " .. tostring(err))
        end
        V.respond = { kind = kind, place = place, blip = id, timer = 0, call = call_n }
        V.board_take(call_n)
        V.set_route(place.x, place.y, place.z)
        log(string.format("respond: %s at %s (%.0f, %.0f), %.0f m", kind.id, place.name, place.x, place.y,
            V.place_dist(me, place)))
        hint("DISPATCH", string.format("Repondez a %s, %s loin. Marque en jaune sur votre carte.", place.name,
            string.lower(V.fmt_dist(V.place_dist(me, place)))), 7)
        V.say({ "j_enroute" })
    end

    -- what was already made for a call nobody drives to any more
    function V.drop_prepared(r: any)
        if r.shootout_started and V.shootout ~= nil then
            V.clear_shootout(M.player_ped(), nil)
        elseif V.sp ~= nil and V.sp.wait then
            V.cancel_spawn_suspect()
        elseif V.drop_pre_suspect ~= nil then
            V.drop_pre_suspect()
        end
    end

    -- keep: what was prepared at the place is still needed (arrived)
    function V.cancel_respond(why: string?, keep: boolean?)
        local r = V.respond
        if r == nil then
            return
        end
        V.remove_blip(r.blip)
        V.respond = nil
        V.clear_route()
        if not keep then
            V.drop_prepared(r)
        end
        if why ~= nil then
            hint("DISPATCH", why, 5)
        end
    end
    -- the officer calls it off: others can have it
    function V.give_back_call()
        local n = V.respond.call
        V.cancel_respond("Intervention annulee.")
        V.board_back(n)
        V.next_call_in()
    end

    function V.update_respond(me: string, dt: number)
        local r = V.respond
        if r == nil then
            return
        end
        r.timer += dt
        -- the clock only runs against someone who is not on his way: 60 m closer and it starts again
        local distance = V.place_dist(me, r.place)
        if r.near == nil or distance < r.near - 60 then
            r.near, r.timer = distance, if r.near == nil then r.timer else 0
        end
        if r.timer > C.CALL_RESPOND_S and distance > 150 then
            V.cancel_respond("You took too long. Call reassigned to another unit.")
            V.board_drop(r.call)
            V.next_call_in()
            return
        end
        r.pre_poll = (r.pre_poll or 0) - dt
        if r.kind.shootout then
            if r.shootout_started then
                if V.shootout == nil or V.shootout.phase == "fight" then
                    V.cancel_respond(nil, true)
                    V.board_arrive(r.call)
                end
            elseif distance <= C.CALL_PREPARE_SHOOTOUT_M and r.pre_poll <= 0 then
                r.pre_poll = 0.75
                if V.begin_shootout(me, r.kind, r.place) then
                    r.shootout_started = true
                elseif distance <= C.CALL_ARRIVE_SHOOTOUT_M then
                    r.ground_attempts = (r.ground_attempts or 0) + 1
                    if r.ground_attempts < 16 then return end
                    V.cancel_respond(nil)
                    V.board_drop(r.call)
                    hint("DISPATCH", "Le secteur n'est pas accessible. Intervention close.", 6)
                    V.next_call_in()
                end
            end
            return
        end
        local t = type_of(r.kind)
        if t == nil then
            local prep_distance = if r.kind.on_foot then C.SPAWN_PREP_FOOT_M else C.SPAWN_PREP_M
            if not r.kind.scene and not r.pre and V.sp == nil and V.search == nil and V.spawn_suspect ~= nil
                and distance <= prep_distance and r.pre_poll <= 0 then
                r.pre_poll = 0.75
                r.pre = V.spawn_suspect(me, r.kind, r.place, true)
            end
            if V.snap_pre ~= nil then
                V.snap_pre(me)
            end
            if r.kind.join_pursuit and V.pre ~= nil and V.pre.snapped and V.sp == nil and distance <= 95
                and V.use_pre_suspect(me, r.kind) then
                V.cancel_respond(nil, true)
                V.board_arrive(r.call)
                return
            end
        end
        local arrive = if t ~= nil then t.arrive_m elseif r.kind.on_foot then C.CALL_ARRIVE_FOOT_M else C.CALL_ARRIVE_M
        if V.search ~= nil or V.sp ~= nil or distance > arrive then
            return
        end
        V.cancel_respond(nil, true)
        V.board_arrive(r.call)
        V.start_call(me, r.kind, r.place)
    end

    -- ---------------------------------------------------------------------
    -- Offers
    -- ---------------------------------------------------------------------
    function V.drop_offer()
        V.offer, V.offer_place, V.offer_call, V.offer_timer = nil, nil, nil, 0
        if V.offer_toast ~= nil then
            V.offer_toast.expires = M.clock()
            V.offer_toast = nil
        end
    end

    -- the accept key: the call on screen; with none on screen the list of open calls
    function V.accept_offer(me: string)
        local kind, place, call_n = V.offer, V.offer_place, V.offer_call
        if kind == nil then
            V.open_board(me)
            return
        elseif V.busy(false, "offer") ~= nil then
            return
        end
        V.drop_offer()
        log("call accepted: " .. kind.id)
        if place ~= nil then
            V.begin_respond(me, kind, place, call_n)
        elseif V.start_call(me, kind, nil) then
            V.say({ "j_enroute" })
        end
    end
    function V.decline_offer()
        if V.offer == nil then
            return
        end
        V.board_drop(V.offer_call)
        V.drop_offer()
        V.next_call_in()
        hint("CENTRAL", "10-4, appel reaffecte a une autre unite.", 4)
        V.say({ V.voice_pick("gone") })
    end

    function V.make_offer(me: string, kind: any, place: any?, call_n: number?)
        V.offer, V.offer_timer, V.offer_place, V.offer_call = kind, C.CALLOUT_ACCEPT_S, place, call_n
        local kind_clip = V.voice_pick("kind_" .. kind.id, 1 + #(kind.more or {}))
        local variant = tonumber(string.match(kind_clip, "%d+$")) or 1
        local brief = if variant == 1 then kind.brief else kind.more[variant - 1]
        if not V.voice_has(kind_clip) then
            kind_clip = "kind_" .. kind.id
        end
        local where = V.area_of(me)
        if place ~= nil then
            local b = (brief:gsub(" near you%.", "."))
            b = (b:gsub(" in your area%.", "."))
            brief = string.format("%s Pres de %s, a %s.", b, place.name, string.lower(V.fmt_dist(V.place_dist(me, place))))
            where = V.voice_place(place.x, place.y)
        end
        -- stays until the call is taken or runs out (update_hud closes it)
        V.offer_toast = hint("DISPATCH: " .. string.upper(kind.title), brief, C.CALLOUT_ACCEPT_S,
            { key = "accept", label = "Accepter", secondary = { key = "decline", label = "Refuser" } })
        V.say({ if kind.officerdown then "od_alarm" else V.voice_pick("intro"), kind_clip, "place_" .. where, V.voice_pick("ask") })
    end

    -- a menu or a screen hides the offer: it waits
    function V.offer_covered(): boolean
        return V.show ~= nil or V.want_showroom or V.ui_busy or V.panel ~= nil or V.screen_shown == false
            or (V.talk_open and (GameUI.is_menu_open() or V.cop_menu_open)) == true
    end
    function V.update_dispatch(me: string, dt: number)
        local covered = V.offer_covered()
        if V.offer ~= nil then
            if covered then
                if V.offer_toast ~= nil then
                    V.offer_toast.expires = M.clock() + V.offer_timer
                end
                return
            end
            V.offer_timer -= dt
            if V.offer_timer <= 0 then
                local still_open = V.offer_call ~= nil
                V.drop_offer()
                if not still_open then -- else it waits on the board
                    V.next_call_in()
                    hint("DISPATCH", "Appel reaffecte a une autre unite.", 4)
                    V.say({ V.voice_pick("gone") })
                end
            end
            return
        end
        local requested = V.radio_force_dispatch == true
        V.radio_force_dispatch = false
        if (covered and not requested) or V.busy() ~= nil or (not M.callouts_enabled() and not requested) then
            return
        end
        if V.board_active() and not requested then
            if V.next_call <= 0 then -- asked for one
                V.next_call_in()
                V.board_now()
            end
            return
        end
        V.next_call -= dt
        if V.next_call > 0 then
            return
        end
        local kind, place = V.pick_call(me)
        if kind == nil then
            V.next_call = 8
            if requested then
                hint("CENTRAL", "Aucun lieu adapte a proximite. Demandez un autre appel.", 5)
            end
            return
        end
        V.make_offer(me, kind, place, nil)
    end
end

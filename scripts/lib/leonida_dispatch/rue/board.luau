-- Leonida Dispatch: the board of open calls. Up to four are open at once, each with a white marker. The accept key opens
-- the list, a call is only taken by picking it there; another one can be picked on the way, the old one is open again then.
-- What becomes of them without the officer is decided in plugins-source/leonida_rs/src/board.rs; without the plugin dispatch offers one call
-- at a time as before (leonida_dispatch/rue/dispatch). In Luau: menu, messages, markers and the calls are only reachable here.
-- A unit that got there first is really at the place: place.cops, built by leonida_dispatch/rue/incident.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local GameUI, log, hint, pick, rand = M.GameUI, M.log, M.hint, M.pick, M.rand

    C.BOARD_FAR_M = 3000 -- driven away from
    C.BOARD_JOIN_S = 90 -- a unit that was there first helps in a pursuit that starts this soon
    -- what a call turns into when nobody comes: always a more urgent one
    C.BOARD_WORSE = { domestic = "knife", brawl = "knife", party = "brawl", cabfare = "brawl", vandalism = "brawl", disturbance = "brawl",
        drunk = "brawl", shoplift = "holdup", suspicious = "alarm", trespass = "alarm", alarm = "homeinvasion", dealing = "drugdeal" }

    local ready, running = false, false
    local calls: { any } = {} -- { n, kind, place, blip, unit, state = nil | "unit" | "scene" | "help" }
    local last_n = 0
    local wants, news = 0, {} :: { string } -- from the plugin, worked off in the tick
    local joined: any = nil -- { unit, t }

    vise.events.on("lp.rs.pong", function(names: any)
        ready = string.find(tostring(names), "board", 1, true) ~= nil
    end)
    vise.events.on("lp.rs.board.want", function()
        wants += 1
    end)
    vise.events.on("lp.rs.board.news", function(text: any)
        table.insert(news, tostring(text))
    end)
    local function tell(text: string)
        vise.events.emit("lp.rs.board", text)
    end

    local function by_n(n: any): (any, number)
        for i, c in calls do
            if c.n == n then
                return c, i
            end
        end
        return nil, 0
    end
    local function unmark(c: any)
        if c.blip ~= nil then
            V.remove_blip(c.blip)
            c.blip = nil
        end
    end
    local function mark(c: any)
        unmark(c)
        local id, err = GameUI.blip({ coords = { x = c.place.x, y = c.place.y, z = c.place.z }, style = C.BLIP_STYLE_WAYPOINT,
            color = C.COLOR_WHITE, icon = "callout" })
        if id == nil then
            log("board: marker failed: " .. tostring(err))
        end
        c.blip = id
    end
    local function remove(n: any)
        local c, i = by_n(n)
        if c == nil then
            return
        end
        unmark(c)
        table.remove(calls, i)
        if V.offer_call == n then
            V.drop_offer()
        end
    end

    -- only what can happen at that place: no home invasion at a gas station
    local function worse_of(kind: any, place: any): any
        local id = C.BOARD_WORSE[kind.id]
        local k = if id ~= nil then V.kind_by_id(id) else nil
        return if k ~= nil and k.id == id and (k.prio or 1) > (kind.prio or 1)
            and (k.places == nil or place.kind == nil or table.find(k.places, place.kind) ~= nil) then k else nil
    end

    function V.board_active(): boolean
        return running
    end
    function V.board_count(): number
        return #calls
    end
    -- metres to the closest open call (0 = there is one at this place)
    function V.board_gap(x: number, y: number): number
        local gap = math.huge
        for _, c in calls do
            gap = math.min(gap, math.sqrt((c.place.x - x) ^ 2 + (c.place.y - y) ^ 2))
        end
        return gap
    end
    -- what people on the street have heard: the closest open call within 1.5 km
    function V.board_rumour(me: string): string?
        local x, y = M.pos(me)
        local best, near = nil :: string?, 1500
        for _, c in if x ~= nil then calls else {} do
            local d = math.sqrt((c.place.x - x) ^ 2 + (c.place.y - y) ^ 2)
            if d < near then
                best, near = c.place.name, d
            end
        end
        return best
    end
    function V.board_now()
        tell("now")
    end
    -- the officer is on the way / gives it back / it is over
    function V.board_take(n: number?)
        local c = by_n(n)
        if c ~= nil then
            unmark(c) -- the yellow marker of the way there takes over
            tell("take " .. c.n)
        end
    end
    function V.board_back(n: number?)
        local c = by_n(n)
        if c ~= nil then
            mark(c)
            tell("back " .. c.n)
        end
    end
    function V.board_drop(n: number?)
        if by_n(n) ~= nil then
            remove(n)
            tell("drop " .. n :: number)
        end
    end
    -- the officer is there. Calls with people have the unit at the place; in the others it helps to chase the suspect
    function V.board_arrive(n: number?)
        local c = by_n(n)
        if c == nil then
            return
        end
        if c.place.cops ~= nil and c.kind.incident == nil and c.kind.shootout == nil and c.kind.scene == nil then
            joined = { unit = c.unit, t = 0.0 }
            hint("RADIO", c.unit .. ": The suspect just left. You lead, I follow.", 6)
        end
        V.board_drop(n)
    end

    -- ---------------------------------------------------------------------
    -- The list
    -- ---------------------------------------------------------------------
    local STATE = { unit = "%s est en route.", scene = "%s est sur place.", help = "%s demande de l'aide !" }
    function V.open_board(me: string)
        if not running then
            return
        end
        local busy = V.busy(false, "respond")
        local here = if V.offer_call == nil then V.offer else nil -- a call that can only happen right here is not on the board
        if busy ~= nil and busy ~= "offer" then
            hint("DISPATCH", "Finish what you are doing first.", 4)
            return
        elseif #calls == 0 and here == nil then
            hint("DISPATCH", "No open calls right now.", 4)
            return
        end
        local list = table.clone(calls)
        table.sort(list, function(a: any, b: any): boolean
            if a.kind.prio ~= b.kind.prio then
                return (a.kind.prio or 1) > (b.kind.prio or 1)
            end
            return a.n < b.n
        end)
        local rows: { any } = {}
        for _, c in list do
            local mine = V.respond ~= nil and V.respond.call == c.n
            table.insert(rows, { text = c.kind.title, enabled = not mine, badge = V.fmt_dist(V.place_dist(me, c.place)),
                description = string.format("Code %d, %s.", c.kind.prio or 1, c.place.name)
                    .. (if mine then " Vous y allez." elseif c.state ~= nil then " " .. string.format(STATE[c.state], c.unit) else "") })
        end
        if here ~= nil then
            table.insert(list, { n = 0 })
            table.insert(rows, { text = here.title, description = string.format("Code %d, tout pres d'ici.", here.prio or 1) })
        end
        V.open_list("APPELS EN COURS", rows, function(i: number)
            V.want_call = list[i].n
        end, nil, nil, "central")
    end

    -- ---------------------------------------------------------------------
    -- What comes from the plugin
    -- ---------------------------------------------------------------------
    local function on_board(kind: any): boolean
        for _, c in calls do
            if c.kind == kind then
                return true
            end
        end
        return false
    end

    local function new_call(me: string)
        local free = V.busy() == nil and not V.offer_covered()
        local kind, place = V.pick_call(me, on_board)
        if kind == nil then
            return
        end
        if place == nil then -- it can only happen right here: now or never
            if free then
                V.make_offer(me, kind, nil, nil)
            end
            return
        end
        last_n += 1
        local c: any = { n = last_n, kind = kind, place = place }
        table.insert(calls, c)
        mark(c)
        local w = worse_of(kind, place)
        tell(string.format("add %d %d %d", c.n, kind.prio or 1, if w ~= nil then w.prio else 0))
        log(string.format("board: %d %s at %s, %d open", c.n, kind.id, place.name, #calls))
        if free then
            V.make_offer(me, kind, place, c.n)
        elseif kind.prio == 3 then
            hint("DISPATCH", string.format("New call, code 3: %s.", kind.title), 4)
        end
    end

    local function free_unit(): string
        local free = table.clone(C.BACKUP_UNITS)
        for _, c in calls do
            local at = if c.unit ~= nil then table.find(free, c.unit) else nil
            if at ~= nil then
                table.remove(free, at)
            end
        end
        return pick(if #free > 0 then free else C.BACKUP_UNITS)
    end

    local function happens(c: any, what: string)
        local mine = V.respond ~= nil and V.respond.call == c.n
        local free = V.busy(false, "offer") == nil -- on patrol: time to listen to the small things
        log(string.format("board: %d %s: %s", c.n, c.kind.id, what))
        if what == "worse" then
            local w = worse_of(c.kind, c.place)
            if mine or w == nil or on_board(w) then
                return
            end
            local old = c.kind.title
            if V.offer_call == c.n then
                V.drop_offer()
            end
            c.kind = w
            if free then
                hint("DISPATCH", string.format("%s got worse. Now code %d: %s.", old, w.prio, w.title), 6)
            end
        elseif what == "unit" then
            c.unit, c.state = free_unit(), "unit"
            if c.kind.prio == 3 then -- the officer has a longer way: a unit is there when a scene is built
                c.place.cops = if rand() < 0.6 then 2 else 1
            end
            if free or mine then
                hint("RADIO", string.format("%s: I'm on my way. %s.", c.unit, c.kind.title), 4)
            end
        elseif what == "scene" then
            c.state = "scene"
            local inc = V.incident
            if inc ~= nil and inc.place == c.place then
                return -- the officer is nearly there and would see nobody arrive
            end
            c.place.cops = if (c.kind.prio or 1) >= 2 and rand() < 0.6 then 2 else 1
            if mine then
                hint("RADIO", c.unit .. ": I'm on scene, waiting for you.", 5)
            end
        elseif what == "help" then
            c.state = "help"
            if free or mine or V.respond ~= nil or c.kind.prio == 3 then
                hint("RADIO", string.format("%s: I need help here! %s, code %d.", c.unit, c.kind.title, c.kind.prio or 1), 7)
            end
        else
            if free then
                if what == "clear" then
                    hint("RADIO", string.format("%s: Code 4. %s.", c.unit, c.kind.title), 4)
                elseif what == "lost" then
                    hint("RADIO", c.unit .. ": They got away. We needed one more car.", 5)
                end
            end
            remove(c.n)
        end
    end

    local function stop_all()
        for _, c in calls do
            unmark(c)
        end
        table.clear(calls)
        table.clear(news)
        wants, joined, V.want_call = 0, nil, nil
        if running then
            running = false
            tell("off")
        end
    end

    function V.update_board(me: string, dt: number)
        local want = ready and M.callouts_on() -- busy or a wanted car: no new call, the open ones stay
        if want ~= running then
            stop_all()
            if want then
                running = true
                tell("off") -- of a shift before a script reload
                tell("on")
                log("board: on")
            end
        end
        if not running then
            return
        end
        if wants > 0 then
            wants = 0
            if M.callouts_enabled() then
                new_call(me)
            end
        end
        local list = news
        news = {}
        for _, text in list do
            local n, what = string.match(text, "(%d+) (%a+)")
            local c = by_n(tonumber(n))
            if c ~= nil then
                happens(c, what :: string)
            end
        end
        for i = #calls, 1, -1 do
            local c = calls[i]
            if V.place_dist(me, c.place) > C.BOARD_FAR_M and (V.respond == nil or V.respond.call ~= c.n) then
                V.board_drop(c.n)
            end
        end
        local n = V.want_call
        if n ~= nil then
            V.want_call = nil
            local c = by_n(n)
            if n == 0 and V.offer ~= nil and V.offer_call == nil then
                V.accept_offer(me)
            elseif c == nil then
                hint("DISPATCH", "That call is already taken care of.", 4)
            elseif V.busy(false, "respond") == nil or V.busy(false, "respond") == "offer" then
                V.drop_offer()
                V.begin_respond(me, c.kind, c.place, c.n)
            end
        end
        if joined ~= nil then
            joined.t += dt
            local s = M.stop()
            if joined.t > C.BOARD_JOIN_S then
                joined = nil
            elseif s ~= nil and not s.foot and s.stage == "pursuit" and V.unit_refusal ~= nil and V.unit_refusal("chase") == nil then
                joined = nil
                V.request_backup(me, "chase")
            end
        end
    end

    V.system({ name = "board", order = 255, tick = V.update_board, off = function(_reason: string)
        stop_all()
    end })
end

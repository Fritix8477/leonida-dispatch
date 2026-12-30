-- Leonida Dispatch: the kit for calls with people at a place (robberies, shoot-outs, quarrels, ..). A call is data
-- (leonida_dispatch/rue/incidents); this part builds it with the stage kit, lets one of its turns happen, watches what
-- becomes of everybody and ends it. Talking to the people is leonida_dispatch/rue/people, and whoever is held, runs or
-- attacks is a normal stop from then on, also several at once (V.mates).
--
-- kind.incident = {
--   goal     what the officer should do (HUD)
--   road     true = built along the road (cars), else on the walkway at the place
--   front    true = lined up on the front of the building, `along` runs up to it (12 = 2.5 m before the wall); without a wall as `road`
--   cars     { { role, model ("civil" | "police" | hash), along, side, turn } }: metres, 12 along = the middle
--   cast     { { role, n = { min, max }, who, at = { along, side }, chance, side, arms, nerves, on_player, shows, pose, kind, bad,
--              to, hidden, spread, keep_alive, reach, ask, lines, topics, yield_at, snap, suspect, lies, clue } }
--            who: a list in PEOPLE; side + arms: takes part in "fight" (0 = police); bad: the call lasts until they are dealt
--            with; shows: a weapon in the hand from the start; keep_alive: the call fails if they die; reach: can be talked to
--            from this far (m); yield_at: gives in at this much trust, at the same below zero `snap` happens
--            to: a role they go over to and stay with until it turns (pose = what they do there)
--            hidden: no marker, has to be found; spread: up to this many metres off its place
--            topics (up to 6): { { label, says, p, good, bad, trust, act } }: p = chance of good (default 1)
--            suspect: one of these is the culprit (role "culprit" in actions), nobody knows who; they tell `lies` / `lie`
--            instead of `lines` / `says`. says = "@clue" gives the culprit's `clue`. act = "judge": taken in for it, "clear": let go
--            no: what they say when p went wrong; nerve: patience won or lost
--            aims: a role they keep their gun on (side 0 from where they stand, the others from close by)
--   turns    { { w, near | after | talk | tense, text, act } }: one is picked by w; near = metres to the closest person, after =
--            seconds there, talk = true when the first talk is over, begin = true: already going on when the officer comes near,
--            tense = true when the patience is used up.
--            Bad ones left some time later: another turn follows, at most two (user 2026-12-25: calls were dead after one)
--   begin    actions as soon as everybody is awake (a fight that is already going on)
--   tension  { role, s }: their patience is gone after s seconds, sooner when the officer is too close; talking wins time
--   getaway  { act, left, after, chance, text }: in a fight, when only `left` of them stand or after so many seconds
--   saved    the goal (HUD) once nobody with keep_alive is left there
--   win      what is said at the good end; empty = the same if the bad ones (`chance`) were never there
--   evidence what to do at the first car of the scene once everybody is dealt with ("Secure the drugs ..")
--   innocent chance that none of the suspects did it
-- }
-- Now and then one or two officers (role "unit") are there first, unless the call has officers of its own.
-- Actions ("verb" or "verb:arg", arg = a role or "self"): see ACT below.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, is_dead = M.log, M.hint, M.call, M.valid, M.is_dead
    local pos, pick, rand, dist_between, vehicle_of = M.pos, M.pick, M.rand, M.dist_between, M.vehicle_of
    local POOL = require("leonida_dispatch/suspects/pool")

    C.INC_BUILD_M = 300 -- built while the officer is still on the way (update_respond asks for the ground there)
    C.INC_BUILD_S, C.INC_BUILD_MAX_M = 3.5, 420 -- earlier by what they drive in this time: half a scene stood there on arrival
    C.INC_THERE_M = 90 -- near enough to see it: from here on things happen
    C.INC_NEAR_M = 45
    C.INC_KERB_M, C.INC_KERB_MAX_M = 7, 11 -- off the middle of the road, towards the place
    C.INC_WAKE_M = 120 -- the scene is alive before the officer can see it, once the ground under them is loaded,
    C.INC_SURE_M = 70 -- and this close in any case
    C.INC_FAR_M = 260
    C.INC_LIFE_S = 900
    C.INC_EVIDENCE_M = 4
    C.INC_FALSE_S = 50 -- a false alarm: the officer had a look around
    C.INC_PLACE_M = 120 -- a call "right here" (test menu) takes a fitting place this close
    C.LIVE_MIN_M, C.LIVE_MAX_M = 65, 145 -- a scene you come across: built this far away,
    C.LIVE_WAKE_M = 50 -- they get going; it is yours only once you deal with somebody,
    C.LIVE_FAR_M = 130 -- and over without a word when you drive on
    C.LIVE_WAIT_S = 120
    C.INC_BRAWL_S = 5 -- a fight order lasts 6 s, then it is given again
    C.INC_UNIT_FIRST = 0.35 -- chance that another unit got there first
    C.GETAWAY_S, C.GETAWAY_AGAIN_S, C.GETAWAY_WAIT_S = 18, 4, 5 -- to the car at most; the order again; the driver waits
    C.FIGHT_STUCK_S = 90 -- nobody hit for so long: the rest gives up or runs, a fight always ends
    C.TENSE_M, C.TENSE_NEAR = 7, 12 -- closer than this costs so much more patience (of 100) a second
    C.TENSE_AGAIN = 40 -- patience left after something happened
    C.INC_EMPTY_S = 25 -- there, everything built and nobody showed up

    -- models from the Library (menu spawner lists), as hex digits
    local GANGS = {
        { "B71CA950F8EADFE5", "99AAB817C549B47E", "A7612A347C55134D", "E3A74C7B8720055E", "7905F33CCFC2E4E3" }, -- Polilla Negra
        { "C6781EFA67D2DAE7", "9BF5447492AEEFE2", "259B29E87849AFEE" }, -- Kingfishers
        { "738D7DEA1347CCC9", "704825B738D59AD6", "6EE1534010E24B98", "3A9068264B217056" }, -- M7 Mara
        { "BC50B64D025B33B9", "B878414F80DF5B42", "AC15C475079DB8C2" }, -- San 4 San
        { "3A978560BD62CDE3", "47A40FB31D871395", "AD1E45F84BBCB6C0" }, -- Guardia
    }
    local PEOPLE: { [string]: { string } } = {
        clerk = { "A6FCB79C76D2293D", "CF4C4762DD48829D", "E634C959A2AA58D7", "CD5B239E95B81ACA" },
        guard = { "15F5FCD02A72293B", "416BE529F9324D33" },
        trucker = { "719B973E3C6E8792" },
        homeless = { "E020EF3A1A48776F", "C4C9A0A2D621AD8F", "BC297A62B8001BAC", "7A9F50487FF0AF05" },
        prisoner = { "90FA3D768D81E7A5" },
        party = { "32F1634AE46FB05C", "64F175AFDB0E25AD", "005EECF9D1881384", "B54CFC21ABEA6939" },
        elder = { "12DCF71CCF066620" },
        swat = { "F3DE794C9BFD8990", "E30935864A8FDB5A" },
    }

    local GETAWAY = V.add_kind({ id = "inc_getaway", title = "Getaway car", flee = 1, warrant = 1, arrest_chance = 1,
        crime = "theft", contraband = 0 })

    local INC = nil :: any
    V.incident = nil :: any
    local over: { { string } } = {} -- { hex, "hands" | "run" } from the fight
    vise.events.on("lp.rs.fight.over", function(text: any)
        local h, how = string.match(tostring(text), "(%x+) (%a+)")
        if h ~= nil and INC ~= nil then
            table.insert(over, { h, how :: string })
        end
    end)

    local function model_of(e: any, who: string): string
        local gang = string.match(who, "^gang(%d)$")
        if gang ~= nil then
            return "0x" .. pick(e.gangs[tonumber(gang)])
        elseif who == "police" then
            return (V.cop_model(e.stage.x, e.stage.y))
        elseif who == "man" then
            return "0x" .. pick(POOL.peds_m)
        elseif who == "woman" then
            return "0x" .. pick(POOL.peds_f)
        elseif who == "anyone" then
            return "0x" .. pick(if rand() < 0.5 then POOL.peds_m else POOL.peds_f)
        end
        return "0x" .. pick(PEOPLE[who])
    end

    -- ---------------------------------------------------------------------
    -- The people of the call. a = { h, def, role, state, trust, used }
    -- state: "there" | "stop" (a stop of its own now) | "arrested" | "gone" | "dead"
    -- ---------------------------------------------------------------------
    function V.incident_actor(h: string): any
        local a = if INC ~= nil then INC.actor_of[h] else nil
        return if a ~= nil and a.state == "there" then a else nil
    end
    function V.incident_reach(h: string): number?
        local a = V.incident_actor(h)
        return if a ~= nil and INC.there and not INC.stage.engaged then a.def.reach else nil
    end

    function V.incident_armed(h: string): boolean
        local a = V.incident_actor(h)
        return a ~= nil and (a.def.arms ~= nil or a.def.shows ~= nil)
    end

    -- lying there, out cold: nobody for small talk
    C.POSE_OUT = 0x25ABA0AF
    function V.incident_down(h: string): boolean
        local a = V.incident_actor(h)
        return a ~= nil and a.def.pose == C.POSE_OUT
    end

    -- an officer of the scene with something to say: the street talk, not the officer menu
    function V.scene_cop(h: string): boolean
        local a = V.incident_actor(h)
        return a ~= nil and a.def.side == 0 and a.def.topics ~= nil
    end

    local function each(e: any, role: string, f: (any) -> ())
        for _, a in e.actors do
            if (a.role == role or role == "culprit" and a.guilty) and a.state == "there" and valid(a.h) and not is_dead(a.h) then
                f(a)
            end
        end
    end
    -- in a fight everybody left has a red marker of their own
    local function mark(e: any)
        for _, a in e.actors do
            local on = e.stage.engaged and a.state == "there" and a.bad and valid(a.h) and not is_dead(a.h)
            if on and a.blip == nil then
                a.blip = M.follow_blip(a.h, C.COLOR_RED, "suspect_foot") or -1
            elseif not on and a.blip ~= nil then
                M.remove_blip(a.blip)
                a.blip = nil
            end
        end
        if e.stage.engaged and e.blip ~= nil and not e.securing then
            M.remove_blip(e.blip)
            e.blip = nil
        end
    end
    local function unmark(e: any)
        for _, a in e.actors do
            if a.blip ~= nil then
                M.remove_blip(a.blip)
                a.blip = nil
            end
        end
    end
    local function leaves(e: any, a: any)
        a.state = "gone"
        V.stage_drop(e.stage, a.h)
        V.person_walks_off(a.h)
    end

    -- a unit that was closer and is there first
    local UNIT = { role = "unit", who = "police", at = { 4, 0 }, side = 0, arms = { "pistol", "shotgun" }, topics = {
        { label = "What's the situation?", says = { "We just got here. I'm glad you came.", "It looked smaller on the radio." } },
        { label = "I'll take it from here.", says = "All yours. Thanks!", good = { "away:unit" } },
    } }

    local function build(me: string, kind: any, place: any?): any
        local x, y, z = nil :: number?, nil :: number?, nil :: number?
        local given = place ~= nil
        place = place or V.near_place(me, kind.places, 0, C.INC_PLACE_M)
        if place ~= nil then
            x, y, z = V.street_spot(me, place)
        end
        if x == nil and not given then
            x, y, z = V.unit_spot(me)
        end
        if x == nil or y == nil or z == nil then
            return nil
        end
        local def = kind.incident
        local g = 1 + math.floor(rand() * #GANGS) % #GANGS
        -- in front of the building, along its wall, everybody without a gun with their back to it
        local wall = if not def.front and (def.road or def.cars ~= nil) then nil else V.wall_near(x, y, z)
        if def.front and wall == nil and place ~= nil and V.place_dist(me, place) > C.INC_WAKE_M then
            return nil -- the building may not be loaded yet, asked again in a second
        end
        if wall ~= nil then
            x, y = wall.x - wall.dx * 2.5, wall.y - wall.dy * 2.5
        end
        local st = V.stage_new(me, "incident " .. kind.id, x, y, z, not def.road or wall ~= nil)
        if def.road and wall == nil and place ~= nil and (st.x - x) ^ 2 + (st.y - y) ^ 2 > 0.01 then -- on the middle of a road
            local side = -st.fy * (place.x - st.x) + st.fx * (place.y - st.y)
            local off = math.clamp(math.abs(side), C.INC_KERB_M, C.INC_KERB_MAX_M) * (if side < 0 then -1 else 1)
            st.x, st.y = st.x - st.fy * off, st.y + st.fx * off
        end
        local to_street = math.pi
        if wall ~= nil and def.front then
            st.fx, st.fy = wall.dx, wall.dy
        elseif wall ~= nil then
            local s = if -wall.dy * st.fx + wall.dx * st.fy < 0 then -1 else 1
            st.fx, st.fy = -wall.dy * s, wall.dx * s
            to_street = math.atan2(wall.dx, -wall.dy) - math.atan2(-st.fx, st.fy)
        end
        log(string.format("incident: %s at %s, %s", kind.id, if place ~= nil then place.name or "?" else "the road",
            if wall ~= nil then string.format("wall %.0f m away", wall.d) else "no wall used"))
        local e: any = { kind = kind, def = def, place = place, stage = st, t = 0.0, there_t = 0.0, idle = 0.0, there = false,
            actors = {}, actor_of = {}, runs = 0, gangs = { GANGS[g], GANGS[g % #GANGS + 1] } }
        for _, c in def.cars or {} do
            local model = if c.model == "police" then V.cop_car(st.x, st.y) elseif c.model == "civil" then V.stage_civil_car()
                else "0x" .. c.model
            V.stage_add(st, "car", c.role, model, c.along, c.side, c.turn or 0,
                { police = c.model == "police", parked = c.model == "civil" })
        end
        local suspects, own_cops = {}, false
        for _, d in def.cast do
            if d.suspect then
                table.insert(suspects, d)
            end
            e.has_bad = e.has_bad or d.bad
            own_cops = own_cops or d.side == 0
        end
        if #suspects > 0 and rand() >= (def.innocent or 0) then
            e.culprit = pick(suspects)
        end
        local cast = table.clone(def.cast)
        local cops = if V.respond ~= nil and (kind.prio or 1) >= 2 and rand() < C.INC_UNIT_FIRST then 1 + math.floor(rand() * 2) else nil
        if cops ~= nil and not own_cops then
            table.insert(cast, UNIT)
            if def.road and def.evidence == nil then -- the evidence is in the first car
                V.stage_add(st, "car", "cruiser", V.cop_car(st.x, st.y), -5, 2, 0, { police = true })
            end
        end
        for _, d in cast do
            local n = if d == UNIT then cops :: number elseif d.n ~= nil then d.n[1] + math.floor(rand() * (d.n[2] - d.n[1] + 1)) else 1
            if rand() >= (d.chance or 1) then
                n = 0
            end
            for i = 1, n do
                local off = 1 + (d.spread or 0) * 2
                local gun = if d.arms ~= nil then { pick(d.arms) } else nil -- the one they show is the one they fire
                V.stage_add(st, "ped", d.role, model_of(e, d.who), d.at[1] + (rand() - 0.5) * off,
                    d.at[2] + (i - (n + 1) / 2) * 2.4 + (rand() - 0.5) * (off - 1),
                    if d.side == 0 then 0 elseif d.arms == nil then to_street else math.pi, { side = d.side, weapons = gun,
                        nerves = d.nerves ~= false and d.side ~= 0, on_player = d.on_player == true and i % 2 == 1,
                        on_made = function(h: string)
                            local a = { h = h, def = d, role = d.role, gun = if gun ~= nil then gun[1] else d.shows, state = "there", trust = 0, used = {}, guilty = d == e.culprit,
                                bad = d.bad == true or d == e.culprit }
                            table.insert(e.actors, a)
                            e.actor_of[h] = a
                        end })
            end
        end
        -- which way it goes: nobody can know
        if def.turns ~= nil then
            e.turn = V.pick_weighted(def.turns, function(t: any): number
                return t.w or 1
            end)
        end
        return e
    end

    -- what they are held for: an innocent suspect is just a person
    local function kind_of(a: any): any
        return if a.def.suspect and not a.guilty then nil else a.def.kind
    end

    -- what they do until it turns: over to somebody (`to`), their pose, the gun in hand, else some everyday thing
    local function at_work(e: any, a: any)
        local d = a.def
        a.busy_t = 20 + rand() * 25
        if d.aims ~= nil then
            a.busy_t = 6 -- the order ends when they stand
            each(e, d.aims, function(b: any)
                V.aim_at(a.h, b.h, b.h, 1.0, if d.side == 0 then math.max(dist_between(a.h, b.h), 1.5) else 1.5)
            end)
            return
        end
        if d.to ~= nil then
            local best, bd = nil :: string?, math.huge
            for _, b in e.actors do
                if b.role == d.to and b ~= a and b.state == "there" and not b.fled and valid(b.h) and not is_dead(b.h) then
                    local far = dist_between(a.h, b.h)
                    if far < bd then
                        best, bd = b.h, far
                    end
                end
            end
            if best ~= nil and bd > 3.5 then
                call("TASK::CLEAR_PED_TASKS", "h,b->", a.h, true)
                V.walk_to(a.h, best, 2.0)
                a.busy_t = 4
                return
            elseif best == nil and not V.stage_built(e.stage) then
                a.busy_t = 1
            end
        end
        if d.pose ~= nil then
            V.pose(a.h, d.pose, nil)
        elseif d.shows == nil and d.to == nil and not d.hidden then
            V.keep_busy(a.h, d.who, a.role)
        end
    end

    -- the officer is close: off the ice, into their pose, with a record that fits
    local function wake(a: any)
        a.awake = true
        V.stage_free(INC.stage, a.h)
        local fights = INC.stage.engaged and a.def.arms ~= nil -- in the fight already: calmed down again they would only stand there
        if not fights then
            V.keep_driver(a.h, true)
        end
        if a.def.side ~= 0 then
            local p = V.person(a.h, kind_of(a))
            if a.def.lines ~= nil then
                p.story = { ask = a.def.ask or "What happened here?", lines = if a.guilty then a.def.lies or a.def.lines else a.def.lines }
            end
        end
        if a.def.side == 0 and a.def.topics ~= nil then -- an officer you can talk to
            local p = V.person(a.h)
            p.named = true
            p.r.name = "Officer " .. (string.match(p.r.name, "(%S+)$") or "")
        end
        if a.def.shows ~= nil and not fights and V.native_give ~= nil then
            V.native_give(a.h, a.gun, {})
        end
        if INC.stage.engaged then
            return
        end
        at_work(INC, a)
        if a.def.side == nil then
            V.give_bag(a.h)
        end
    end

    -- nothing has happened yet: after a while something else to do, some stroll over to another one first
    local function next_thing(e: any, a: any, dt: number)
        if a.busy_t == nil or a.state ~= "there" or a.fled or e.turned or e.stage.engaged or V.talk_open then
            return
        end
        a.busy_t -= dt
        if a.busy_t > 0 then
            return
        end
        if not a.strolls and a.def.side == nil and a.def.pose == nil and a.def.to == nil and not a.def.hidden and not a.def.keep_alive and rand() < 0.35 then
            for _, b in e.actors do
                if b ~= a and b.state == "there" and not b.bad and not b.def.hidden and dist_between(a.h, b.h) < 15 then
                    call("TASK::CLEAR_PED_TASKS", "h,b->", a.h, true)
                    V.walk_to(a.h, b.h, 2.0)
                    a.strolls, a.busy_t = true, 7
                    return
                end
            end
        end
        a.strolls = false
        at_work(e, a)
    end

    -- ---------------------------------------------------------------------
    -- The end
    -- ---------------------------------------------------------------------
    local function finish(me: string?, e: any, result: string, why: string)
        if INC ~= e then
            return
        end
        INC, V.incident, over = nil, nil, {}
        unmark(e)
        log(string.format("incident: %s over: %s (%s), %d people, %.0f fps", e.kind.id, result, why, #e.actors,
            (e.frames or 0) / math.max(e.t, 0.001)))
        if e.blip ~= nil then
            M.remove_blip(e.blip)
        end
        if not e.there then
            V.stage_clear(me, e.stage)
            return
        end
        if V.scene_over ~= nil then
            V.scene_over(e.stage.x, e.stage.y, result)
        end
        V.stage_release(me, e.stage)
        for _, a in e.actors do
            if a.state == "there" then
                V.person_walks_off(a.h)
            end
        end
        local prio = e.kind.prio or 1
        local xp = C.XP["incident_" .. prio]
        if result == "good" then
            M.add_xp(xp, e.kind.title)
            V.change_rep(prio, "handled a call well")
            V.change_rep(1, "handled a call well", "citizens")
            if prio >= 3 then
                V.change_rep(2, "handled a call well", "street")
            end
            hint("CODE 4", e.def.win or "The scene is under control.", 7)
        elseif result == "ok" then
            M.add_xp(math.floor(xp / 2), e.kind.title)
            hint("CODE 4", if why == "false alarm" then e.def.empty or "The call is closed." else "The call is closed.", 5)
        elseif result == "bad" then
            V.change_rep(-2, "a call went wrong")
            V.change_rep(-1, "a call went wrong", "citizens")
            hint("DISPATCH", why, 6)
        end
        V.next_call_in()
    end

    -- ---------------------------------------------------------------------
    -- What can happen
    -- ---------------------------------------------------------------------
    -- a role (or one person of it) becomes suspects of their own: "run" | "fists" | "gun" | "hold"
    local function turn_one(how: string): (string, any, string, any) -> ()
        return function(me: string, e: any, role: string, one: any)
            local function go(a: any)
                if how == "hold" then
                    V.hold_person(a.h, me, kind_of(a))
                else
                    V.turn_on(a.h, me, how, kind_of(a))
                end
                if how == "run" then -- the unit goes after them
                    each(e, "unit", function(u: any)
                        call("TASK::CLEAR_PED_TASKS", "h,b->", u.h, true)
                        V.walk_to(u.h, a.h, 1.5, true)
                    end)
                end
            end
            if role == "self" then
                go(one)
            else
                each(e, role, go)
            end
        end
    end
    local ACT: { [string]: (string, any, string, any) -> () } = {
        run = turn_one("run"),
        fists = turn_one("fists"),
        gun = turn_one("gun"),
        hold = turn_one("hold"),
        -- everybody with a side and arms shoots, the others get away from here
        fight = function(me: string, e: any)
            V.close_talk()
            for _, a in e.actors do
                if a.state == "there" then
                    if a.def.arms ~= nil then
                        call("TASK::CLEAR_PED_TASKS", "h,b->", a.h, true)
                    elseif not a.bad then
                        a.fled = true
                        call("TASK::CLEAR_PED_TASKS", "h,b->", a.h, true)
                        V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", a.h, false) -- blocked they only stroll off
                        V.ai("footflee", "TASK::TASK_FLEE_PED", "h,h,i32,u64->", a.h, me, C.FOOT_FLEE_STYLE, 0)
                    end
                end
            end
            V.stage_engage(me, e.stage)
        end,
        away = function(_me: string, e: any, role: string, one: any)
            if role == "self" then
                leaves(e, one)
            else
                each(e, role, function(a: any)
                    leaves(e, a)
                end)
            end
        end,
        -- "a>b": they go for each other
        brawl = function(_me: string, e: any, roles: string)
            local ra, rb = string.match(roles, "(%w+)>(%w+)")
            e.brawl, e.brawl_t = roles, C.INC_BRAWL_S
            each(e, ra :: string, function(a: any)
                each(e, rb :: string, function(b: any)
                    if a ~= b then
                        a.busy_t, b.busy_t = nil, nil
                        V.hit(a.h, b.h)
                        V.hit(b.h, a.h)
                    end
                end)
            end)
        end,
        apart = function(_me: string, e: any)
            e.brawl = nil
            for _, a in e.actors do
                if a.state == "there" and not a.fled then
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", a.h, false, false)
                end
            end
        end,
        -- "a>b": a runs after b
        pursue = function(_me: string, e: any, roles: string)
            local ra, rb = string.match(roles, "(%w+)>(%w+)")
            each(e, rb :: string, function(b: any)
                each(e, ra :: string, function(a: any)
                    call("TASK::CLEAR_PED_TASKS", "h,b->", a.h, true)
                    V.walk_to(a.h, b.h, 1.5, true)
                end)
            end)
        end,
        -- nothing left to see here, nobody earned anything
        over = function(_me: string, e: any)
            e.solved = "gone"
        end,
        medic = function(me: string, e: any)
            e.medic, e.idle = true, 0.0 -- over when the ambulance is done
            V.request_service(me, "ems")
            e.ems = V.service_unit("ems") -- or the one already on its way
        end,
        -- the one who did it is near by, in a car or on foot: a suspect like in any other call
        chase = function(me: string, e: any, id: string)
            e.runs += 1
            if not V.hunt(me, V.kind_by_id(id), e.place) then
                e.solved = "ok"
            end
        end,
        -- the call goes on at another place
        next = function(me: string, e: any, id: string)
            local kind = V.kind_by_id(id)
            local place = V.pick_call_place(me, kind.places, true) or V.pick_call_place(me, nil, true)
            finish(me, e, "moved", "goes on as " .. id)
            if place ~= nil then
                V.begin_respond(me, kind, place)
            else
                hint("DISPATCH", "We lost the trail. Call closed.", 5)
            end
        end,
        -- one of the suspects is taken in for it / let go
        judge = function(me: string, _e: any, _arg: string, a: any)
            if a.guilty then
                V.hold_person(a.h, me, a.def.kind)
            else
                V.person_says(V.person(a.h), "You've got the wrong person! Check it!")
                V.change_rep(-1, "accused the wrong person", "citizens")
            end
        end,
        clear = function(_me: string, e: any, _arg: string, a: any)
            if a.guilty then
                e.failed = "You let the wanted person go."
            else
                e.solved = "good"
            end
        end,
        solve = function(_me: string, e: any)
            e.solved = "good"
        end,
        close = function(_me: string, e: any)
            e.solved = "ok"
        end,
        fail = function(_me: string, e: any, why: string)
            e.failed = why
        end,
        -- what was going to happen anyway happens now
        turn = function(_me: string, e: any)
            e.turn_now = true
        end,
        -- the officer learned something that helps to talk to them
        trust = function(_me: string, e: any, role: string)
            each(e, role, function(a: any)
                a.trust += 1
            end)
            hint(string.upper(e.kind.title), "That helps. You know how to talk to them now.", 5)
        end,
        calm = function(_me: string, e: any)
            e.nerve = math.min(100, (e.nerve or 100) + 20)
        end,
    }
    -- "a>b": a run to the car b of the scene and drive off, an ordinary pursuit from there. Without the car they run
    ACT.getaway = function(me: string, e: any, roles: string)
        local role, name = string.match(roles, "(%w+)>(%w+)")
        local car, list = e.stage.car_of[name], {}
        each(e, role :: string, function(a: any)
            table.insert(list, a)
        end)
        if #list == 0 or e.away ~= nil then
            return
        end
        local ok, drives = false, false
        if car ~= nil and valid(car) and vehicle_of(me) ~= car and M.driver_of(car) == nil then
            ok, drives = call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", car, false, false)
        end
        if not (ok and drives == true) then
            log("incident: no car to get away in")
            ACT.run(me, e, role :: string, nil)
            return
        end
        V.close_talk()
        table.sort(list, function(a: any, b: any): boolean
            return dist_between(a.h, car) < dist_between(b.h, car)
        end)
        local seats = if #list > 2 and V.rear_doors(car) then 4 else 2
        while #list > seats do
            table.remove(list) -- stays and covers them
        end
        call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 1)
        for i, a in list do
            a.busy_t, a.seat = nil, i - 2
            V.stage_leave(e.stage, a.h)
            V.keep_driver(a.h, true)
            call("TASK::CLEAR_PED_TASKS", "h,b->", a.h, true)
        end
        log(string.format("incident: %d run to the %s", #list, name :: string))
        e.away = { car = car, list = list, t = 0.0, again = 0.0, wait = 0.0 }
    end

    -- the ones on their way to the car, every tick until it drives off
    local function boarding(me: string, e: any, dt: number)
        local g = e.away
        if g == nil then
            return
        end
        for i = #g.list, 1, -1 do
            local a = g.list[i]
            if a.state ~= "there" or not valid(a.h) or is_dead(a.h) then
                table.remove(g.list, i)
            end
        end
        if #g.list == 0 then
            e.away = nil
            return
        end
        g.t += dt
        g.again -= dt
        local order, inside, driver = g.again <= 0, 0, nil :: any
        for _, a in g.list do
            if a.seat == -1 then
                driver = a
            end
        end
        if driver == nil then -- shot on the way: the next one drives
            driver = g.list[1]
            driver.seat, order = -1, true
        end
        for _, a in g.list do
            if valid(g.car) and vehicle_of(a.h) == g.car and (a ~= driver or M.driver_of(g.car) == a.h) then
                inside += 1
            elseif order and valid(g.car) then
                g.again = C.GETAWAY_AGAIN_S
                V.ai("board", "TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", a.h, g.car, 10000, a.seat, 2.0, 1)
            end
        end
        local ready = valid(g.car) and M.driver_of(g.car) == driver.h
        g.wait += if ready then dt else 0
        if not (ready and (inside == #g.list or g.wait > C.GETAWAY_WAIT_S)) then
            if g.t > C.GETAWAY_S or not valid(g.car) then
                log("incident: they do not get into the car, on foot then")
                e.away = nil
                for _, a in g.list do
                    if vehicle_of(a.h) ~= nil then
                        call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", a.h)
                    end
                    ACT.run(me, e, "self", a)
                end
            end
            return
        end
        e.away, e.runs = nil, e.runs + 1
        local cur = M.stop() -- somebody who gave up before: waits like a passenger
        if cur ~= nil then
            V.remove_prompt(cur.prompt)
            cur.prompt, cur.mate = nil, true
            M.set_stop(nil)
        end
        local at = table.find(e.stage.cars, g.car)
        if at ~= nil then
            table.remove(e.stage.cars, at) -- the suspect's now, not cleared up with the scene
        end
        e.stage.own[g.car] = nil
        V.engine_on(g.car)
        call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", g.car, false)
        V.force_type = pick({ "maniac", "gambler" }) -- nobody robs a bank and stops at the first siren
        M.begin_stop(GETAWAY, g.car, driver.h, "locate")
        local s = M.stop()
        local with = {}
        for _, a in g.list do
            if a ~= driver and vehicle_of(a.h) == g.car then
                table.insert(with, a.h)
            end
        end
        V.mates_add(with, s) -- leaves out who is one already
        if cur ~= nil then
            table.insert(V.mates, cur)
        end
        for _, p in V.suspects() do
            if p == s or vehicle_of(p.driver) == g.car then
                p.record.attacked, p.record.armed, p.record.crime_arrest = true, true, true
                p.record.carry = driver.def.kind.carry_item
            end
        end
        for _, a in g.list do
            if vehicle_of(a.h) ~= g.car then
                ACT.run(me, e, "self", a)
            end
        end
        log(string.format("incident: %d drive off", inside))
        M.start_pursuit(s, me)
    end
    local function act(me: string, e: any, list: { string }?, one: any?)
        for _, what in list or {} do
            if INC ~= e then
                return
            end
            local verb, arg = string.match(what, "^(%a+):?(.*)$")
            ACT[verb :: string](me, e, arg :: string, one)
        end
    end

    -- a turn or topic with a typo is found when the calls are loaded, not in the middle of a call
    local function check(kind: any)
        local roles = { self = true }
        for _, d in kind.incident.cast do
            roles[d.role] = true
            roles.culprit = roles.culprit or d.suspect
            assert(d.aims == nil or d.arms ~= nil, kind.id .. ": aims without a weapon")
            assert(#(d.topics or {}) <= 6, kind.id .. ": too many topics")
        end
        local function check_list(list: { string }?)
            for _, what in list or {} do
                local verb, arg = string.match(what, "^(%a+):?(.*)$")
                assert(verb ~= nil and ACT[verb] ~= nil, kind.id .. ": unknown action " .. what)
                if verb == "chase" or verb == "next" then
                    assert(V.kind_by_id(arg).id == arg, kind.id .. ": unknown call " .. what)
                elseif verb ~= "fail" and arg ~= "" then
                    for role in string.gmatch(arg :: string, "%w+") do
                        assert(roles[role], kind.id .. ": nobody is called " .. what)
                    end
                end
            end
        end
        for _, c in kind.incident.cars or {} do
            roles[c.role] = true
        end
        check_list(kind.incident.begin)
        if kind.incident.getaway ~= nil then
            check_list({ kind.incident.getaway.act })
        end
        for _, t in kind.incident.turns or {} do
            check_list(t.act)
        end
        for _, d in kind.incident.cast do
            check_list(d.snap)
            assert(d.to == nil or roles[d.to], kind.id .. ": nobody is called " .. tostring(d.to))
            assert(d.aims == nil or roles[d.aims], kind.id .. ": nobody is called " .. tostring(d.aims))
            for _, t in d.topics or {} do
                check_list(t.good)
                check_list(t.bad)
            end
        end
    end

    -- ---------------------------------------------------------------------
    -- Talking to them: up to six topics of the call in the street talk
    -- ---------------------------------------------------------------------
    local function topic_of(ctx: any, i: number): any
        local a = V.incident_actor(ctx.p.h)
        return if a ~= nil and not a.used[i] and a.def.topics ~= nil then a.def.topics[i] else nil
    end
    local function run_topic(ctx: any, i: number)
        local e, a, t = INC, V.incident_actor(ctx.p.h), topic_of(ctx, i)
        if t == nil then
            return
        end
        a.used[i] = true
        local fine = rand() < (t.p or 1)
        e.nerve = if e.nerve ~= nil then math.clamp(e.nerve + (t.nerve or 0) * (if fine then 1 else -1), 0, 100) else nil
        local says = if not fine and t.no ~= nil then t.no elseif a.guilty and t.lie ~= nil then t.lie elseif t.says == "@clue" then e.culprit.clue else t.says
        if says ~= nil then
            V.person_says(ctx.p, if type(says) == "table" then pick(says) else says)
        end
        if t.act ~= nil then
            act(ctx.me, e, { t.act }, a)
        end
        if t.trust ~= nil then
            -- calm words work better with a good name
            if t.trust < 0 or rand() < 0.55 + V.career.citizens / 250 + 0.08 then
                a.trust += t.trust
                if e.nerve ~= nil and t.trust > 0 then
                    e.nerve = math.min(100, e.nerve + 12)
                end
            end
            if a.trust >= a.def.yield_at then
                hint(string.upper(e.kind.title), "It worked. They give in.", 5)
                act(ctx.me, e, { "hold:self" }, a)
                return
            elseif a.trust <= -a.def.yield_at then
                act(ctx.me, e, a.def.snap, a)
                return
            end
        end
        act(ctx.me, e, if fine then t.good else t.bad, a)
    end
    for i = 1, 6 do
        V.topic("passerby", { name = "scene" .. i, order = 5 + i / 10, again = true, show = function(ctx: any): boolean
            return topic_of(ctx, i) ~= nil
        end,
            label = function(ctx: any): string
                local t = topic_of(ctx, i)
                return if t ~= nil then t.label else ""
            end,
            run = function(ctx: any)
                run_topic(ctx, i)
            end })
    end
    function V.incident_talks(h: string)
        if V.incident_actor(h) ~= nil then
            INC.talked, INC.mine = true, true
        end
    end
    -- somebody of the call who is up to no good and is not here to negotiate: takes orders at gunpoint
    local function takes_orders(a: any): boolean
        return a.state == "there" and a.awake == true and a.bad and a.def.side ~= 0 and a.def.yield_at == nil and not a.fled
            and valid(a.h) and not is_dead(a.h)
    end
    function V.incident_targets(): { string }
        local list = {}
        for _, a in if INC ~= nil and INC.there and not INC.stage.engaged then INC.actors else {} do
            if takes_orders(a) then
                table.insert(list, a.h)
            end
        end
        return list
    end
    -- "Police! Show me your hands!": gives up, runs or fights back. Nobody can know
    C.ORDER_YIELD, C.ORDER_RUN = 0.6, 0.2
    function V.incident_order(h: string, me: string)
        local a = V.incident_actor(h)
        if a == nil or INC.stage.engaged or not takes_orders(a) then
            return
        end
        INC.mine = true
        V.say({ C.COMMANDS[1].clip })
        hint("OFFICIER", C.COMMANDS[1].text, 4)
        local r = rand()
        local how = if r < C.ORDER_YIELD then "hold" elseif r < C.ORDER_YIELD + C.ORDER_RUN then "run"
            elseif a.def.arms ~= nil or a.def.shows ~= nil then "gun" else "fists"
        log("incident: ordered, " .. how)
        if how == "hold" then
            V.hold_person(h, me, kind_of(a))
        else
            V.turn_on(h, me, how, kind_of(a))
        end
    end
    -- released from a stop although there was a reason to arrest them
    function V.incident_let_go(h: string)
        local a = if INC ~= nil then INC.actor_of[h] else nil
        if a ~= nil and a.bad then
            INC.let_go = true
        end
    end
    -- sent away by the officer ("Move along")
    function V.incident_away(h: string)
        local a = V.incident_actor(h)
        if a ~= nil then
            a.state = "gone"
            V.stage_drop(INC.stage, h)
            INC.let_go = INC.let_go or a.bad
        end
    end

    -- ---------------------------------------------------------------------
    -- Every tick
    -- ---------------------------------------------------------------------
    local function follow(me: string, e: any)
        local list = over
        over = {}
        for _, o in list do
            for _, a in e.actors do
                if a.state == "there" and V.hex(a.h) == o[1] then
                    if o[2] == "hands" then
                        hint(string.upper(e.kind.title), "One of them drops the gun and gives up!", 5)
                        V.gave_up[a.h] = M.clock()
                        V.hold_person(a.h, me, kind_of(a))
                    else
                        V.turn_on(a.h, me, "run", kind_of(a))
                    end
                end
            end
        end
        for _, a in e.actors do
            if a.state == "there" then
                if not valid(a.h) then
                    a.state = "gone"
                elseif is_dead(a.h) then
                    a.state = "dead"
                    if a.def.keep_alive then
                        e.failed = e.failed or "An innocent person did not make it."
                    end
                elseif V.is_suspect(a.h) then
                    a.state, e.mine = "stop", true
                    V.stage_drop(e.stage, a.h)
                elseif a.fled and dist_between(me, a.h) > 90 then
                    leaves(e, a)
                end
            elseif a.state == "stop" and not V.is_suspect(a.h) then
                a.state = if valid(a.h) and is_dead(a.h) then "dead" else "gone"
                for _, p in M.prisoners() do
                    if p.ped == a.h then
                        a.state = "arrested"
                    end
                end
            end
        end
    end

    -- to the closest of the bad ones; to anybody if the call has none
    local function closest(me: string, e: any): number
        local best = math.huge
        for _, a in e.actors do
            if a.state == "there" and a.def.side ~= 0 and (a.def.bad or not e.has_bad) then
                best = math.min(best, dist_between(me, a.h))
            end
        end
        return best
    end

    -- it is the officer's call from here on. A scene they only came across waits until they deal with somebody (user 2026-12-25)
    local function join(e: any)
        e.go = true
        V.drop_offer()
        for _, a in e.actors do
            if a.state == "there" and a.def.side ~= 0 and not a.def.hidden then
                e.marked = a.h
                e.blip = M.follow_blip(a.h, C.COLOR_YELLOW, "callout")
                break
            end
        end
        hint(string.upper(e.kind.title), e.def.goal, 7)
        log(string.format("incident: %s, %d people, turn %s", e.kind.id, #e.actors,
            if e.turn ~= nil then tostring(table.find(e.def.turns, e.turn)) else "none"))
    end

    local function turn_due(me: string, e: any): boolean
        local t = e.turn
        if t == nil or e.has_bad and closest(me, e) == math.huge then
            return false -- nobody left to do it
        elseif t.begin then
            return e.awake_t ~= nil and e.awake_t > 1 and V.stage_built(e.stage)
        end
        return (e.turn_now or t.near ~= nil and closest(me, e) < t.near or e.go and t.after ~= nil and e.there_t > t.after
            or t.tense and e.nerve == 0 or t.talk and e.talked and not V.talk_open) == true
    end

    -- over? result, why
    local function verdict(me: string, e: any): (string?, string?)
        local any_bad, bad, shooters, people = false, 0, false, 0
        local open, taken = nil :: boolean?, false -- anybody left who can still settle it? somebody arrested for what they did?
        for _, a in e.actors do
            people += if a.def == UNIT then 0 else 1
            local there = a.state == "there"
            any_bad = any_bad or a.bad
            if a.def.topics ~= nil then
                open = open == true or there or a.state == "stop"
                taken = taken or a.state == "arrested" and a.def.kind ~= nil and (a.guilty or not a.def.suspect)
            end
            bad += if there and a.bad then 1 else 0
            shooters = shooters or there and a.def.arms ~= nil and a.def.side ~= 0
        end
        bad = if e.away ~= nil then math.max(bad, 1) else bad
        local px, py = pos(me)
        local far = px ~= nil and ((px :: number) - e.stage.x) ^ 2 + ((py :: number) - e.stage.y) ^ 2 > (if e.live then C.LIVE_FAR_M else C.INC_FAR_M) ^ 2
        if far and e.runs > 0 then
            far, bad = false, 0 -- a chase led away from here: how it ended counts, not who is left behind
        elseif far and any_bad and bad == 0 then
            far = false
        end
        if e.failed ~= nil and not (e.stage.engaged and shooters) then
            return "bad", e.failed
        elseif e.solved ~= nil then
            return e.solved, "solved"
        elseif people == 0 and e.there_t > C.INC_EMPTY_S then
            return "ok", "nobody there"
        elseif e.has_bad and not any_bad and e.there_t > C.INC_FALSE_S then
            return "ok", "false alarm"
        elseif e.medic and e.idle > 5 and not V.service_active("ems") then
            if e.ems ~= nil and e.ems.phase == "done" then
                return "good", "the ambulance is done"
            end
            return "ok", "no ambulance came"
        elseif far then
            return if e.live then "gone" else "bad", "You left the scene."
        elseif e.t > C.INC_LIFE_S then
            return "ok", "time"
        elseif bad == 0 and (any_bad and e.idle > 2 or e.runs > 0 and e.idle > 5) then
            return if e.let_go or e.runs > 0 and not e.caught then "ok" else "good", "everybody is dealt with"
        elseif open == false and not any_bad and e.runs == 0 and e.idle > 2 then
            return if taken and not e.let_go then "good" else "ok", "nobody left to settle it with"
        end
        return nil, nil
    end

    V.incident_verdict = verdict -- tests/appels-rue

    -- won, but there is something to secure first
    local function evidence_left(me: string, e: any): boolean
        local car = e.stage.cars[1]
        if e.def.evidence == nil or not valid(car) then
            return false
        end
        if not e.securing then
            e.securing = true
            if e.blip ~= nil then
                M.remove_blip(e.blip)
            end
            e.marked, e.blip = car, M.follow_blip(car, C.COLOR_YELLOW, "callout")
            hint(string.upper(e.kind.title), e.def.evidence, 7)
        end
        return vehicle_of(me) ~= nil or dist_between(me, car) > C.INC_EVIDENCE_M
    end

    local function on_ground(h: string): boolean
        local x, y, z = pos(h)
        return x ~= nil and V.ground_z(x, y :: number, z :: number) ~= nil
    end

    -- what goes on there with or without the officer
    local function carry_on(me: string, e: any, dt: number)
        for _, a in e.actors do
            if a.fled then
                if a.state == "there" and valid(a.h) then -- the flee order alone is a walk
                    V.ai("footblend", "TASK::SET_PED_DESIRED_MOVE_BLEND_RATIO", "h,f32->", a.h, C.FOOT_BLEND)
                end
            elseif a.awake then
                next_thing(e, a, dt)
            elseif a.state == "there" then
                local d = dist_between(me, a.h)
                if d < C.INC_SURE_M or d < C.INC_WAKE_M and on_ground(a.h) then
                    wake(a)
                    e.awake_t = e.awake_t or 0.0
                end
            end
        end
        if e.awake_t ~= nil then
            e.awake_t += dt
            if e.def.begin ~= nil and not e.begun and e.awake_t > 1 and V.stage_built(e.stage) then
                e.begun = true
                act(me, e, e.def.begin)
            end
        end
        if e.brawl ~= nil and not e.stage.engaged then
            e.brawl_t -= dt
            if e.brawl_t <= 0 then
                ACT.brawl(me, e, e.brawl, nil)
            end
        end
    end

    -- something found no room, and now nobody is there, or none of those it is all about
    local function came_out_empty(e: any): boolean
        if not e.stage.missed or not V.stage_built(e.stage) then
            return false
        end
        for _, a in e.actors do
            if a.bad or not e.has_bad then
                return false
            end
        end
        return true
    end

    -- nobody found room: again when the officer is closer, at last on a road near them
    local function build_again(me: string, e: any)
        if not e.go then
            finish(me, e, "gone", "nobody found room, again in a moment")
            if V.respond ~= nil then
                V.respond.try_t = 2
            end
            return
        end
        local tries = (e.tries or 0) + 1
        log("incident: nobody found room, try " .. tries)
        unmark(e)
        V.stage_clear(me, e.stage)
        INC = if tries == 1 then build(me, e.kind, e.place) else nil
        INC = INC or build(me, e.kind, nil)
        V.incident = INC
        if INC ~= nil then
            INC.go, INC.tries = true, tries
        else
            hint("CODE 4", "The scene is already clear. Call closed.", 5)
        end
    end

    local function take_turn(me: string, e: any)
        local t = e.turn
        e.turn, e.turned, e.last, e.again_t = nil, true, t, 12 + rand() * 15
        log("incident: it turns: " .. table.concat(t.act, ", "))
        e.nerve = if e.nerve ~= nil then math.max(e.nerve, C.TENSE_AGAIN) else nil
        if t.text ~= nil and e.go then -- a scene nobody dealt with yet stays quiet
            hint(string.upper(e.kind.title), t.text, 6)
        end
        act(me, e, t.act)
    end

    -- it goes on: what else the ones that are left could do
    local AGAIN = { run = true, fists = true, gun = true, fight = true, hold = true, brawl = true, apart = true, getaway = true }
    local function turn_again(me: string, e: any, dt: number)
        if e.turn ~= nil or not e.turned or e.stage.engaged or e.away ~= nil or (e.more or 0) >= 2 or closest(me, e) == math.huge then
            return
        end
        e.again_t -= dt
        if e.again_t > 0 then
            return
        end
        e.again_t, e.more = 12 + rand() * 15, (e.more or 0) + 1
        local list = {}
        for _, t in e.def.turns or {} do
            local fits = t ~= e.last and not t.begin and #t.act > 0
            for _, what in t.act do
                fits = fits and AGAIN[string.match(what, "^%a+") :: string] == true
            end
            if fits then
                table.insert(list, t)
            end
        end
        if e.has_bad and #list > 0 then
            e.turn = V.pick_weighted(list, function(t: any): number
                return t.w or 1
            end)
        end
    end

    -- ---------------------------------------------------------------------
    -- Small things in between, so nobody just stands there. fits(me, e, a) = can this one do it, run = does it
    -- ---------------------------------------------------------------------
    local function plain(a: any): boolean -- on their feet, unarmed, not hiding
        return a.awake and a.state == "there" and a.def.side == nil and a.def.shows == nil and not a.def.hidden and not a.fled
            and a.def.pose ~= C.POSE_OUT and valid(a.h) and not is_dead(a.h)
    end
    local function other(e: any, a: any): any
        for _, b in e.actors do
            if b ~= a and plain(b) and not b.def.keep_alive and dist_between(a.h, b.h) < 12 then
                return b
            end
        end
        return nil
    end
    local BEATS: { any } = {
        { name = "wave", w = 5, once = true, says = { "Officer! Over here!", "Finally! Quick, come here!", "Hurry up, please!" },
            fits = function(me: string, _e: any, a: any): boolean
                local d = dist_between(me, a.h)
                return plain(a) and not a.bad and not a.def.suspect and d > 7 and d < 50
            end,
            run = function(me: string, _e: any, a: any)
                call("TASK::CLEAR_PED_TASKS", "h,b->", a.h, true)
                V.walk_to(a.h, me, 2.5, true)
                a.busy_t = 14
            end },
        { name = "argue", w = 3, says = { "This is all your fault!", "Don't you touch me!", "Say that again!" },
            fits = function(_me: string, e: any, a: any): boolean
                return plain(a) and not a.def.keep_alive and e.brawl == nil and other(e, a) ~= nil
            end,
            run = function(_me: string, e: any, a: any)
                local b = other(e, a)
                if a.def.kind ~= nil and b.def.kind ~= nil and rand() < 0.35 then
                    V.hit(a.h, b.h)
                else
                    call("TASK::CLEAR_PED_TASKS", "h,b->", a.h, true)
                    V.walk_to(a.h, b.h, 1.3)
                end
                a.busy_t = 10
            end },
        { name = "threat", w = 4, says = { "Stay back! I mean it!", "Not one step closer!", "I'm not going to jail!" },
            fits = function(me: string, _e: any, a: any): boolean
                return a.awake and a.state == "there" and a.bad and a.def.shows ~= nil and valid(a.h) and dist_between(me, a.h) < 45
            end,
            run = function() end },
        { name = "slip", w = 1, once = true, after = 30, text = "One of them tries to slip away!",
            fits = function(me: string, _e: any, a: any): boolean
                return plain(a) and (a.bad or a.guilty) == true and a.def.kind ~= nil and dist_between(me, a.h) > 7
            end,
            run = function(me: string, _e: any, a: any)
                V.turn_on(a.h, me, "run", kind_of(a))
            end },
    }
    local function beat(me: string, e: any, dt: number)
        e.beat_t = (e.beat_t or 3) - dt
        if e.beat_t > 0 or e.stage.engaged or e.away ~= nil or V.talk_open or not e.go then
            return
        end
        e.beat_t, e.beats = 7 + rand() * 8, e.beats or {}
        local list: { any } = {}
        for _, b in BEATS do
            if not (b.once and e.beats[b.name]) and e.there_t >= (b.after or 0) then
                local who = {}
                for _, a in e.actors do
                    if b.fits(me, e, a) then
                        table.insert(who, a)
                    end
                end
                if #who > 0 then
                    table.insert(list, { b = b, w = b.w, a = pick(who) })
                end
            end
        end
        if #list == 0 then
            return
        end
        local c = V.pick_weighted(list, function(x: any): number
            return x.w
        end)
        if c == nil then
            return
        end
        e.beats[c.b.name] = true
        log("incident: meanwhile: " .. c.b.name)
        if c.b.says ~= nil then
            V.person_says(V.person(c.a.h), pick(c.b.says))
        else
            hint(string.upper(e.kind.title), c.b.text, 5)
        end
        c.b.run(me, e, c.a)
    end

    -- they wait for a car, for money, for nothing: the patience of one of them. Stands still while the officer talks
    local function tension(me: string, e: any, dt: number)
        local t, one = e.def.tension, nil :: any
        if t == nil or e.stage.engaged or e.away ~= nil or V.talk_open then
            return
        end
        each(e, t.role, function(a: any)
            one = a
        end)
        if one == nil then
            e.nerve = nil
            return
        end
        local was = e.nerve or 100
        local now = math.max(0, was - dt * (100 / t.s + (if dist_between(me, one.h) < C.TENSE_M then C.TENSE_NEAR else 0)))
        e.nerve = now
        if was > 50 and now <= 50 then
            hint(string.upper(e.kind.title), "They are getting nervous. Keep talking!", 5)
        elseif was > 20 and now <= 20 then
            V.person_says(V.person(one.h), "I'm done waiting!")
        end
    end

    -- a fight never just goes on and on: some get away in a car, or the last ones have enough
    local function fight_on(me: string, e: any, dt: number)
        local n = 0
        for _, a in e.actors do
            n += if a.state == "there" and a.bad then 1 else 0
        end
        if n ~= e.standing then
            e.standing, e.still_t = n, 0.0
        end
        if not e.stage.engaged or n == 0 or e.away ~= nil then
            return
        end
        e.fight_t, e.still_t = (e.fight_t or 0.0) + dt, e.still_t + dt
        local g = e.def.getaway
        if g ~= nil and not e.got and (n <= g.left and e.fight_t > 8 or e.fight_t > g.after) then
            e.got = true
            if rand() < g.chance then
                log("incident: the rest wants to get away")
                hint(string.upper(e.kind.title), g.text, 6)
                act(me, e, { g.act })
                return
            end
        end
        if e.still_t > C.FIGHT_STUCK_S then
            e.still_t = 0.0
            log("incident: nothing happens any more, " .. n .. " have enough")
            hint(string.upper(e.kind.title), "The last ones have had enough.", 5)
            for _, a in e.actors do
                if a.state == "there" and a.bad and valid(a.h) and not is_dead(a.h) then
                    ACT[if rand() < 0.5 then "hold" else "run"](me, e, "self", a)
                end
            end
        end
    end

    local function update(me: string, e: any, dt: number)
        e.t += dt
        e.frames = (e.frames or 0) + 1
        V.stage_tick(me, e.stage, dt)
        if not e.live and not e.there and (e.tries or 0) < 2 and came_out_empty(e) then
            build_again(me, e)
            return
        end
        follow(me, e)
        carry_on(me, e, dt)
        if not e.seen_built and V.stage_built(e.stage) then -- does it pop up in front of the officer?
            e.seen_built = true
            log(string.format("incident: built, the officer is %.0f m away", V.place_dist(me, e.stage)))
        end
        if not e.there and not e.live and e.turn ~= nil and e.turn.begin and turn_due(me, e) then
            take_turn(me, e)
        end
        if not e.there then
            if e.live then
                local d = V.place_dist(me, e.stage)
                if V.respond ~= nil or V.busy(false, "offer") ~= nil or d > C.LIVE_MAX_M + 55 or e.t > C.LIVE_WAIT_S then
                    finish(me, e, "gone", "the officer does not come by")
                elseif d < C.LIVE_WAKE_M and #e.actors > 0 and V.stage_built(e.stage) then
                    e.there = true
                end
            elseif not e.go then
                if V.respond == nil or V.respond.kind ~= e.kind then
                    finish(me, e, "gone", "the officer does not come")
                end
            elseif V.stage_built(e.stage) or e.t > 12 and V.place_dist(me, e.stage) < C.INC_NEAR_M then
                e.there = true
                join(e)
            end
            return
        end
        if not e.go then
            if e.mine or e.stage.engaged or turn_due(me, e) then
                join(e)
            elseif V.respond ~= nil then
                finish(me, e, "gone", "the officer took another call")
                return
            end
        end
        e.there_t += dt
        boarding(me, e, dt)
        if e.go then
            mark(e)
            tension(me, e, dt)
            fight_on(me, e, dt)
        end
        if e.blip ~= nil and valid(e.marked) then
            M.move_blip(e.blip, e.marked)
        end
        if turn_due(me, e) then
            take_turn(me, e)
            if INC ~= e then
                return
            end
        end
        local s = M.stop()
        if e.runs > 0 and s ~= e.chased then -- how the chase ended
            local c = e.chased
            e.caught = e.caught or c ~= nil and (c.taken or valid(c.driver) and is_dead(c.driver)) == true
            e.chased = s
        end
        if s ~= nil or #V.mates > 0 or V.job_on("search") then
            e.idle = 0.0 -- somebody is being dealt with
            return
        end
        e.idle += dt
        turn_again(me, e, dt)
        beat(me, e, dt)
        local result, why = verdict(me, e)
        if result ~= nil and not e.go then
            result = "gone" -- it ended without the officer
        end
        if result ~= nil and not (result == "good" and evidence_left(me, e)) then
            finish(me, e, result, why :: string)
        end
    end

    local function build_far(me: string): number
        local car = vehicle_of(me)
        return if car == nil then C.INC_BUILD_M else math.min(C.INC_BUILD_MAX_M, C.INC_BUILD_M + M.speed(car) * C.INC_BUILD_S)
    end
    function V.update_incident(me: string, dt: number)
        local r = V.respond
        if INC == nil and r ~= nil and r.kind.incident ~= nil and V.place_dist(me, r.place) <= build_far(me) then
            r.try_t = (r.try_t or 0) - dt
            if r.try_t <= 0 then
                r.try_t = 0.5 -- the ground may not be loaded yet
                INC = build(me, r.kind, r.place)
                V.incident = INC
            end
        end
        if INC ~= nil then
            update(me, INC, dt)
        end
    end

    -- a scene that is there without a call, a bit away: joined by dealing with somebody there, forgotten by driving on
    function V.come_across(me: string, kind: any): boolean
        if INC ~= nil or not V.call_allowed_on_duty(kind) then
            return false
        end
        local place = V.near_place(me, kind.places, C.LIVE_MIN_M, C.LIVE_MAX_M)
        INC = if place ~= nil then build(me, kind, place) else nil
        V.incident = INC
        if INC == nil then
            return false
        end
        INC.live = true
        return true
    end

    -- what the officer should do right now
    local function goal_now(e: any): string
        if e.securing then
            return e.def.evidence
        elseif e.away ~= nil then
            return "They are getting into a car. Stop them!"
        elseif e.stage.engaged and (e.standing or 0) > 0 then
            return "Take cover and stop the shooters."
        elseif e.def.saved ~= nil and V.stage_built(e.stage) then
            for _, a in e.actors do
                if a.def.keep_alive and a.state == "there" and not a.fled then
                    return e.def.goal
                end
            end
            return e.def.saved
        end
        return e.def.goal
    end

    V.call_type({ name = "incident", order = 150, arrive_m = C.INC_THERE_M, match = function(kind: any): boolean
        return kind.incident ~= nil
    end,
        -- arrived at the marker, or a call right here (test menu)
        start = function(me: string, kind: any, place: any?): boolean
            if INC ~= nil and (INC.kind ~= kind or INC.live) then
                finish(me, INC, "gone", "another call")
            end
            if INC == nil then
                INC = build(me, kind, place) or place ~= nil and build(me, kind, nil) or nil
                V.incident = INC
            end
            if INC == nil then
                return false
            end
            INC.go = true
            return true
        end,
        none = function(_place: any?): string
            return "The scene is already clear. Call closed."
        end })
    V.job({ name = "incident", order = 250, on = function(): any
        return if INC ~= nil and INC.go then INC else nil
    end,
        hud = function(h: any, me: string, lines: { string })
            local e = INC
            local goal = goal_now(e)
            table.insert(lines, e.kind.title .. ": " .. goal)
            h.head, h.status, h.alert = string.upper(e.kind.title), goal, e.stage.engaged
            if e.securing then
                h.sub = nil
            elseif e.stage.engaged and (e.standing or 0) > 0 then
                h.sub = string.format("Suspects actifs : %d", e.standing)
            elseif e.nerve ~= nil then
                h.sub = string.format("Patience : %d %%", math.ceil(e.nerve))
            end
            local near = V.person_near
            h.prompt = if near ~= nil and V.incident_actor(near) ~= nil and vehicle_of(me) == nil
                then { key = "stop", label = "Talk to this person" } else { key = "finish", label = "Leave the call" }
        end,
        finish = function(me: string)
            finish(me, INC, if INC.live then "gone" else "bad", "You left the call.")
        end })
    V.system({ name = "incident", order = 185, tick = V.update_incident, off = function(_reason: string)
        local e = INC
        if e ~= nil then
            INC, V.incident = nil, nil
            unmark(e)
            if e.blip ~= nil then
                M.remove_blip(e.blip)
            end
            V.stage_clear(M.player_ped(), e.stage)
        end
    end })

    -- a new call: offered by dispatch, or (hidden) only the second part of another one
    function V.add_incident(kind: any)
        check(kind)
        for _, d in kind.incident.cast do
            if d.kind ~= nil then
                V.add_kind(d.kind)
            end
        end
        if kind.hidden then
            V.add_kind(kind)
        else
            table.insert(C.CALLOUTS, kind)
            if kind.high_risk then
                table.insert(C.SWAT_CALLOUTS, kind)
            end
        end
    end
end

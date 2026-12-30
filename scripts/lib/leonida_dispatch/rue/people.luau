-- Leonida Dispatch: talking to anybody on the street, no call needed. On foot next to a person the stop key opens a talk
-- (topics "passerby", leonida_dispatch/rue/dialog). Everybody has a temper and remembers how you treated them. If it goes
-- wrong, or you hold them, they become a normal stop on foot (V.hold_person, V.turn_on) with everything a stop can do.
-- Other parts give a person something of their own to say: V.person(h).story = { ask = "..", lines = { .. } }.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local hint, log, call, valid, is_dead = M.hint, M.log, M.call, M.valid, M.is_dead
    local dist_between, vehicle_of, rand, pick = M.dist_between, M.vehicle_of, M.rand, M.pick

    C.PERSON_TALK_M = 3.2
    C.PERSON_PROMPT_M = 6 -- the game's own TALK entry shows from here (hold the aim button)
    C.PERSON_PROMPT_MAX = 4
    C.PERSON_SCAN_S = 0.4
    C.PERSON_WAIT_S = 15 -- stands there this long after the last word
    C.PERSON_LEAVE_M = 7
    C.PERSON_COOL_S = 600 -- forgotten after this
    C.POSE = { selfie = 0x966B6182, film = 0x8DCC66AD, cringe = 0x554C8154, rock = 0x2FA1F412, burpee = 0x281E9F1E }

    local KIND = V.add_kind({ id = "person", title = "Person check", on_foot = true, flee = 0.12, warrant = 0.08, contraband = 0.08 })

    -- temper -> how often it is met, and what it does: help (says what they saw), id (shows it when asked nicely),
    -- hit (turns violent when pushed), run (runs when pushed or caught with something)
    local TEMPERS: { [string]: any } = {
        friendly = { weight = 34, help = 0.7, id = 0.9, hit = 0.0, run = 0.05 },
        busy = { weight = 24, help = 0.35, id = 0.6, hit = 0.03, run = 0.05 },
        grumpy = { weight = 18, help = 0.15, id = 0.25, hit = 0.25, run = 0.05 },
        nervous = { weight = 12, help = 0.4, id = 0.5, hit = 0.02, run = 0.5 },
        weird = { weight = 12, help = 0.5, id = 0.5, hit = 0.12, run = 0.15 },
    }
    local HELLO: { [string]: { string } } = {
        friendly = { "Hey officer! Nice day, huh?", "Hi there. Thanks for keeping us safe.", "Good to see you around here." },
        busy = { "Yeah, hi. I'm kind of in a hurry.", "Make it quick, my bus is coming.", "Can this wait? I'm on the clock." },
        grumpy = { "What do you want?", "Don't you have donuts to eat?", "Great. A cop. My day is complete." },
        nervous = { "Uh... hi. I didn't do anything.", "Is... is something wrong, officer?", "I was just leaving, actually." },
        weird = { "Shh. The pelicans are listening.", "I knew you would come. The microwave told me.",
            "Do you have a permit for that shadow?", "I traded my car for a kayak this morning. Best day of my life." },
    }
    -- before the temper: what they see and what they think of you
    local GUN = { "Whoa! Please put that away!", "Don't shoot! I only parked for a minute!" }
    local COLD = { "I have nothing to say to the police.", "I saw what you people did. No thanks." }
    local FANS = { "Officer! My kid wants to be like you.", "You're the one who actually helps people, right?" }
    local LATE = { "Working late too, huh?", "Careful out here at night, officer." }
    local CALM_NEWS = { "Quiet day. Suspiciously quiet.", "Nothing. Even the seagulls are bored.", "Somebody stole a flamingo again. The plastic kind." }
    local NOTHING = { "Nope, didn't see a thing.", "Just the usual chaos.", "I mind my own business.",
        "A guy walked a gator on a leash. So, nothing special.", "My neighbour is loud, does that count?" }
    local SILLY = { "You tell a joke about a gator and a traffic cone.", "You ask if they have seen your invisible partner.",
        "You salute and say you are from the fashion police.", "You ask them to rate your sunglasses." }

    local people: { [string]: any } = {}
    V.person_near = nil :: string?
    local talk: any = nil -- { h, t }: somebody who stopped for a talk
    local scan_t = 0.0

    local temper_list: { any } = {}
    for name, t in TEMPERS do
        table.insert(temper_list, { name = name, weight = t.weight })
    end

    -- kind: what they are up to, if anything (their record then fits it)
    function V.person(h: string, kind: any?): any
        local p = people[h]
        if p == nil then
            local temper = V.pick_weighted(temper_list, function(t: any): number
                return t.weight
            end).name
            p = { h = h, temper = temper, heat = 0, seen = M.clock() }
            people[h] = p
        end
        if p.r == nil or kind ~= nil and kind ~= p.kind then
            p.kind = kind or KIND
            p.r = V.record_for(h, p.kind, nil)
            V.foot_record(p.r, p.kind)
        end
        return p
    end

    -- busy with something: a happening, or one of the people of a call
    local function in_scene(h: string): boolean
        return V.in_happening(h) or V.incident_actor ~= nil and V.incident_actor(h) ~= nil
    end
    local function reach(h: string): number
        return if V.incident_reach ~= nil then V.incident_reach(h) or C.PERSON_TALK_M else C.PERSON_TALK_M
    end

    local function says(p: any, text: string)
        hint(if p.named then string.upper(p.r.name) else "PERSON", "\"" .. text .. "\"", 6)
    end
    V.person_says = says

    -- they stop and come to you
    local function stand(h: string, me: string)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
        V.keep_driver(h, true)
        if not in_scene(h) then
            call("TASK::CLEAR_PED_TASKS", "h,b->", h, true)
            V.walk_to(h, me, 1.4)
        end
    end

    local function walk_off(h: string)
        if talk ~= nil and talk.h == h then
            talk = nil
        end
        if valid(h) and not is_dead(h) and not in_scene(h) then
            call("TASK::CLEAR_PED_TASKS", "h,b->", h, true)
            V.free_person(h)
        end
    end
    V.person_walks_off = walk_off

    -- ---------------------------------------------------------------------
    -- From a talk to a stop
    -- ---------------------------------------------------------------------
    local function to_stop(p: any, me: string, kind: any?): any
        -- the people of a call may all be stops at the same time (leonida_dispatch/rue/mates)
        local many = V.incident_actor ~= nil and V.incident_actor(p.h) ~= nil
        if not many and V.busy() ~= nil or not valid(p.h) or is_dead(p.h) or V.is_suspect(p.h) then
            return nil
        end
        if talk ~= nil and talk.h == p.h then
            talk = nil
        end
        if V.in_happening(p.h) then
            V.let_go(V.happening_now, p.h)
        end
        local k = kind or p.kind
        local cur = if many then M.stop() else nil
        if cur ~= nil then
            M.set_stop(nil)
        end
        V.foot_found(me, k, p.h, true)
        local s = M.stop()
        if cur ~= nil then
            M.set_stop(cur)
            if s ~= nil then
                s.mate = true
                table.insert(V.mates, s)
            end
        end
        if s == nil then
            return nil
        end
        if k ~= KIND and p.r.crime == nil then
            V.foot_record(p.r, k) -- what they did is on their record
        end
        s.record, s.mind, s.foot_flee = p.r, nil, false
        people[p.h] = nil
        return s
    end

    -- "You're not going anywhere": a normal stop on foot from here; cuff = arrested on the spot
    function V.hold_person(h: string, me: string, kind: any?, cuff: boolean?): boolean
        local s = to_stop(V.person(h), me, kind)
        if s == nil then
            return false
        end
        V.foot_contact(s, me)
        if cuff then
            log("people: arrested on the spot")
            V.cuff(s)
        else
            V.pose(h, C.STAY_POSE)
        end
        return true
    end

    -- they lose it: "fists" | "gun" | "run"
    function V.turn_on(h: string, me: string, how: string, kind: any?): boolean
        local p = V.person(h)
        local s = to_stop(p, me, kind)
        if s == nil then
            return false
        end
        log("people: " .. p.temper .. " person turns: " .. how)
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
        V.keep_driver(h, true)
        local ok = false
        if how == "run" then
            V.speak(h, "scared")
            ok = V.foot_bolt(s, me)
        else
            s.record.crime_arrest = true -- attacking an officer
            ok = V.attack(s, me, how == "gun", nil)
        end
        if ok == false then
            V.foot_contact(s, me)
        end
        return true
    end

    -- pushed once more: true = they snapped
    local function push(p: any, me: string): boolean
        p.heat += 1
        V.speak(p.h, "angry")
        local t = TEMPERS[p.temper]
        if rand() < t.hit * p.heat then
            return V.turn_on(p.h, me, "fists")
        elseif rand() < t.run * p.heat * (if p.r.warrant or p.r.carry ~= nil then 1.5 else 0.5) then
            return V.turn_on(p.h, me, "run")
        end
        return false
    end

    -- ---------------------------------------------------------------------
    -- The talk. ctx: p = the person, r = record, me
    -- ---------------------------------------------------------------------
    local function saw_something(ctx: any)
        local p = ctx.p
        if p.asked then
            says(p, "I already told you what I know.")
            return
        end
        p.asked = true
        V.speak(p.h, "clueless")
        if rand() > TEMPERS[p.temper].help * (0.5 + V.career.citizens / 100 + 0.1) then -- people who trust the police talk more
            says(p, if p.temper == "grumpy" then "Do your own job." else pick(NOTHING))
            return
        end
        local roll = rand()
        if roll < 0.5 or V.busy() ~= nil then
            says(p, pick(NOTHING))
            return
        elseif roll > 0.8 then -- made up
            says(p, "Yeah! A guy, that way. Tall. Or short. Maybe a scarecrow, actually.")
            return
        end
        local kinds: { any } = {}
        for _, k in C.CALLOUTS do
            if k.on_foot and not k.scene and V.call_allowed_on_duty(k) and V.rep_weight(k) > 0 then
                table.insert(kinds, k)
            end
        end
        if #kinds == 0 then
            says(p, pick(NOTHING))
            return
        end
        local kind = pick(kinds)
        says(p, "Actually, yes. Right around here: " .. string.lower(kind.title) .. ". Go look!")
        V.change_rep(1, "listened to a witness", "citizens")
        log("people: tip -> " .. kind.id)
        V.start_call(ctx.me, kind, nil)
    end

    local function ask_id(ctx: any)
        local p, r = ctx.p, ctx.r
        if r.checked or p.pressed or rand() < TEMPERS[p.temper].id then
            if V.false_name(r) then
                return
            end
            p.named, r.checked = true, true
            hint("ID CHECK", V.id_text(r), 12)
            V.show_license(r)
            V.card.till = M.clock() + 12 -- nobody is stopped: as long as the text, and the talk
            V.radio_id(r)
            if r.warrant and not p.ran_id and rand() < 0.5 then
                V.turn_on(p.h, ctx.me, if rand() < 0.75 then "run" else "fists")
            end
            p.ran_id = true
            return
        end
        p.pressed = true -- the second time they give in, but it is remembered
        if p.temper == "grumpy" or p.temper == "busy" then
            V.change_rep(-1, "pressed somebody for an ID without a reason", "citizens")
        end
        if not push(p, ctx.me) then
            says(p, pick({ "Am I being detained?", "I don't have to show you anything.", "Why? What did I do?" }))
        end
    end

    local function silly(ctx: any)
        local p = ctx.p
        hint("YOU", pick(SILLY), 4)
        local roll = rand()
        if (p.temper == "grumpy" and roll < 0.35 or p.temper == "weird" and roll < 0.1)
            and V.turn_on(p.h, ctx.me, "fists") then
            return
        elseif p.temper == "nervous" and roll < 0.3 and V.turn_on(p.h, ctx.me, "run") then
            return
        elseif roll < 0.55 then
            says(p, pick({ "Ha! Good one.", "Okay, that was funny.", "You are my favourite cop." }))
            if not p.laughed then
                p.laughed = true
                V.change_rep(1, "made somebody laugh", "citizens")
            end
        elseif roll < 0.75 then
            says(p, "This goes straight on the internet.")
            V.pose(p.h, C.POSE.film, 12)
        elseif roll < 0.9 then
            says(p, "Watch THIS, officer!")
            V.pose(p.h, pick({ C.POSE.cringe, C.POSE.rock, C.POSE.burpee }), 12)
        else
            says(p, "... Are you okay?")
        end
    end

    local function move_along(ctx: any)
        local p = ctx.p
        if p.heat < 2 and rand() < 0.25 + TEMPERS[p.temper].hit then
            if not push(p, ctx.me) then
                says(p, pick({ "It's a free country.", "Make me.", "I was here first." }))
            end
            return
        end
        says(p, pick({ "Fine, I'm going.", "Alright, alright.", "Okay, officer." }))
        if V.in_happening(p.h) then
            V.end_happening("sent away")
        elseif in_scene(p.h) then
            V.incident_away(p.h)
        end
        walk_off(p.h)
    end

    -- one stop at a time, only the people of a call may be several
    local function can_hold(ctx: any): boolean
        return V.busy() == nil or V.incident_actor ~= nil and V.incident_actor(ctx.p.h) ~= nil
    end

    local SMALL_TALK = { hello = true, news = true, seen = true, silly = true, id = true, move = true, arrest = true }
    for _, t: any in {
        { name = "story", order = 5, again = true, show = function(ctx: any): boolean
            return ctx.p.story ~= nil
        end,
            label = function(ctx: any): string
                return ctx.p.story.ask
            end,
            run = function(ctx: any)
                says(ctx.p, pick(ctx.p.story.lines))
            end },
        { name = "hello", order = 10, again = true, label = "Say hello", run = function(ctx: any)
            local p = ctx.p
            local ok, gun = call("WEAPON::IS_PED_ARMED", "h,i32->b", ctx.me, 4)
            local list = HELLO[p.temper]
            if ok and gun == true then
                list = GUN
                if not p.scared then
                    p.scared = true
                    V.change_rep(-1, "talked with a gun in hand", "citizens")
                end
            elseif V.career.citizens < 30 and rand() < 0.6 then
                list = COLD
            elseif V.career.citizens >= 70 and rand() < 0.4 then
                list = FANS
            elseif V.is_night() and rand() < 0.4 then
                list = LATE
            end
            says(p, pick(list))
        end },
        { name = "news", order = 15, again = true, label = "What's going on around here?", run = function(ctx: any)
            local place = if V.respond ~= nil then V.respond.place else V.offer_place -- the call that is open right now
            says(ctx.p, if place ~= nil then "I heard sirens over at " .. place.name .. "." else pick(CALM_NEWS))
        end },
        { name = "seen", order = 20, again = true, label = "Seen anything unusual?", run = saw_something },
        { name = "silly", order = 30, again = true, label = "Say something stupid", run = silly },
        { name = "id", order = 40, again = true, label = "May I see some ID?", run = ask_id },
        { name = "medic", order = 50, again = true, label = "Call an ambulance", show = function(ctx: any): boolean
            return ctx.p.sick == true
        end,
            enabled = function(_ctx: any): boolean
                return not V.service_active("ems")
            end,
            run = function(ctx: any)
                if V.request_service(ctx.me, "ems") and not ctx.p.helped then
                    ctx.p.helped = true
                    V.change_rep(2, "got help for somebody", "citizens")
                end
            end },
        { name = "move", order = 60, again = true, label = "Move along, please", run = move_along },
        { name = "hold", order = 70, label = "Stop them (pat down, tests, arrest)", enabled = can_hold, run = function(ctx: any)
            V.hold_person(ctx.p.h, ctx.me)
        end },
        { name = "arrest", order = 80, label = "Arrest", enabled = can_hold, run = function(ctx: any)
            V.hold_person(ctx.p.h, ctx.me, nil, true)
        end },
        { name = "bye", order = 900, label = "Have a good day", run = function(ctx: any)
            says(ctx.p, if ctx.p.temper == "weird" then "The day has me." else "You too.")
            walk_off(ctx.p.h)
        end },
    } do
        -- somebody with a gun in their hand is no small talk: only what the call itself offers
        local show = t.show
        t.show = function(ctx: any): boolean
            return not (V.incident_armed ~= nil and V.incident_armed(ctx.p.h))
                and not (SMALL_TALK[t.name] and V.incident_down ~= nil and V.incident_down(ctx.p.h)) and (show == nil or show(ctx))
        end
        V.topic("passerby", t)
    end

    function V.talk_to_person(h: string, me: string): boolean
        V.heal_talk()
        if V.talk_open or not valid(h) or is_dead(h) then
            return false
        end
        local p = V.person(h)
        p.seen = M.clock()
        log("people: talk, " .. p.temper)
        if talk ~= nil and talk.h ~= h then
            walk_off(talk.h) -- the one before goes back to the game
        end
        stand(h, me)
        talk = { h = h, t = 0.0 }
        if V.incident_talks ~= nil then
            V.incident_talks(h)
        end
        if not V.dialog("passerby", { p = p, r = p.r, me = me, alive = function(): boolean
            -- gone, turned into a stop, or left standing
            return people[h] == p and talk ~= nil and talk.h == h and valid(h) and not is_dead(h)
        end }) then
            talk = nil
            V.incident_order(h, me) -- nothing to say to them: an order
        end
        return true
    end

    -- ---------------------------------------------------------------------
    -- Who is next to you
    -- ---------------------------------------------------------------------
    -- everybody who can be talked to, nearest first: { h, distance }
    local function around(me: string): { any }
        local list: { any } = {}
        if vehicle_of(me) ~= nil or V.job_on("officerdown") then
            return list
        end
        for _, h in V.nearby_peds(me) do
            local d = dist_between(me, h)
            if d <= math.max(reach(h), if in_scene(h) then 0 else C.PERSON_PROMPT_M) and not is_dead(h) and vehicle_of(h) == nil
                and (V.scene_cop ~= nil and V.scene_cop(h) or not M.is_cop_quiet(h))
                and (in_scene(h) or V.is_free(h) and (people[h] ~= nil or V.is_person(me, h) and not V.scripted(h))) then
                table.insert(list, { h, d })
            end
        end
        table.sort(list, function(a, b)
            return a[2] < b[2]
        end)
        return list
    end

    -- the game's own TALK entry, as on officers (leonida_dispatch/renforts/partner)
    local prompts: { [string]: any } = {}
    local function show_prompts(me: string, list: { any })
        local keep: { [string]: boolean } = {}
        for i = 1, if V.talk_open then 0 else math.min(#list, C.PERSON_PROMPT_MAX) do
            keep[list[i][1]] = not V.car_first(me, list[i][2]) or nil -- F and the trunk stay with your car
        end
        for h, pr in prompts do
            local ok, there = pcall(function()
                return pr:exists()
            end)
            if not keep[h] or not (ok and there == true) then
                V.remove_prompt(pr)
                prompts[h] = nil
            end
        end
        for h in keep do
            if prompts[h] == nil then
                prompts[h] = M.GameUI.prompt_on(h, "TALK", { x = 0, y = 0, z = 1 }, function()
                    V.talk_to_person(h, me)
                end)
            end
        end
    end

    function V.update_people(me: string, dt: number)
        scan_t -= dt
        if scan_t <= 0 then
            scan_t = C.PERSON_SCAN_S
            local list = around(me)
            V.person_near = nil
            for _, e in list do
                if e[2] <= reach(e[1]) then
                    V.person_near = e[1]
                    break
                end
            end
            show_prompts(me, list)
            local now = M.clock()
            for h, p in people do
                if (talk == nil or talk.h ~= h) and (not valid(h) or now - p.seen > C.PERSON_COOL_S) then
                    people[h] = nil
                end
            end
        end
        if talk == nil then
            return
        end
        if not valid(talk.h) or is_dead(talk.h) or V.is_suspect(talk.h) then
            talk = nil
            return
        end
        talk.t = if V.talk_open or V.menu_next ~= nil then 0 else talk.t + dt
        if talk.t > C.PERSON_WAIT_S or dist_between(me, talk.h) > math.max(C.PERSON_LEAVE_M, reach(talk.h) + 4) then
            walk_off(talk.h)
        end
    end

    V.talker({ name = "passerby", order = 400, open = function(me: string): boolean
        local h = V.person_near
        if h == nil or vehicle_of(me) ~= nil or not valid(h) or dist_between(me, h) > reach(h) + 1 then
            return false
        end
        return V.talk_to_person(h, me)
    end })
    V.system({ name = "people", order = 310, tick = V.update_people, off = function(_reason: string)
        if talk ~= nil then
            V.close_talk()
            walk_off(talk.h)
        end
        for _, pr in prompts do
            V.remove_prompt(pr)
        end
        prompts, people, V.person_near = {}, {}, nil
    end })
end

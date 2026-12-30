-- Leonida Dispatch: what people on the street get up to without a call (blocks for leonida_dispatch/rue/world). Three kits
-- cover most of it, a new one is a few lines of data: ACTS (somebody does something odd where they stand), VISITS (somebody
-- walks up to you) and brawl(). The poses are the game's own (Library, catalog kind "scenariodef").

return function(M: any)
    local C: any, V: any = M.C, M.V
    local hint, call, valid, is_dead, pick, rand = M.hint, M.call, M.valid, M.is_dead, M.pick, M.rand
    local dist_between, vehicle_of, speed = M.dist_between, M.vehicle_of, M.speed

    -- what they can be stopped for (fields as in calls.luau)
    local ODD = V.add_kind({ id = "odd", title = "Odd behavior", on_foot = true, flee = 0.25, warrant = 0.1, contraband = 0.1, crime = "suspicious" })
    local DRUNK = V.add_kind({ id = "drunk_street", title = "Drunk in public", on_foot = true, flee = 0.15, warrant = 0.08, dui = true, crime = "drunk" })
    local HIGH = V.add_kind({ id = "high_street", title = "Possible drug use", on_foot = true, flee = 0.35, warrant = 0.15, crime = "suspicious",
        carry_item = { chance = 0.7, text = "a small bag of white powder", arrest = true } })
    local FIGHT = V.add_kind({ id = "brawl", title = "Street fight", on_foot = true, flee = 0.3, warrant = 0.15, crime = "disturbance", arrest_chance = 0.5 })
    local PROWLER = V.add_kind({ id = "prowler", title = "Car prowler", on_foot = true, flee = 0.6, warrant = 0.25, crime = "suspicious", arrest_chance = 0.4,
        carry_item = { chance = 0.7, text = "a slim jim and a stolen phone", arrest = true } })
    local ATTACK = V.add_kind({ id = "ambush", title = "Assault on an officer", on_foot = true, flee = 0, warrant = 0.3, crime = "disturbance", arrest_chance = 1 })
    local CONFESS = V.add_kind({ id = "confess", title = "Confession", on_foot = true, flee = 0, warrant = 1, crime = "suspicious" })
    local RUNNER = V.add_kind({ id = "runner", title = "Person running from you", on_foot = true, flee = 1, warrant = 0.4, crime = "suspicious",
        carry_item = { chance = 0.5, text = "a bag of pills", arrest = true } })

    local function lost(h: string): string?
        if not valid(h) or is_dead(h) then
            return "gone"
        elseif V.is_suspect(h) then
            return "stopped by the officer"
        end
        return nil
    end
    local function calm(h: string)
        if lost(h) == nil then
            call("TASK::CLEAR_PED_TASKS", "h,b->", h, true)
        end
    end

    -- ---------------------------------------------------------------------
    -- Somebody does something odd. No message: you see it, or you do not. bolt: chance to run when you come close
    -- ---------------------------------------------------------------------
    local ACTS: { any } = {
        { name = "dance", title = "Wild street dancing", weight = 1.2, pose = 0x554C8154, kind = ODD, ask = "Can you turn that down?",
            lines = { "Turn WHAT down? This is a silent party!", "I can't stop. I've tried. Doctors are baffled." } },
        { name = "rock", title = "Air rock star", weight = 0.8, pose = 0x2FA1F412, kind = ODD, ask = "What are you doing?",
            lines = { "Soundcheck. The arena is behind you.", "Front row costs forty bucks, officer." } },
        { name = "drunk", title = "Drunk dancer", weight = 1.2, pose = 0x49BEC0A6, kind = DRUNK, bolt = 0.05, ask = "Had a few drinks?",
            lines = { "Only one... bucket.", "I'm not as think as you drunk I am.", "Offisher! My besht friend!" } },
        { name = "pee", title = "Urinating in public", weight = 0.9, pose = 0xA1FE7ED0, kind = ODD, bolt = 0.3, ask = "Really? Right here?",
            lines = { "The tree started it.", "It's organic, officer.", "Turn around, this is private!" } },
        { name = "burpee", title = "Extreme workout", weight = 0.7, pose = 0x281E9F1E, kind = ODD, ask = "Everything all right?",
            lines = { "Four hundred... ninety... two...", "Drop and give me twenty, officer!" } },
        { name = "yoga", title = "Yoga in the way", weight = 0.7, pose = 0xEF7C9ECA, kind = ODD, ask = "You can't sit here.",
            lines = { "Shhh. Breathe in the exhaust fumes.", "I am one with the sidewalk." } },
        { name = "golf", title = "Golf without a course", weight = 0.7, pose = 0x15D77D4C, kind = ODD, bolt = 0.1, ask = "What are you aiming at?",
            lines = { "That yacht over there. Shh, I'm at three over par.", "FORE! Sorry, was that your windshield?" } },
        { name = "fishing", title = "Fishing on dry land", weight = 0.8, pose = 0x9BD450A8, kind = ODD, ask = "Caught anything?",
            lines = { "A hubcap and two traffic tickets.", "They bite better on asphalt." } },
        { name = "passedout", title = "Somebody lies on the ground", weight = 1, pose = 0x25ABA0AF, kind = DRUNK, sick = true, ask = "Are you okay?",
            lines = { "Five more minutes, mom...", "Zzz... I'll have the shrimp..." } },
        { name = "high", title = "Somebody on something", weight = 1, pose = 0x7FEE33B4, kind = HIGH, bolt = 0.25, sick = true, ask = "Did you take something?",
            lines = { "The lizard people gave it to me.", "Why is your face made of soup?" } },
        { name = "sick", title = "Somebody is unwell", weight = 0.7, pose = 0xCEAEE720, kind = DRUNK, sick = true, ask = "Do you need help?",
            lines = { "Never... eat... gas station sushi.", "I don't feel so good." } },
        { name = "cry", title = "Somebody cries at the curb", weight = 0.7, pose = 0x88755249, kind = ODD, ask = "What happened?",
            lines = { "My crypto. My whole gator-coin.", "She left me for a lifeguard." } },
        { name = "smoke", title = "Smoking something funny", weight = 1, pose = 0xE6A22895, kind = HIGH, bolt = 0.45, ask = "What are you smoking?",
            lines = { "It's oregano. For my Italian side.", "Medicinal! For my... knees." } },
        { name = "leaf", title = "Leaf blower, no leaves", weight = 0.6, pose = 0x91CDDBB7, kind = ODD, ask = "There are no leaves here.",
            lines = { "Exactly. You're welcome.", "WHAT? I CAN'T HEAR YOU!" } },
    }
    for _, a in ACTS do
        V.happening({ name = "act_" .. a.name, title = a.title, weight = a.weight * 0.35, life = 180, far = 90,
            night = if a.kind == ODD then nil else 2,
            start = function(e: any, me: string): boolean
                local list = V.passers(me, 7, 45)
                if #list == 0 then
                    return false
                end
                local h = pick(list)
                V.take(e, h)
                call("TASK::CLEAR_PED_TASKS", "h,b->", h, true)
                V.pose(h, a.pose, nil)
                local p = V.person(h, a.kind)
                p.story, p.sick = { ask = a.ask, lines = a.lines }, a.sick == true
                if a.kind == HIGH then
                    p.r.drugs, p.r.drug_kind = true, "amphetamine"
                end
                e.h, e.bolt = h, rand() < (a.bolt or 0)
                return true
            end,
            tick = function(e: any, me: string, _dt: number): string?
                local why = lost(e.h)
                if why == nil and e.bolt and dist_between(me, e.h) < 9 then
                    e.bolt = false
                    if V.turn_on(e.h, me, "run") then
                        return "runs"
                    end
                end
                return why
            end,
            stop = function(e: any, _why: string)
                calm(e.h)
            end })
    end

    -- ---------------------------------------------------------------------
    -- Somebody walks up to you. hello: what they say; ask + lines: the talk; topics: more to say;
    -- after: fn(e, me) -> why, once they have been standing there for `wait` seconds and nobody talks
    -- ---------------------------------------------------------------------
    local function nice(ctx: any, text: string, why: string)
        V.person_says(ctx.p, text)
        V.change_rep(1, why, "citizens")
        V.end_happening(why)
    end

    local VISITS: { any } = {
        { name = "report", title = "Somebody reports something", weight = 1.4, patrol = true,
            hello = { "Officer! Officer! You have to come, quick!", "Hey! Police! There's a guy over there..." },
            ask = "Slow down. What happened?", lines = { "He's right around the corner, acting crazy!", "Somebody has to do something!" },
            topics = {
                { "I'll check it out", function(ctx: any)
                    nice(ctx, "Thank you! Hurry!", "listened to somebody")
                    if V.busy() == nil then
                        V.start_call(ctx.me, V.kind_by_id(pick({ "disturbance", "suspicious", "shoplift", "dealing" })), nil)
                    end
                end },
                { "Call the hotline", function(ctx: any)
                    V.person_says(ctx.p, "Unbelievable. My taxes pay for you!")
                    V.change_rep(-1, "ignored somebody who asked for help", "citizens")
                    V.end_happening("ignored")
                end },
            } },
        { name = "selfie", title = "Somebody wants a selfie", weight = 1,
            hello = { "Oh my god, a real cop! Selfie?", "Can I get a picture? It's for my followers!" },
            topics = {
                { "Sure, one picture", function(ctx: any)
                    V.pose(ctx.p.h, C.POSE.selfie, 8)
                    V.person_says(ctx.p, "Say 'Vice City'!")
                    if not ctx.p.posed then
                        ctx.p.posed = true
                        V.change_rep(1, "posed for a selfie", "citizens")
                    end
                end },
                { "Not today", function(ctx: any)
                    V.person_says(ctx.p, "One star. Would not get arrested again.")
                    V.end_happening("no selfie")
                end },
            } },
        { name = "lost", title = "A lost tourist", weight = 1,
            hello = { "Excuse me! Which way is the beach?", "Sorry, is this the way to the airport? My flight was yesterday." },
            topics = {
                { "Down there, then left", function(ctx: any)
                    nice(ctx, "Thank you so much, officer!", "gave directions")
                end },
                { "It got moved last week", function(ctx: any)
                    V.person_says(ctx.p, "They MOVED it? Wow. Only in Leonida.")
                    V.end_happening("gave creative directions")
                end },
            } },
        { name = "breakdown", title = "Somebody's car broke down", weight = 0.9,
            hello = { "Officer, my car just died on me!", "Do you know anything about engines? Mine is making a new noise." },
            ask = "What happened?", lines = { "It went bang, then it went quiet.", "The little lamp was on since March. I thought it was a night light." },
            topics = {
                { "Let me have a look", function(ctx: any)
                    if rand() < 0.6 then
                        nice(ctx, "It runs again! You are a hero!", "got a car going again")
                    else
                        nice(ctx, "Well, thanks for trying. I'll call my cousin.", "tried to help with a car")
                    end
                end },
                { "Call a garage", function(ctx: any)
                    V.person_says(ctx.p, "Right. Two hours, they always say two hours.")
                    V.end_happening("sent to a garage")
                end },
            } },
        { name = "confess", title = "Somebody confesses", weight = 0.5, kind = CONFESS,
            hello = { "I can't take it anymore. It was me. Arrest me.", "Okay, okay! You got me! I did it!" },
            ask = "What did you do?", lines = { "You know exactly what I did.", "Check the computer. I'm famous." } },
        { name = "fan", title = "Weirdo follows you", weight = 1, life = 90,
            hello = { "I'm your new partner. My name is Captain Justice.", "Your aura is very... taxable." },
            ask = "Why are you following me?", lines = { "Somebody has to watch the watchmen.", "I licked a frog and it told me to." },
            chatter = { "Are we there yet?", "I'd shoot his tires. If he had tires.", "Did you hear that? That was my stomach.",
                "In my home town the mayor is a goat.", "You walk like a cop.", "Can I hold the taser?" } },
        { name = "angry", title = "An angry citizen", weight = 0.9,
            hello = { "You people towed my car!", "Three hundred dollars for PARKING?!" },
            ask = "Calm down, please.", lines = { "Don't tell me to calm down!", "I want your badge number!" },
            after = function(e: any, me: string): string?
                if rand() < 0.3 and V.turn_on(e.h, me, "fists", ATTACK) then
                    return "attacks"
                end
                V.person_says(V.person(e.h), "You'll hear from my lawyer!")
                return "leaves"
            end },
        -- no sign beforehand: the talk just turns
        { name = "ambush", title = "Friendly talk, then an attack", weight = 0.6, night = 1.6, wait = 4,
            hello = { "Hey officer, got a second?", "Excuse me, do you have the time?" },
            ask = "What can I do for you?", lines = { "Nothing. Nothing at all.", "Just stand still for a second." },
            after = function(e: any, me: string): string?
                V.turn_on(e.h, me, if rand() < 0.5 then "gun" else "fists", ATTACK)
                return "attacks"
            end },
        -- somebody sticks their nose into a stop
        { name = "meddler", title = "A stranger interferes with your stop", weight = 1, during = "stop", life = 80, pose = C.POSE.film,
            hello = { "Hey! I know my rights! And theirs!", "Officer, say hi to the stream!" },
            ask = "This is a police stop. Step back.", lines = { "I'm a journalist. Kind of.", "I pay your salary!" },
            chatter = { "Are they being detained? Blink twice!", "Two hundred viewers already!", "Badge number? BADGE NUMBER?" } },
        { name = "advice", title = "Somebody gives legal advice", weight = 0.7, during = "stop", life = 60,
            hello = { "Don't say anything! I watched every season of that lawyer show!", "Objection!" },
            ask = "Are you a lawyer?", lines = { "I almost was. I almost went to school.", "I have a hat that says LAW." },
            chatter = { "Overruled!", "Plead the seventh!", "They were with me all night. Who is that?" } },
    }

    for _, v in VISITS do
        for i, t in v.topics or {} do
            V.topic("passerby", { name = "visit_" .. v.name .. i, order = i, label = t[1], run = t[2],
                show = function(ctx: any): boolean
                    return ctx.p.visit == v.name
                end })
        end
        V.happening({ name = "visit_" .. v.name, title = v.title, weight = v.weight, night = v.night, during = v.during,
            from = "foot", life = v.life or 60, far = 60,
            start = function(e: any, me: string): boolean
                if vehicle_of(me) ~= nil or v.patrol and V.duty_mode == "swat" then -- it leads to a small call
                    return false
                end
                local h = V.passers(me, 5, 35)[1]
                if h == nil then
                    return false
                end
                V.take(e, h)
                call("TASK::CLEAR_PED_TASKS", "h,b->", h, true)
                local p = V.person(h, v.kind)
                p.story = if v.ask ~= nil then { ask = v.ask, lines = v.lines } else nil
                p.visit = v.name
                e.h, e.again, e.quiet = h, 0.0, 0.0
                return true
            end,
            tick = function(e: any, me: string, dt: number): string?
                local why = lost(e.h)
                if why ~= nil then
                    return why
                end
                local d = dist_between(me, e.h)
                e.again -= dt
                if e.again <= 0 and not V.talk_open and (d > 3.5 or not e.there) then
                    e.again = 2.5
                    V.walk_to(e.h, me, if v.during ~= nil then 3.0 else 1.6, d > 12)
                end
                if not e.there then
                    if d < 4 then
                        e.there = true
                        V.person_says(V.person(e.h), pick(v.hello))
                        if v.pose ~= nil then
                            V.pose(e.h, v.pose, 10)
                            e.again = 10.0
                        end
                    elseif e.t > 30 then
                        return "could not get to you"
                    end
                    return nil
                end
                e.quiet = if V.talk_open or V.menu_next ~= nil then 0.0 else e.quiet + dt
                if v.after ~= nil then
                    if e.quiet > (v.wait or 8) and d < 8 then
                        return v.after(e, me)
                    end
                elseif v.chatter ~= nil then
                    if e.quiet > 9 then
                        e.quiet = 0.0
                        V.person_says(V.person(e.h), pick(v.chatter))
                    end
                elseif e.quiet > 20 then
                    return "nobody listened"
                end
                return nil
            end,
            stop = function(e: any, _why: string)
                if lost(e.h) == nil then
                    V.person(e.h).visit = nil
                    calm(e.h)
                end
            end })
    end

    -- ---------------------------------------------------------------------
    -- Two people (or two drivers) go at each other. Step in on foot and it is over, one way or another
    -- ---------------------------------------------------------------------
    local function brawl(name: string, title: string, weight: number, find: (any, string) -> (string?, string?))
        V.happening({ name = name, title = title, weight = weight, night = 1.5, life = 90, far = 110,
            start = function(e: any, me: string): boolean
                local a, b = find(e, me)
                if a == nil or b == nil then
                    return false
                end
                for _, h in { a, b } do
                    V.take(e, h)
                    local p = V.person(h, FIGHT)
                    p.story = { ask = "What is this about?", lines = { "They looked at my shoes!", "They started it!", "It's about respect. And twelve dollars." } }
                end
                e.a, e.b, e.again = a, b, 0.0
                return true
            end,
            tick = function(e: any, me: string, dt: number): string?
                local why = lost(e.a) or lost(e.b)
                if why ~= nil then
                    return why
                end
                if vehicle_of(e.a) ~= nil or vehicle_of(e.b) ~= nil then
                    return if e.t > 8 then "stayed in the car" else nil
                end
                local close = dist_between(e.a, e.b) < 3
                if close and not e.told then
                    e.told = true
                end
                local da, db = dist_between(me, e.a), dist_between(me, e.b)
                if e.told and vehicle_of(me) == nil and math.min(da, db) < 3.5 then
                    for _, h in { e.a, e.b } do
                        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
                    end
                    V.change_rep(1, "broke up a fight", "citizens")
                    local first = if da < db then e.a else e.b
                    local roll = rand()
                    if roll < 0.2 then
                        V.turn_on(first, me, "fists")
                    elseif roll < 0.45 then
                        V.turn_on(first, me, "run")
                    else
                        hint("STREET FIGHT", "They stop when they see you. Talk to them.", 5)
                    end
                    return "broken up"
                end
                e.again -= dt
                if e.again <= 0 then
                    e.again = 4.0
                    if close or e.t > 10 then
                        V.hit(e.a, e.b)
                        V.hit(e.b, e.a)
                    else
                        V.walk_to(e.a, e.b, 1.0, true)
                    end
                end
                return nil
            end,
            stop = function(e: any, _why: string)
                calm(e.a)
                calm(e.b)
                for i, car in e.cars or {} do -- the drivers go back to their cars
                    local h = if i == 1 then e.a else e.b
                    if valid(car) then
                        call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", car, false)
                        if lost(h) == nil then
                            V.ai("board", "TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", h, car, 20000, -1, 1.0, 1)
                        end
                    end
                end
            end })
    end

    brawl("brawl", "Two passers-by start a fight", 1.4, function(_e: any, me: string): (string?, string?)
        local list = V.passers(me, 6, 50)
        for i, a in list do
            for j = i + 1, #list do
                if dist_between(a, list[j]) < 14 then
                    return a, list[j]
                end
            end
        end
        return nil, nil
    end)

    brawl("roadrage", "Road rage: two drivers get out", 1, function(e: any, me: string): (string?, string?)
        local slow: { any } = {}
        for _, c in V.traffic_near(me, 8, 60) do
            if speed(c.h) < 2 then
                table.insert(slow, c)
            end
        end
        for i, a in slow do
            for j = i + 1, #slow do
                local b = slow[j]
                if dist_between(a.h, b.h) < 16 then
                    e.cars = { a.h, b.h }
                    for _, c in { a, b } do
                        V.take(e, c.h)
                        V.take(e, c.drv)
                        call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", c.h, true)
                        V.ai("leave", "TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", c.drv, 0, 0)
                    end
                    return a.drv, b.drv
                end
            end
        end
        return nil, nil
    end)

    -- ---------------------------------------------------------------------
    -- On their own
    -- ---------------------------------------------------------------------
    -- somebody with something to hide sees the uniform; it is a foot chase once the officer runs after them
    C.RUNNER_AFTER_M, C.RUNNER_AFTER_V = 35, 3.5
    V.happening({ name = "runner", title = "Somebody sees you and runs", weight = 1, from = "foot", life = 60, far = 90,
        start = function(e: any, me: string): boolean
            local list = V.passers(me, 8, 30)
            if #list == 0 then
                return false
            end
            e.h = pick(list)
            V.take(e, e.h)
            call("TASK::CLEAR_PED_TASKS", "h,b->", e.h, true)
            return V.ai("footflee", "TASK::TASK_FLEE_PED", "h,h,i32,u64->", e.h, me, C.FOOT_FLEE_STYLE, 0)
        end,
        tick = function(e: any, me: string, _dt: number): string?
            local why = lost(e.h)
            if why == nil and e.t > 2 and vehicle_of(me) == nil and speed(me) > C.RUNNER_AFTER_V
                and dist_between(me, e.h) < C.RUNNER_AFTER_M and V.turn_on(e.h, me, "run", RUNNER) then
                return "chase"
            end
            return why
        end,
        stop = function(e: any, _why: string)
            calm(e.h)
        end })

    -- looks into parked cars; may run when you come close
    V.happening({ name = "prowler", title = "Somebody checks car doors", weight = 1, night = 1.8, life = 150, far = 90,
        start = function(e: any, me: string): boolean
            local parked: { string } = {}
            for _, car in M.nearby_vehicles(me) do
                if valid(car) and car ~= V.lights_veh and M.driver_of(car) == nil and speed(car) < 0.2 and V.is_free(car) then
                    table.insert(parked, car)
                end
            end
            for _, h in V.passers(me, 10, 50) do
                for _, car in parked do
                    if dist_between(h, car) < 18 then
                        V.take(e, h)
                        e.h, e.car, e.again = h, car, 0.0
                        local p = V.person(h, PROWLER)
                        p.story = { ask = "Is that your car?", lines = { "It's... my cousin's.", "I'm checking the tint. For science." } }
                        return true
                    end
                end
            end
            return false
        end,
        tick = function(e: any, me: string, dt: number): string?
            local why = lost(e.h)
            if why ~= nil or not valid(e.car) then
                return why or "gone"
            end
            e.again -= dt
            if not e.there then
                if dist_between(e.h, e.car) < 2.8 then
                    e.there = true
                    V.pose(e.h, 0x49C67393, nil) -- "Look Inwindow Creepy"
                elseif e.again <= 0 then
                    e.again = 4.0
                    V.walk_to(e.h, e.car, 1.8)
                end
            elseif not e.seen and dist_between(me, e.h) < 10 then
                e.seen = true
                if rand() < 0.6 and V.turn_on(e.h, me, "run") then
                    return "runs"
                end
            end
            return nil
        end,
        stop = function(e: any, _why: string)
            calm(e.h)
        end })
end

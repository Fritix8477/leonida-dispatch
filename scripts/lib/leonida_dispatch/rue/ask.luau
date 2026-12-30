-- Leonida Dispatch: questions that fit the moment, in the street talk and at a stop. Which ones come up depends on what is really
-- so: the call and who they are in it, the time, the place, what their papers say, a chase, what they already answered.
-- The answers are true (a witness knows where the robbers are), unless this one lies. Whoever lied can be pressed once.
-- In Luau: menu, texts, records and the people of a call are all here, the plugins have none of it.
-- A question: { id, score, on = "street" | "car" | "foot" | "stop" (nil: everywhere), when(f), ask, arg(f) -> {0}, {1},
--   is(f) = they have something to hide here; yes = then the honest answer, lie = the other one, no = nothing to hide
--   (a list, or fn(f) -> text) }. Texts with {0} are templates of the language tables.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local pos, dist_between, valid, is_dead, pick, rand = M.pos, M.dist_between, M.valid, M.is_dead, M.pick, M.rand

    C.ASK_MOST = 3
    C.ASK_AFTER_S, C.ASK_AFTER_M = 300, 150 -- "just now", "here"
    local BIG = { rifle = true, smg = true, shotgun = true }
    local WIND = { "east", "northeast", "north", "northwest", "west", "southwest", "south", "southeast" }

    local last: any = nil -- the last call that ended: { x, y, t, result }
    function V.scene_over(x: number, y: number, result: string)
        last = { x = x, y = y, t = M.clock(), result = result }
    end

    -- ---------------------------------------------------------------------
    -- What is so
    -- ---------------------------------------------------------------------
    local function hides(f: any): boolean
        return f.r.warrant == true or f.r.carry ~= nil
    end
    local function kind(id: string): (any) -> boolean
        return function(f: any): boolean
            return f.kind ~= nil and f.kind.id == id
        end
    end
    local function yes(_f: any): boolean
        return true
    end
    local function witness(f: any): boolean
        return f.a ~= nil and not f.a.bad and not f.a.def.suspect and f.a.def.side ~= 0
    end
    local function sees(f: any): boolean
        return witness(f) and f.e.has_bad == true
    end
    -- those it is all about who are still around, the nearest first
    local function culprits(f: any): { any }
        local out = {}
        for _, a in f.e.actors do
            if a.bad and (a.state == "there" or a.state == "stop") and valid(a.h) and not is_dead(a.h) then
                table.insert(out, { a = a, d = dist_between(f.h, a.h) })
            end
        end
        table.sort(out, function(p: any, q: any): boolean
            return p.d < q.d
        end)
        return out
    end
    local function somebody_down(e: any): boolean
        for _, a in e.actors do
            if a.state == "dead" or a.state == "there" and a.def.pose == C.POSE_OUT then
                return true
            end
        end
        return false
    end
    local function told_on(f: any): boolean
        if f.a == nil or not (f.a.bad or f.a.def.suspect) then
            return false
        end
        for _, a in f.e.actors do
            if a.asked and a ~= f.a then
                return true
            end
        end
        return false
    end
    local function here(f: any): boolean
        local x, y = pos(f.h)
        return last ~= nil and f.a == nil and x ~= nil and M.clock() - last.t < C.ASK_AFTER_S
            and (x - last.x) ^ 2 + ((y :: number) - last.y) ^ 2 < C.ASK_AFTER_M ^ 2
    end

    -- ---------------------------------------------------------------------
    -- The questions
    -- ---------------------------------------------------------------------
    local QUESTIONS: { any } = {
        -- at a call: the witness
        { id = "count", score = 60, on = "street", when = sees, ask = "How many of them are there?",
            arg = function(f: any): any
                return #culprits(f)
            end,
            no = function(f: any): any
                local n = #culprits(f)
                return if n == 0 then "They are gone, I think." elseif n == 1 then "Just one." else "I counted {0}."
            end },
        { id = "where", score = 58, on = "street", when = sees, ask = "Where are they now?",
            arg = function(f: any): (any, any)
                local c = culprits(f)[1]
                local x, y = pos(f.h)
                local bx, by = nil :: number?, nil :: number?
                if c ~= nil then
                    bx, by = pos(c.a.h)
                end
                if x == nil or bx == nil then
                    return nil
                end
                local turn = math.atan2((by :: number) - (y :: number), bx - x) / (math.pi / 4)
                return WIND[math.floor(turn + 0.5) % 8 + 1], string.lower(V.fmt_dist(c.d))
            end,
            no = function(f: any): any
                local c = culprits(f)[1]
                return if c == nil then "No idea. It all went so fast." elseif c.d < 8 then "Right there! Look!"
                    else "To the {0}, about {1} from here!"
            end },
        { id = "armed", score = 56, on = "street", when = sees, ask = "Do they have weapons?",
            no = function(f: any): any
                local worst = 0
                for _, c in culprits(f) do
                    local d = c.a.def
                    for _, w in d.arms or { d.shows } do
                        worst = math.max(worst, if BIG[w] then 3 elseif w == "pistol" then 2 else 1)
                    end
                end
                return if worst == 3 then "Yes! Big guns!" elseif worst == 2 then "Yes, a handgun. I saw it."
                    elseif worst == 1 then "Yes, a knife!" else "I didn't see a weapon."
            end },
        { id = "hurt", score = 40, on = "street", when = witness, ask = "Is anybody hurt?",
            no = function(f: any): any
                return if somebody_down(f.e) then "Yes! Somebody is lying over there!" else "Everybody is okay, I think."
            end },
        { id = "since", score = 30, on = "street", when = witness, ask = "How long has this been going on?",
            no = function(f: any): any
                return if f.e.t < 60 then "It just started!" elseif f.e.t < 240 then "A few minutes now." else "Forever! What took you so long?"
            end },
        -- at a call: the other side, once somebody has talked
        { id = "confront", score = 70, when = told_on, ask = "A witness told me about you. What do you say?",
            is = function(f: any): boolean
                return f.a.bad == true or f.a.guilty == true
            end,
            yes = { "Okay. It was me." },
            lie = { "The witness is lying.", "That was somebody else." },
            no = { "Then your witness needs new glasses.", "Me? I just got here." } },

        -- anybody on the street
        { id = "after", score = 50, on = "street", when = here, ask = "Did you see what happened here just now?",
            no = function(_f: any): any
                return if last.result == "good" then "I did! You were great out there." elseif last.result == "bad"
                    then "I saw it. What a mess." else "Not much happened, right?"
            end },
        { id = "late", score = 35, on = "street", when = function(f: any): boolean
            return f.a == nil and V.is_night()
        end,
            ask = "What are you doing out here this late?", is = hides, yes = { "Nothing good, to be honest." },
            lie = { "Walking. Is walking illegal now?" },
            no = { "Night shift. I live on coffee.", "My neighbor has a party. I gave up on sleep." } },
        { id = "nervous", score = 45, on = "street", when = function(f: any): boolean
            return f.r.nervous == true or f.p ~= nil and f.p.temper == "nervous"
        end,
            ask = "You look nervous. Is everything okay?", is = hides,
            yes = function(f: any): any
                return if f.r.warrant then "I think there is a warrant for me." else "I have something on me. Please don't be mad."
            end,
            lie = { "Nervous? Me? It's just hot." }, no = { "Police always make me nervous. Sorry." } },
        { id = "drinks", score = 48, on = "street", when = function(f: any): boolean
            return f.r.bac >= 0.05
        end,
            ask = "Did you have a few drinks today?", is = yes, yes = { "A few. Or ten. Who counts?" }, lie = { "Only water. A lot of water." } },
        { id = "record", score = 52, when = function(f: any): boolean
            return f.r.checked == true and #f.r.priors > 0
        end,
            ask = "Your record says: {0}. Anything new?", arg = function(f: any): any
                return (string.gsub(f.r.priors[#f.r.priors], "%s*%(%d+%)$", ""))
            end,
            is = hides, yes = { "Well... maybe a little." }, lie = { "No! I'm a new person!" },
            no = { "That was a long time ago.", "I'm done with that. Really." } },
        { id = "hurry", score = 25, on = "street", when = function(f: any): boolean
            return f.a == nil and f.p.temper == "busy"
        end,
            ask = "Where are you going in such a hurry?", no = { "To work. I'm already late.", "My kid's school play starts in ten minutes." } },
        { id = "live", score = 10, on = "street", when = function(f: any): boolean
            return f.a == nil
        end,
            ask = "Do you live around {0}?", arg = function(_f: any): any
                return V.voice_place_name()
            end,
            no = { "Born and raised in {0}.", "Just visiting. I came for the beach." } },

        -- at a stop: what is known by now
        { id = "ran", score = 80, on = "stop", when = function(f: any): boolean
            return f.r.evaded == true
        end,
            ask = "Why did you run from me?", is = yes,
            yes = function(f: any): any
                return if f.r.warrant then "I can't go back to jail!" elseif f.r.stolen then "The car isn't mine, okay?"
                    elseif f.r.carry ~= nil or f.r.contraband ~= nil then "I panicked. I have something with me." else "I got scared. I'm sorry."
            end,
            lie = { "Run? I was just in a hurry.", "I didn't even see you!" } },
        { id = "stolen", score = 78, on = "car", when = function(f: any): boolean
            return f.r.plate_run == true and f.r.stolen == true
        end,
            ask = "This car is reported stolen. Explain that.", is = yes, yes = { "The keys were in it. I only borrowed it." },
            lie = { "That has to be a mistake." } },
        { id = "license", score = 60, on = "car", when = function(f: any): boolean
            return f.r.checked == true and f.r.license ~= "Valid"
        end,
            ask = "Why do you drive without a valid license?", no = { "I only drive to work and back.", "I hoped nobody would ask." } },
        { id = "registration", score = 55, on = "car", when = function(f: any): boolean
            return f.r.plate_run == true and f.r.registration ~= "Valid"
        end,
            ask = "Your registration is expired. Did you know?", no = { "Already? It was on my list.", "The letter must still be in the mail." } },
        { id = "damage", score = 50, on = "car", when = function(f: any): boolean
            return f.r.damaged == true
        end,
            ask = "What happened to your car?", is = kind("hitrun"), yes = { "I hit something and got scared." },
            lie = { "A deer. A really big deer." }, no = { "Somebody hit it in a parking lot." } },
        { id = "company", score = 35, on = "car", when = function(_f: any): boolean
            return #V.mates > 0
        end,
            ask = "Who is that with you?", no = { "My cousin. Don't believe a word.", "A friend. We just met, actually." } },
        -- at a stop: what they were called in for
        { id = "racing", score = 65, on = "car", when = kind("racing"), ask = "Who were you racing?", is = yes,
            yes = { "Some guy in a loud car. I was winning." }, lie = { "Racing? This car can't even go fast." } },
        { id = "roadrage", score = 65, on = "car", when = kind("roadrage"), ask = "What was the fight about?",
            no = { "They cut me off! Twice!", "They took my parking spot." } },
        { id = "wrongway", score = 65, on = "car", when = kind("wrongway"), ask = "Did you notice that everybody came towards you?",
            no = { "I thought they were all wrong.", "The map said so!" } },
        { id = "driveoff", score = 65, on = "car", when = kind("driveoff"), ask = "Did you forget to pay for your gas?", is = yes,
            yes = { "I did. I'm sorry, I'll go back." }, lie = { "I paid! In cash!" } },
        { id = "hitrun", score = 65, on = "car", when = kind("hitrun"), ask = "Did you hit another car back there?", is = yes,
            yes = { "I hit something and got scared." }, lie = { "That was a pothole." } },
        { id = "robbery", score = 65, on = "car", when = kind("robbery"), ask = "Where were you when the store was robbed?", is = yes,
            yes = { "Inside. I made a mistake." }, lie = { "At home. Asleep." } },
        { id = "disturbance", score = 65, on = "foot", when = kind("disturbance"), ask = "Who were you shouting at?", is = yes,
            yes = { "Everybody. It was a bad day." }, lie = { "I always talk this loud." } },
        { id = "suspicious", score = 65, on = "foot", when = kind("suspicious"), ask = "Why were you looking into those cars?",
            is = function(f: any): boolean
                return f.r.carry ~= nil or f.r.crime_arrest == true
            end,
            yes = { "I needed the money, okay?" }, lie = { "I was checking my hair in the window." },
            no = { "I can't find mine. They all look the same." } },
        { id = "weapon", score = 65, on = "foot", when = kind("weapon"), ask = "A caller saw you with a gun. Is that true?",
            is = function(f: any): boolean
                return f.r.carry ~= nil
            end,
            yes = { "Yes. It's in my pocket. I won't touch it." }, lie = { "A gun? That was my phone." }, no = { "It was a water gun!" } },
        { id = "dealing", score = 65, on = "foot", when = kind("dealing"), ask = "What was in that package?",
            is = function(f: any): boolean
                return f.r.carry ~= nil
            end,
            yes = { "Pills. But they are not mine." }, lie = { "Cookies. My grandma made them." }, no = { "Stickers. I collect them." } },
        { id = "trespass", score = 65, on = "foot", when = kind("trespass"), ask = "Do you know this is private property?",
            no = { "I was looking for a bathroom.", "The gate was open!" } },
    }
    local PRESS = { ask = "That doesn't add up. Try again.", truth = { "It's the truth. I swear." }, stays = { "Are you calling me a liar?" } }

    -- ---------------------------------------------------------------------
    -- What this person said so far: by record, it goes with them from the talk into a stop
    -- ---------------------------------------------------------------------
    local memory: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
    local function mind(r: any): any
        local m = memory[r]
        if m == nil then
            m = { said = {}, luck = {}, press = nil }
            memory[r] = m
        end
        return m
    end

    local function fill(text: string, a: any, b: any): string
        return (string.gsub(text, "{(%d)}", function(n: string): string
            return tostring(if n == "0" then a else b)
        end))
    end
    local function text_of(f: any, q: any, field: string): string
        local list = q[field]
        local text = if type(list) == "function" then list(f) else pick(list)
        if q.arg ~= nil and string.find(text, "{", 1, true) ~= nil then
            text = fill(text, q.arg(f))
        end
        return text
    end

    local function answer(f: any, q: any): string
        local m = mind(f.r)
        local guilty = q.is ~= nil and q.is(f)
        local lies = guilty and not f.r.honest
        m.said[q.id] = true
        m.press = if q.is ~= nil and not (guilty and f.r.honest) then { q = q, lies = lies } else nil
        if f.a ~= nil then
            f.a.asked = true -- the others can be told about it
        end
        if guilty and f.r.honest and f.r.crime ~= nil then
            f.r.crime_arrest = true -- admitted
        end
        return text_of(f, q, if lies then "lie" elseif guilty then "yes" else "no")
            .. (if lies and f.r.nervous then " (avoids eye contact)" else "")
    end
    local function pressed(f: any): string
        local m = mind(f.r)
        local was = m.press
        m.press = nil
        if not was.lies then
            return pick(PRESS.truth)
        elseif rand() < 0.5 then
            f.r.honest = true
            local text = answer(f, was.q)
            M.log("ask: " .. was.q.id .. ": pressed, tells the truth")
            return text
        end
        return pick(PRESS.stays) .. " (looks away)"
    end

    -- the best few for now: { { label, run = fn() -> answer } }
    function V.asks(f: any): { any }
        local m = mind(f.r)
        local fits: { any } = {}
        for _, q in QUESTIONS do
            local on = q.on == nil or q.on == f.on or q.on == "stop" and f.on ~= "street"
            if on and not m.said[q.id] and q.when(f) then
                m.luck[q.id] = m.luck[q.id] or rand() * 12 -- not the same order with everybody
                table.insert(fits, { q = q, w = q.score + m.luck[q.id] })
            end
        end
        table.sort(fits, function(a: any, b: any): boolean
            return a.w > b.w
        end)
        local out: { any } = {}
        if m.press ~= nil then
            table.insert(out, { label = PRESS.ask, run = function(): string
                return pressed(f)
            end })
        end
        for i = 1, math.min(#fits, C.ASK_MOST - #out) do
            local q = fits[i].q
            table.insert(out, { label = text_of(f, { ask = { q.ask }, arg = q.arg }, "ask"), run = function(): string
                return answer(f, q)
            end })
        end
        return out
    end

    -- in the street talk: up to three lines, chosen again after every answer
    for i = 1, C.ASK_MOST do
        V.topic("passerby", { name = "ask" .. i, order = 6 + i / 10, again = true, show = function(ctx: any): boolean
            if i == 1 then
                local h = ctx.p.h
                local a = if V.incident_actor ~= nil then V.incident_actor(h) else nil
                local quiet = V.incident_armed ~= nil and V.incident_armed(h) or V.incident_down ~= nil and V.incident_down(h)
                    or a ~= nil and a.def.side == 0
                ctx.asks = {} -- first: an error below must not leave the old ones
                if not quiet then
                    ctx.asks = V.asks({ on = "street", h = h, r = ctx.r, p = ctx.p, a = a, e = V.incident })
                end
            end
            return ctx.asks[i] ~= nil
        end,
            label = function(ctx: any): string
                return ctx.asks[i].label
            end,
            run = function(ctx: any)
                V.person_says(ctx.p, ctx.asks[i].run())
            end })
    end

    -- at a stop: on top of the fixed questions (leonida_dispatch/stoptalk)
    function V.ask_list(ctx: any): { any }
        local s = ctx.s
        local rows: { any } = {}
        for _, q in V.asks({ on = if s.foot then "foot" else "car", h = s.driver, r = ctx.r, kind = s.kind }) do
            table.insert(rows, { q.label, function()
                M.hint(string.upper(ctx.r.name), q.run(), 7)
            end })
        end
        return rows
    end
end

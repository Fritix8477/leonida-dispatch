-- Leonida Dispatch: other officers at work. No dispatch call: you come across them on patrol and can help, or drive on.
-- Data for the kit of leonida_dispatch/rue/incident (fields and actions are explained there), started as street events
-- (leonida_dispatch/rue/world). The last block lets you run into one of the normal calls before dispatch knows of it.

return function(M: any)
    local V: any = M.V
    local COFFEE, DRUNK, OUT, HIDE = 0x68AA60CB, 0x3F43F172, 0x25ABA0AF, 0xA1784D18
    local STRESSED, FILM = 0x151CCB19, 0x8DCC66AD -- poses, see leonida_dispatch/rue/life
    local K = V.kinds
    local CHECKED = V.add_kind({ id = "checked", title = "Stopped by an officer", on_foot = true, flee = 0, warrant = 0.4,
        arrest_chance = 0.8, crime = "suspicious" })
    local SIDEARM = { "pistol", "shotgun" }
    -- officers always have arms: their talk is only what the scene offers
    local function officers(from: number, to: number, along: number, side: number, topics: { any }?, more: any?): any
        local o: any = { role = "officer", n = { from, to }, who = "police", at = { along, side }, side = 0, arms = SIDEARM, topics = topics }
        for k, v in more or {} do
            o[k] = v
        end
        return o
    end
    local function cruiser(along: number): any
        return { role = "cruiser", model = "police", along = along, side = 2 }
    end

    local SCENES: { any } = {
        { id = "copstop", title = "Officer on a traffic stop", prio = 1, weight = 1.4,
            incident = { road = true, goal = "See if the officer needs a hand.", win = "The officer thanks you for the help.",
                cars = { cruiser(3), { role = "car", model = "civil", along = 13, side = 2 } },
                cast = {
                    officers(1, 1, 9, -1, {
                        { label = "Need a hand?", says = { "Something is off with this one. Stay close.", "Maybe. Too many excuses for one license." } },
                        { label = "I'll take it from here.", says = "All yours. Thanks!", good = { "hold:driver" } },
                        { label = "Looks like you have it under control.", says = "Always. Stay safe out there.", good = { "away:driver", "over" } },
                    }),
                    { role = "driver", who = "man", at = { 12, -1 }, side = 1, arms = { "pistol" }, pose = STRESSED, kind = CHECKED, bad = true },
                },
                turns = {
                    { w = 4, after = 45, text = "The officer lets the driver go.", act = { "away:driver", "over" } },
                    { w = 3, near = 14, text = "The driver runs! The officer is right behind.", act = { "run:driver", "pursue:officer>driver" } },
                    { w = 2, near = 10, text = "The driver loses it and attacks you!", act = { "fists:driver" } },
                    { w = 2, near = 20, text = "The driver pulls a gun on the officer!", act = { "fight" } },
                } } },
        { id = "copchase", title = "Officer in a foot chase", prio = 2, weight = 1.4,
            incident = { goal = "Help the officer catch the runner.", win = "Got them. The officer owes you a coffee.",
                cast = {
                    officers(1, 1, 5, 0, nil, { to = "runner" }),
                    { role = "runner", who = "man", at = { 13, 0 }, pose = STRESSED, kind = K.inc_thief, bad = true },
                },
                turns = {
                    { w = 6, near = 45, text = "The officer is chasing somebody!", act = { "run:runner", "pursue:officer>runner" } },
                    { w = 2, near = 30, text = "Out of breath. The runner gives up.", act = { "hold:runner" } },
                    { w = 2, near = 20, text = "The runner turns around and attacks!", act = { "fists:runner" } },
                } } },
        { id = "copdrunk", title = "Officers and a drunk", prio = 1, weight = 1.2,
            incident = { goal = "See if the officers need a hand.", win = "The street is quiet again.",
                cast = {
                    officers(2, 2, 9, 0, {
                        { label = "What's going on here?", says = { "This one tried to order tacos at the bank.", "He thinks I'm his ex-wife." } },
                        { label = "I'll take it from here.", says = "All yours. Thanks!", good = { "hold:drunk" } },
                    }),
                    { role = "drunk", who = "man", at = { 13, 0 }, pose = DRUNK, kind = K.inc_brawler, bad = true, topics = {
                        { label = "Sleep it off at home.", says = "Home? I live in the moment!", p = 0.6, good = { "away:drunk", "solve" },
                            bad = { "fists:drunk" } } } },
                    { role = "witness", n = { 1, 3 }, who = "anyone", at = { 17, -3 }, lines = { "Best show in town. And it's free!" } },
                },
                turns = {
                    { w = 4, after = 60, text = "The officers take care of the drunk.", act = { "away:drunk", "over" } },
                    { w = 3, near = 7, text = "The drunk swings at you!", act = { "fists:drunk" } },
                    { w = 2, near = 9, text = "The drunk suddenly runs!", act = { "run:drunk", "pursue:officer>drunk" } },
                } } },
        { id = "copshots", title = "Officer under fire", prio = 3, weight = 0.7, night = 1.5,
            incident = { road = true, goal = "Help the officer. Stop the shooters.", win = "The officer is safe, thanks to you.",
                cars = { cruiser(4), { role = "car", model = "civil", along = 24, side = 2, turn = 1.2 } },
                cast = {
                    officers(1, 2, 2, 0, nil, { shows = "pistol" }),
                    { role = "gang", n = { 2, 3 }, who = "gang1", at = { 26, 0 }, side = 1, arms = { "pistol", "smg" }, shows = "pistol", kind = K.inc_gang,
                        bad = true, on_player = true },
                },
                turns = { { near = 80, text = "Shots fired! The officer is pinned down!", act = { "fight" } } } } },
        { id = "copbreak", title = "Officers on a break", prio = 1, weight = 1.2,
            incident = { goal = "Say hello to your colleagues.", win = "Good tip. Your colleagues had a sharp eye.",
                cars = { cruiser(8) },
                cast = {
                    officers(2, 2, 12, -1, {
                        { label = "Anything going on?", says = { "Quiet. Too quiet.", "Somebody stole a pelican. We let that one go." } },
                        { label = "Got a tip for me?", says = "Yes. Somebody suspicious is hanging around here.", good = { "chase:suspicious" } },
                        { label = "Enjoy your coffee.", says = "Want one? It's terrible.", good = { "over" } },
                    }, { pose = COFFEE }),
                },
                turns = { { after = 120, text = "Your colleagues get back to work.", act = { "over" } } } } },
        { id = "copsearch", title = "Officers searching the area", prio = 2, weight = 1.2, night = 1.4,
            incident = { goal = "Help the officers find a burglar.", win = "The burglar is caught.",
                cast = {
                    officers(2, 2, 8, 0, {
                        { label = "Who are you looking for?", says = { "Dark clothes, bad attitude. Went that way.", "A burglar. He can't be far." } },
                    }, { to = "witness" }),
                    { role = "burglar", who = "man", at = { 26, 0 }, spread = 14, hidden = true, pose = HIDE, kind = K.inc_burglar, bad = true },
                    { role = "witness", n = { 1, 2 }, who = "anyone", at = { 14, -3 }, lines = { "Somebody jumped over the fence. Very elegant." } },
                },
                turns = {
                    { w = 5, near = 10, text = "There! The burglar runs!", act = { "run:burglar", "pursue:officer>burglar" } },
                    { w = 2, near = 8, text = "The burglar comes out with empty hands.", act = { "hold:burglar" } },
                    { w = 2, near = 7, text = "Somebody jumps out!", act = { "fists:burglar" } },
                } } },
        { id = "copcrowd", title = "Officer and an angry crowd", prio = 2, weight = 1.1,
            incident = { goal = "Calm the crowd down before it gets ugly.", win = "The crowd is gone. Nobody got hurt.",
                cast = {
                    officers(1, 1, 9, 0, {
                        { label = "What's going on here?", says = "I wrote one parking ticket. ONE." },
                    }),
                    { role = "leader", who = "man", at = { 12, 0 }, to = "officer", pose = STRESSED, kind = K.inc_brawler, bad = true, topics = {
                        { label = "What is the problem?", says = { "He gave my grandma a ticket!", "He parked on my hot dog stand!" } },
                        { label = "Everybody go home. Now.", says = "And if we don't?", p = 0.5, good = { "away:crowd", "away:leader", "solve" },
                            bad = { "turn" } } } },
                    { role = "crowd", n = { 2, 4 }, who = "anyone", at = { 15, 0 }, to = "officer", pose = FILM, lines = { "Shame! Shame!", "I don't even know why I'm angry." } },
                },
                turns = {
                    { w = 3, near = 5, text = "One of them snaps!", act = { "away:crowd", "fists:leader" } },
                    { w = 3, after = 80, text = "The crowd loses interest.", act = { "away:crowd", "away:leader", "over" } },
                } } },
        { id = "cophurt", title = "Injured officer", prio = 3, weight = 0.8,
            incident = { road = true, goal = "Check on the officer and get help.", win = "The officer will make it.",
                cars = { cruiser(5) },
                cast = {
                    { role = "hurt", who = "police", at = { 12, 0 }, side = 0, arms = SIDEARM, pose = OUT, keep_alive = true, topics = {
                        { label = "Stay with me. An ambulance is coming.", says = "Tell my cat I love her...", good = { "medic" } },
                        { label = "Who did this?", says = "A car. It hit me and just kept going.", good = { "chase:hitrun" } } } },
                    { role = "witness", n = { 1, 2 }, who = "anyone", at = { 9, -3 }, lines = { "The car didn't even brake!" } },
                } } },
    }
    for _, k in SCENES do
        k.hidden = true -- never offered by dispatch
        if V.run("scene " .. k.id, V.add_incident, k) then
            V.happening({ name = k.id, title = k.title, weight = k.weight, night = k.night, start = function(_e: any, me: string): boolean
                return V.come_across(me, k)
            end,
                tick = function(): string
                    return "the scene goes on by itself"
                end })
        else
            M.log("call left out: " .. k.id)
        end
    end

    -- calls that make sense without the radio
    local LIVE = { "holdup", "gangwar", "driveby", "drugdeal", "moneytruck", "party", "domestic", "brawl", "carjacking", "purse", "vandalism",
        "knife", "helpless", "cabfare" }
    V.happening({ name = "stumble", title = "You run into a call", weight = 3, start = function(_e: any, me: string): boolean
        local id = M.pick(LIVE)
        local kind = V.kind_by_id(id)
        return kind.id == id and V.come_across(me, kind)
    end,
        tick = function(): string
            return "the scene goes on by itself"
        end })
end

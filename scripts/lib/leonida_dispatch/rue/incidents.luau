-- Leonida Dispatch: the calls with people at a place, as data. Fields and actions: leonida_dispatch/rue/incident.
-- prio = Code 1 (calm) to 3 (lights and siren); weight, night, day, places: as in leonida_dispatch/missions/calls.

return function(M: any)
    local V: any = M.V

    local function kind(id: string, title: string, f: any): any
        f.id, f.title, f.on_foot = "inc_" .. id, title, true
        f.flee, f.warrant, f.contraband = f.flee or 0.1, f.warrant or 0.1, f.contraband or 0
        return f
    end
    local GUN = { text = "a loaded handgun", arrest = true }
    local LOOT = { text = "a bag full of stolen cash", arrest = true, theft = true }
    local ROBBER = kind("robber", "Armed robber", { warrant = 0.5, arrest_chance = 1, crime = "disturbance", carry_item = LOOT })
    local GANG = kind("gang", "Gang member", { warrant = 0.4, arrest_chance = 0.8, crime = "disturbance", carry_item = GUN })
    local DEALER = kind("dealer", "Drug dealer", { warrant = 0.4, arrest_chance = 1, crime = "suspicious",
        carry_item = { text = "several bags of pills", arrest = true } })
    local GUNMAN = kind("gunman", "Gunman", { warrant = 0.5, arrest_chance = 1, crime = "disturbance", carry_item = GUN })
    local GUEST = kind("guest", "Party guest", { arrest_chance = 0.2, crime = "drunk", drunk = true })
    local PARTNER = kind("partner", "Domestic dispute", { arrest_chance = 1, crime = "disturbance" })
    local BRAWLER = kind("brawler", "Brawler", { arrest_chance = 0.6, crime = "disturbance", drunk = true })
    local BURGLAR = kind("burglar", "Burglar", { warrant = 0.4, arrest_chance = 1, crime = "suspicious",
        carry_item = { text = "a crowbar and stolen jewelry", arrest = true, theft = true } })
    local THIEF = kind("thief", "Purse thief", { warrant = 0.3, arrest_chance = 1, crime = "theft",
        carry_item = { text = "a stolen purse", arrest = true, theft = true } })
    local VANDAL = kind("vandal", "Vandal", { arrest_chance = 0.7, crime = "disturbance",
        carry_item = { text = "a half empty spray can", arrest = false } })
    local KNIFE = kind("knife", "Person with a knife", { arrest_chance = 0.8, crime = "disturbance",
        carry_item = { text = "a kitchen knife", arrest = true } })
    local WANTED = kind("wanted", "Wanted person", { warrant = 1, arrest_chance = 1, crime = "suspicious" })
    local CHEAT = kind("cheat", "Unpaid cab ride", { arrest_chance = 0.4, crime = "disturbance", drunk = true })
    local ESCAPED = kind("escaped", "Escaped prisoner", { warrant = 1, arrest_chance = 1, crime = "suspicious" })

    -- the poses are named in the Library (catalog kind "scenariodef")
    local STRESSED, ARMS, CRY, FILM, SMOKE, DRINK = 0x151CCB19, 0x240964F6, 0x88755249, 0x8DCC66AD, 0xE6A22895, 0x3F43F172
    local DANCE, ROCK, OUT, HIDE = 0x554C8154, 0x2FA1F412, 0x25ABA0AF, 0xA1784D18

    -- calming somebody down with a weapon
    local function calm(snap: string): { any }
        return {
            { label = "Easy. Nobody has to get hurt.", says = { "Stay where you are!", "Don't come any closer!" }, trust = 1 },
            { label = "Tell me what happened.", says = { "They took everything from me!", "Nobody ever listens to me!" }, trust = 1 },
            { label = "What do you need right now?", says = { "I just want this to be over.", "I want to go home." }, trust = 1 },
            { label = "I will help you. You have my word.", says = { "Why should I believe a cop?", "You promise?" }, trust = 1 },
            { label = "Drop it now or I shoot!", says = "You leave me no choice!", p = 0.35, good = { "hold:self" }, bad = { snap } },
        }
    end
    local function bystanders(n: number, along: number, side: number, lines: { string }): any
        return { role = "witness", n = { 1, n }, who = "anyone", at = { along, side }, ask = "What did you see?", lines = lines }
    end

    for _, k: any in {
        -- second parts of other calls come first, those name them
        { id = "missing_found", title = "Missing person: search", prio = 2, hidden = true,
            brief = "Somebody saw an older man wandering around. Search the area.",
            incident = { goal = "Look for a confused older man and ask around.", win = "He is safe. The family is thankful.",
                cast = {
                    { role = "lost", who = "elder", at = { 20, 0 }, spread = 22, hidden = true, pose = STRESSED, topics = {
                        { label = "Your family is looking for you.", says = "Family? Oh! The milk!", p = 0.75, good = { "solve" },
                            bad = { "run:lost" } },
                        { label = "Do you know where you are?", says = { "On the moon, I suppose.", "Is this the bus to 1974?" } },
                        { label = "You look ill. I'll call an ambulance.", says = "That is very kind of you.", good = { "medic" } },
                    } },
                    bystanders(2, 8, -3, { "An old man? He walked past just now, talking to a pigeon.", "Yes, close by. He asked me for milk." }),
                } } },
        -- -----------------------------------------------------------------
        -- Shoot-outs
        -- -----------------------------------------------------------------
        { id = "bankrob", title = "Bank robbery", prio = 3, high_risk = true, weight = 0.9, day = 1.3, places = { "bank" },
            brief = "Bank robbery in progress near you. Several armed suspects inside.",
            incident = { road = true, front = true, goal = "Stop the robbers before they reach the getaway car.",
                win = "The robbers are off the street and the money is back.",
                cars = { { role = "getaway", model = "civil", along = 5, side = 8, turn = 1.4 },
                    { role = "cruiser", model = "police", along = -4, side = 5, turn = 1.2 },
                    { role = "cruiser", model = "police", along = -4, side = -5, turn = -1.2 } },
                cast = {
                    { role = "robber", n = { 3, 4 }, who = "man", at = { 13, 0 }, side = 1, arms = { "pistol", "smg", "shotgun" },
                        shows = "smg", on_player = true, kind = ROBBER, bad = true },
                    { role = "unit", n = { 2, 3 }, who = "police", at = { -7, 0 }, side = 0, arms = { "pistol", "shotgun" }, shows = "pistol" },
                    { role = "clerk", who = "clerk", at = { 12, -9 }, pose = CRY, ask = "How many are there?",
                        lines = { "They had masks and big guns!", "They emptied the whole vault!" } },
                },
                turns = {
                    { w = 8, near = 80, text = "They come out shooting!", act = { "fight" } },
                    { w = 1, near = 30, text = "They see you and drop their guns.", act = { "hold:robber" } },
                    { w = 2, near = 35, text = "They split up and run!", act = { "run:robber" } },
                    { w = 2, near = 60, text = "They grab the money and run to their car!", act = { "getaway:robber>getaway" } },
                },
                getaway = { act = "getaway:robber>getaway", left = 2, after = 45, chance = 0.6,
                    text = "They grab the money and run to their car!" } } },
        { id = "holdup", title = "Store holdup", prio = 3, high_risk = true, weight = 1.2, night = 1.6, places = { "shop", "gas", "loan" },
            brief = "Store robbery in progress near you. The robber is still there.",
            incident = { goal = "Talk the robber down or take them out.", win = "The robber is caught and the clerk is safe.",
                cast = {
                    { role = "robber", who = "man", at = { 14, 0 }, side = 1, arms = { "pistol", "shotgun" }, shows = "pistol",
                        kind = ROBBER, bad = true, reach = 14, yield_at = 2, snap = { "fight" }, topics = calm("fight") },
                    { role = "clerk", who = "clerk", at = { 16, 3 }, pose = CRY, keep_alive = true, ask = "Are you hurt?",
                        lines = { "I'm okay. Just get him!", "He wanted the cash and my lunch!" } },
                },
                turns = {
                    { w = 4, near = 40, text = "The robber opens fire!", act = { "fight" } },
                    { w = 3, near = 35, text = "The robber runs for it!", act = { "run:robber" } },
                    { w = 3, near = 12, text = "The robber raises both hands.", act = { "hold:robber" } },
                    { w = 3, after = 70, text = "The robber loses patience!", act = { "fight" } },
                } } },
        { id = "gangwar", title = "Gang shoot-out", prio = 3, high_risk = true, weight = 0.9, night = 1.8, places = { "bar", "auto", "gas", "yard" },
            brief = "Two gangs are shooting at each other near you. Use extreme caution.",
            incident = { road = true, goal = "End the gang fight. Stay behind cover.", win = "The gang fight is over.",
                cars = { { role = "car", model = "civil", along = 4, side = 1, turn = 1.4 },
                    { role = "car", model = "civil", along = 24, side = -1, turn = 1.7 } },
                cast = {
                    { role = "reds", n = { 3, 4 }, who = "gang1", at = { 1, 0 }, side = 1, arms = { "pistol", "smg" }, to = "blues", pose = STRESSED, kind = GANG,
                        bad = true },
                    { role = "blues", n = { 3, 4 }, who = "gang2", at = { 27, 0 }, side = 2, arms = { "pistol", "smg" }, pose = STRESSED, kind = GANG,
                        bad = true, on_player = true },
                },
                turns = {
                    { w = 6, begin = true, text = "The first shots are falling!", act = { "fight" } },
                    { w = 2, near = 25, text = "They were only shouting. Your lights end it: one gang runs.", act = { "run:reds", "away:blues" } },
                    { w = 2, near = 30, text = "Fists fly!", act = { "brawl:reds>blues" } },
                } } },
        { id = "driveby", title = "Drive-by shooting", prio = 3, high_risk = true, weight = 1, night = 1.6, places = { "bar", "shop", "gas", "home" },
            brief = "Shots fired from a moving car near you. People are running.",
            incident = { road = true, goal = "Ask the witnesses, then find the car.", win = "The shooters are off the street.",
                cast = {
                    { role = "victim", who = "gang1", at = { 12, -3 }, pose = STRESSED, ask = "Who shot at you?",
                        lines = { "I didn't see anything. Nothing!", "I tripped. That's my story." } },
                    { role = "witness", n = { 1, 2 }, who = "anyone", at = { 16, -5 }, pose = CRY, topics = {
                        { label = "Which way did the car go?", says = "That way! They are still circling the block!",
                            good = { "chase:shooter" } } } },
                },
                turns = {
                    { w = 5, after = 12, text = "The car comes back for a second round!", act = { "chase:shooter" } },
                    { w = 3, talk = true, text = "Dispatch has found the car!", act = { "chase:shooter" } },
                    { w = 2, after = 25, text = "Another patrol stopped the car.", act = { "solve" } },
                } } },
        { id = "drugdeal", title = "Drug deal gone wrong", prio = 3, high_risk = true, weight = 1, night = 1.6, places = { "yard", "auto", "gas" },
            brief = "A drug deal went wrong near you. The buyers and the sellers pulled guns.",
            incident = { road = true, evidence = "Secure the drugs in their car.", goal = "Stop both sides and secure the drugs.", win = "The drugs and the dealers are off the street.",
                cars = { { role = "car", model = "civil", along = 10, side = 3, turn = 0.6 } },
                cast = {
                    { role = "seller", n = { 2, 3 }, who = "gang1", at = { 9, -1 }, side = 1, arms = { "pistol", "smg" }, pose = ARMS, kind = DEALER,
                        bad = true },
                    { role = "buyer", n = { 1, 3 }, who = "man", at = { 15, 0 }, side = 2, arms = { "pistol" }, to = "seller", pose = STRESSED, kind = DEALER,
                        bad = true },
                },
                turns = {
                    { w = 5, begin = true, text = "Somebody lost their nerves. Shots!", act = { "fight" } },
                    { w = 3, near = 35, text = "Cops! Everybody runs!", act = { "run:seller", "run:buyer" } },
                    { w = 2, near = 25, text = "The buyers give up, the sellers do not.", act = { "hold:buyer", "gun:seller" } },
                } } },
        { id = "barricade", title = "Barricaded gunman", prio = 3, high_risk = true, weight = 0.9, places = { "home", "shop", "bank", "loan" },
            brief = "A gunman has barricaded himself near you. Officers are on scene.",
            incident = { road = true, goal = "Talk to the gunman from a distance, or go in.", win = "The gunman is in custody.",
                cars = { { role = "cruiser", model = "police", along = 6, side = 2, turn = 1.2 },
                    { role = "cover", model = "civil", along = 25, side = 0, turn = 1.5 } },
                cast = {
                    { role = "gunman", who = "man", at = { 28, 0 }, side = 1, arms = { "rifle", "shotgun" }, shows = "shotgun",
                        kind = GUNMAN, bad = true, nerves = false, reach = 26, yield_at = 3, snap = { "fight" }, topics = calm("fight") },
                    { role = "officer", n = { 1, 2 }, who = "police", at = { 4, 1 }, side = 0, arms = { "pistol" }, shows = "pistol" },
                },
                turns = {
                    { w = 3, near = 13, text = "You are too close. He shoots!", act = { "fight" } },
                    { w = 2, after = 100, text = "The gunman loses patience!", act = { "fight" } },
                    { w = 2, after = 60, text = "He is worn out and throws the gun away.", act = { "hold:gunman" } },
                } } },
        { id = "hostage", title = "Hostage situation", prio = 3, high_risk = true, weight = 0.8, places = { "shop", "bank", "loan", "gas" },
            brief = "A man is holding a hostage near you. Keep your distance and talk to him.",
            incident = { road = true, front = true, goal = "Talk to him before his patience runs out. Keep your distance.",
                saved = "The hostage is free. Now stop the gunman.", win = "The hostage is free.",
                cars = { { role = "car", model = "civil", along = 6, side = 9, turn = 1.4 },
                    { role = "cruiser", model = "police", along = -4, side = 5, turn = 1.2 },
                    { role = "cruiser", model = "police", along = -4, side = -5, turn = -1.2 } },
                cast = {
                    { role = "taker", who = "man", at = { 12, 0 }, side = 1, arms = { "pistol" }, shows = "pistol", kind = GUNMAN,
                        bad = true, nerves = false, aims = "hostage", reach = 24, yield_at = 3, snap = { "fight" }, topics = {
                        { label = "Easy. Nobody has to get hurt.", says = { "Stay where you are!", "Don't come any closer!" }, trust = 1 },
                        { label = "What do you want?", trust = 1,
                            says = { "A car! And nobody follows me!", "I want the money they owe me!", "I want to talk to my brother!" } },
                        { label = "I will help you. You have my word.", says = { "Why should I believe a cop?", "You promise?" }, trust = 1 },
                        { label = "Let her go. Show me that you mean it.", p = 0.5, nerve = 15, says = "Fine. Go! Run!",
                            no = "No way! She stays right here!", good = { "away:hostage" } },
                        { label = "Take the car over there and leave her here.", p = 0.65, nerve = 20,
                            says = "Nobody follows me, understood?", no = "Do you think I'm stupid?",
                            good = { "away:hostage", "getaway:taker>car" } },
                        { label = "Drop it now or I shoot!", says = "You leave me no choice!", p = 0.35, good = { "hold:self" },
                            bad = { "fight" } },
                    } },
                    { role = "hostage", who = "woman", at = { 12, 2 }, pose = CRY, keep_alive = true, ask = "Are you okay?",
                        lines = { "Please, just do what he says!", "I want to see my kids!" } },
                    { role = "officer", n = { 2, 3 }, who = "police", at = { -7, 0 }, side = 0, arms = { "pistol", "shotgun" }, shows = "pistol",
                        aims = "taker", topics = {
                        { label = "What's the situation?", says = { "One man, one gun, one hostage. He gets more nervous every minute.",
                            "He wants a car. If you get too close, he shoots." } },
                        { label = "Hold your fire and give him some room.", says = "Copy. Nobody shoots.", good = { "calm" } },
                        { label = "We go in. Now!", says = "Copy! Go, go, go!", p = 0.4, good = { "hold:taker" }, bad = { "fight" } },
                    } },
                    { role = "family", who = "anyone", at = { -10, -4 }, pose = STRESSED, topics = {
                        { label = "Who is in there?", says = { "My sister! She only wanted to buy milk!", "My best friend! Please, do something!" } },
                        { label = "Do you know the man?", says = "He used to work here. They fired him last week.", good = { "trust:taker" } },
                    } },
                },
                tension = { role = "taker", s = 130 },
                turns = {
                    { w = 4, tense = true, text = "He panics!", act = { "fight" } },
                    { w = 3, tense = true, text = "He pushes her away and runs to a car!", act = { "away:hostage", "getaway:taker>car" } },
                    { w = 2, tense = true, text = "He lets the hostage go.", act = { "away:hostage" } },
                    { w = 2, tense = true, text = "He gives up.", act = { "hold:taker" } },
                    { w = 2, tense = true, text = "He makes a run for it!", act = { "run:taker" } },
                } } },
        { id = "moneytruck", title = "Armored truck robbery", prio = 3, high_risk = true, weight = 0.8, day = 1.3, places = { "bank", "loan", "shop" },
            brief = "An armored truck is under attack near you. Heavily armed suspects.",
            incident = { road = true, goal = "Protect the truck crew and stop the attackers.", win = "The money and the crew are safe.",
                cars = { { role = "truck", model = "BD6121AD56729DC4", along = 12, side = 1, turn = 0.1 },
                    { role = "van", model = "civil", along = 24, side = 0, turn = 1.4 } },
                cast = {
                    { role = "attacker", n = { 3, 5 }, who = "gang1", at = { 22, -2 }, side = 1, arms = { "rifle", "smg", "shotgun" },
                        shows = "smg", to = "crew", on_player = true, kind = ROBBER, bad = true },
                    { role = "crew", n = { 1, 2 }, who = "trucker", at = { 7, 2 }, side = 0, arms = { "pistol" }, pose = STRESSED },
                },
                turns = {
                    { w = 6, begin = true, text = "The attackers open fire!", act = { "fight" } },
                    { w = 2, near = 60, text = "They grab the money and run to their car!", act = { "getaway:attacker>van" } },
                    { w = 1, near = 40, text = "They grab a bag and scatter!", act = { "run:attacker" } },
                },
                getaway = { act = "getaway:attacker>van", left = 2, after = 35, chance = 0.75,
                    text = "They grab the money and run to their car!" } } },
        { id = "ambush", title = "Noise complaint", prio = 1, weight = 0.7, night = 1.5, places = { "home", "yard", "auto" },
            brief = "Somebody complains about loud noise near you. Nothing special.",
            incident = { road = true, goal = "Have a look around.", win = "You walked into a trap and walked out again.",
                cars = { { role = "car", model = "civil", along = 18, side = 2, turn = 1.3 } },
                cast = {
                    { role = "bait", who = "woman", at = { 12, 0 }, pose = SMOKE, ask = "What is going on here?",
                        lines = { "Over here, officer. Come closer.", "It's right behind that car." } },
                    { role = "ambusher", n = { 2, 4 }, who = "gang1", at = { 24, 1 }, side = 1, arms = { "pistol", "smg" }, kind = GANG,
                        bad = true, on_player = true, hidden = true },
                },
                turns = {
                    { w = 5, near = 14, text = "It's a trap!", act = { "fight" } },
                    { w = 3, talk = true, text = "It's a trap!", act = { "fight" } },
                    { w = 2, near = 14, text = "They wanted an easy target. You are not one.", act = { "run:ambusher" } },
                } } },
        { id = "rampage", title = "Heavily armed gunman", prio = 3, high_risk = true, weight = 0.7, places = { "shop", "bank", "gym", "food" },
            brief = "A heavily armed man is walking the street near you. Backup is with you.",
            incident = { road = true, goal = "Stop the gunman together with your backup.", win = "The gunman is stopped.",
                cars = { { role = "cruiser", model = "police", along = 3, side = 2, turn = 1.0 } },
                cast = {
                    { role = "gunman", who = "man", at = { 30, 0 }, side = 1, arms = { "rifle" }, shows = "rifle", kind = GUNMAN,
                        bad = true, nerves = false, on_player = true },
                    { role = "officer", n = { 2, 2 }, who = "swat", at = { 2, 0 }, side = 0, arms = { "rifle", "smg" }, shows = "smg" },
                },
                turns = {
                    { w = 6, near = 80, text = "He sees you and fires!", act = { "fight" } },
                    { w = 1, near = 30, text = "He puts the rifle down and kneels.", act = { "hold:gunman" } },
                    { w = 2, near = 35, text = "He runs!", act = { "run:gunman" } },
                } } },
        { id = "raid", title = "Gang hideout raid", prio = 2, high_risk = true, weight = 0.8, places = { "yard" },
            brief = "We have a warrant for a gang hideout near you. A team is waiting for you.",
            incident = { road = true, goal = "Lead the raid. The team follows you.", win = "The hideout is cleared.",
                cars = { { role = "cruiser", model = "police", along = 1, side = 2, turn = 0.5 },
                    { role = "car", model = "civil", along = 26, side = 2, turn = 1.2 } },
                cast = {
                    { role = "gang", n = { 3, 6 }, who = "gang1", at = { 26, -1 }, side = 1, arms = { "pistol", "smg", "shotgun" },
                        kind = GANG, bad = true },
                    { role = "officer", n = { 2, 2 }, who = "swat", at = { 3, -1 }, side = 0, arms = { "smg", "shotgun" }, shows = "smg" },
                },
                turns = {
                    { w = 5, near = 45, text = "They will not come quietly!", act = { "fight" } },
                    { w = 3, near = 22, text = "Police, warrant! They all give up.", act = { "hold:gang" } },
                    { w = 3, near = 25, text = "They jump up and run!", act = { "run:gang" } },
                } } },
        -- -----------------------------------------------------------------
        -- Everyday calls
        -- -----------------------------------------------------------------
        { id = "party", title = "Loud party", prio = 1, weight = 1.3, night = 2.2, day = 0.6, places = { "home", "bar" },
            brief = "Neighbors complain about a loud party near you.",
            incident = { goal = "Get the party to calm down.", win = "It is quiet again.",
                cast = {
                    { role = "host", who = "party", at = { 12, 0 }, pose = DANCE, kind = GUEST, topics = {
                        { label = "Turn the music down, please.", says = { "Sure, sorry about that.", "Fine. Party's over, people!" },
                            p = 0.6, good = { "solve" }, bad = { "turn" } },
                        { label = "Party's over. Everybody go home.", says = "You can't be serious!", p = 0.45,
                            good = { "away:guest", "solve" }, bad = { "turn" } },
                        { label = "Whose party is this, anyway?", says = { "It's my hamster's birthday.", "I thought it was yours!" } },
                    } },
                    { role = "guest", n = { 2, 4 }, who = "party", at = { 15, 1 }, pose = ROCK, kind = GUEST, ask = "How much did you drink?",
                        lines = { "Two beers. Buckets. Two buckets.", "Officer, dance with us!" } },
                    { role = "neighbor", who = "elder", at = { 7, -5 }, pose = ARMS, ask = "Did you call us?",
                        lines = { "Every single night! I need my sleep!", "In my day we partied in silence." } },
                },
                turns = {
                    { w = 3, after = 60, text = "The guests get angry!", act = { "fists:host", "brawl:guest>neighbor" } },
                    { w = 3, after = 60, text = "One of the guests throws a punch!", act = { "fists:host" } },
                    { w = 3, after = 45, text = "The host has seen enough blue lights and ends the party.", act = { "away:guest", "solve" } },
                } } },
        { id = "domestic", title = "Domestic dispute", prio = 2, city = true, weight = 1.3, night = 1.4, places = { "home" },
            brief = "A couple is having a loud fight near you. A neighbor heard threats.",
            incident = { goal = "Question both. One of them is lying.", win = "The right person was taken away.",
                cast = {
                    { role = "man", who = "man", at = { 12, -2 }, pose = STRESSED, kind = PARTNER, suspect = true, clue = "It was him. He pushed her.",
                        ask = "What is your side of the story?", lines = { "She threw a plate at me. Look at my arm!" },
                        lies = { "I was not even home. I mean, I was asleep." }, topics = {
                            { label = "I'm taking you in for this.", act = "judge" } } },
                    { role = "woman", who = "woman", at = { 12, 3 }, to = "man", pose = ARMS, kind = PARTNER, suspect = true, clue = "It was her. She hit him.",
                        ask = "What is your side of the story?", lines = { "He pushed me against the wall. He always does." },
                        lies = { "I fell. No, he fell. We both fell." }, topics = {
                            { label = "I'm taking you in for this.", act = "judge" } } },
                    { role = "neighbor", who = "elder", at = { 6, -6 }, pose = ARMS, topics = {
                        { label = "What did you hear?", says = "@clue" } } },
                },
                turns = {
                    { w = 3, after = 40, text = "One of them loses it!", act = { "fists:culprit" } },
                    { w = 2, talk = true, text = "Somebody makes a run for it!", act = { "run:culprit" } },
                    { w = 1, after = 600, act = {} },
                } } },
        { id = "missing", title = "Missing person", prio = 2, weight = 1.1, day = 1.4, places = { "home" },
            brief = "A family reports a missing person near you. Talk to them first.",
            incident = { goal = "Ask the family what happened.",
                cast = {
                    { role = "family", who = "woman", at = { 12, 0 }, pose = CRY, topics = {
                        { label = "What does he look like?", says = "An older man, very confused. He forgets where he lives." },
                        { label = "When did you last see him?", says = "An hour ago. He went out for milk. We have milk!" },
                        { label = "Where could he be?", says = "He loves long walks. Please hurry!", good = { "next:missing_found" } },
                    } },
                },
                turns = {
                    { w = 1, after = 8, text = "The phone rings: he is back home, asleep in the garden.", act = { "solve" } },
                    { w = 6, after = 600, act = {} },
                } } },
        { id = "brawl", title = "Street fight", prio = 2, city = true, weight = 1.3, night = 1.8, places = { "bar", "gas", "gym", "food", "home", "shop" },
            brief = "Several people are fighting near you.",
            incident = { goal = "Break up the fight.", win = "The fight is over.", begin = { "brawl:first>second" },
                cast = {
                    { role = "first", who = "man", at = { 12, -1 }, kind = BRAWLER, bad = true, topics = {
                        { label = "Break it up! Now!", says = "He started it!", p = 0.6, good = { "apart", "hold:self" }, bad = { "fists:self" } },
                        { label = "Shake hands and go home.", says = "Fine. This time.", p = 0.5, good = { "apart", "solve" },
                            bad = { "fists:self" } } } },
                    { role = "second", n = { 1, 2 }, who = "man", at = { 14, 1 }, kind = BRAWLER, bad = true, topics = {
                        { label = "Break it up! Now!", says = "He looked at my truck!", p = 0.6, good = { "apart", "hold:self" },
                            bad = { "fists:self" } },
                        { label = "Shake hands and go home.", says = "He still owes me a taco.", p = 0.5, good = { "apart", "solve" },
                            bad = { "fists:self" } } } },
                    { role = "crowd", n = { 1, 2 }, who = "anyone", at = { 8, 5 }, pose = FILM, ask = "What did you see?",
                        lines = { "Shh, I'm live!", "Best Tuesday ever." } },
                },
                turns = {
                    { w = 7, after = 75, text = "Out of breath. They stop fighting.", act = { "apart", "hold:first", "hold:second" } },
                    { w = 3, near = 6, text = "One of them runs!", act = { "apart", "run:first", "hold:second" } },
                    { w = 1, near = 3, text = "Now they are both against you!", act = { "apart", "fists:first", "fists:second" } },
                } } },
        { id = "alarm", title = "Burglar alarm", prio = 2, city = true, weight = 1.3, night = 1.6, places = { "shop", "bank", "loan", "auto", "yard", "home" },
            brief = "A burglar alarm went off near you.",
            incident = { goal = "Check the area around the building.", win = "The burglar is caught.",
                cast = {
                    { role = "guard", who = "guard", at = { 10, 0 }, pose = ARMS, topics = {
                        { label = "Is somebody inside?", says = "I heard a noise at the back. I'm not paid enough for that." },
                        { label = "Could it be a false alarm?", says = "It's always the cat.", p = 0.3, good = { "away:burglar", "close" },
                            bad = { "turn" } } } },
                    { role = "burglar", n = { 1, 2 }, chance = 0.65, who = "man", at = { 24, 4 }, spread = 10, hidden = true, pose = HIDE, kind = BURGLAR,
                        bad = true, yield_at = 1 },
                },
                turns = {
                    { w = 4, near = 9, text = "Somebody is hiding here!", act = { "run:burglar" } },
                    { w = 2, near = 7, text = "Somebody jumps out!", act = { "fists:burglar" } },
                    { w = 3, near = 7, text = "The burglar is caught red-handed.", act = { "hold:burglar" } },
                },
                empty = "False alarm. It was the cat." } },
        { id = "homeinvasion", title = "Home invasion", prio = 3, high_risk = true, weight = 1, night = 1.8, places = { "home" },
            brief = "Armed men broke into a home near you while the family was there.",
            incident = { goal = "Protect the family and stop the intruders.", win = "The family is safe.",
                cast = {
                    { role = "intruder", n = { 1, 3 }, who = "man", at = { 20, 1 }, side = 1, arms = { "pistol", "shotgun" }, shows = "pistol", to = "family", kind = BURGLAR,
                        bad = true },
                    { role = "family", n = { 1, 2 }, who = "anyone", at = { 9, -4 }, pose = CRY, keep_alive = true, ask = "Are you hurt?",
                        lines = { "They are still here! With guns!", "They even took the toaster!" } },
                },
                turns = {
                    { w = 5, near = 40, text = "They shoot their way out!", act = { "fight" } },
                    { w = 3, near = 40, text = "They drop the loot and run!", act = { "run:intruder" } },
                    { w = 2, near = 15, text = "They give up at once.", act = { "hold:intruder" } },
                } } },
        { id = "carjacking", title = "Carjacking", prio = 3, weight = 1.2, night = 1.3, places = { "gas", "shop", "food", "auto" },
            brief = "A driver was forced out of the car near you.",
            incident = { road = true, goal = "Talk to the victim, then find the car.", win = "The carjacker is caught.",
                cast = {
                    { role = "victim", who = "anyone", at = { 12, -3 }, pose = STRESSED, topics = {
                        { label = "Which way did they go?", says = "Down that road! My sandwich is still in there!",
                            good = { "chase:stolen" } },
                        { label = "Did they have a weapon?", says = { "A gun. Or a banana. It was dark!", "Yes, a small black one." } },
                        { label = "Are you hurt?", says = "Only my pride." },
                    } },
                },
                turns = {
                    { w = 2, after = 20, text = "The thief comes back: the car ran out of gas.", act = { "chase:pursuit" } },
                    { w = 1, talk = true, text = "It was a mix-up: a friend borrowed the car.", act = { "close" } },
                    { w = 6, after = 40, text = "A patrol saw the car near by.", act = { "chase:stolen" } },
                } } },
        { id = "purse", title = "Purse snatching", prio = 2, city = true, weight = 1.4, day = 1.4, places = { "shop", "bank", "gas", "food" },
            brief = "A thief grabbed a purse near you and is still close.",
            incident = { goal = "Catch the thief on foot.", win = "The purse is back with its owner.",
                cast = {
                    { role = "victim", who = "woman", at = { 9, -2 }, pose = STRESSED, ask = "What did he take?",
                        lines = { "My purse! With my good lipstick!", "He went right there! Run!" } },
                    { role = "thief", who = "man", at = { 24, 1 }, pose = HIDE, kind = THIEF, bad = true },
                },
                turns = {
                    { w = 6, near = 50, text = "There he is, and he runs!", act = { "run:thief" } },
                    { w = 2, near = 12, text = "He turns around and swings at you!", act = { "fists:thief" } },
                    { w = 2, near = 12, text = "He is out of breath and gives up.", act = { "hold:thief" } },
                } } },
        { id = "vandalism", title = "Vandalism", prio = 1, weight = 1.2, night = 1.4, places = { "shop", "auto", "yard", "loan" },
            brief = "Somebody sprayed a wall near you. The culprit may still be there.",
            incident = { goal = "Find out which of them did it.", win = "The culprit is caught.",
                cast = {
                    { role = "owner", who = "clerk", at = { 8, -1 }, pose = ARMS, topics = {
                        { label = "Did you see who it was?", says = "@clue" },
                        { label = "What did they paint?", says = "A flamingo. A bad one!" } } },
                    { role = "guy", who = "man", at = { 14, -3 }, pose = SMOKE, kind = VANDAL, suspect = true,
                        clue = "I only saw it was a man, younger than me.", ask = "What are you doing here?",
                        lines = { "Waiting for my bus.", "I just like walls." }, lies = { "Paint? What paint? My hands are always blue." },
                        topics = { { label = "It was you. You're coming with me.", act = "judge" } } },
                    { role = "girl", who = "woman", at = { 16, 1 }, pose = FILM, kind = VANDAL, suspect = true,
                        clue = "It was a woman, I'm sure of that.", ask = "What are you doing here?",
                        lines = { "Filming it. This is art!", "My lunch break." }, lies = { "I never paint flamingos. How do I know it's a flamingo?" },
                        topics = { { label = "It was you. You're coming with me.", act = "judge" } } },
                    { role = "senior", who = "elder", at = { 14, 5 }, pose = ARMS, kind = VANDAL, suspect = true,
                        clue = "You won't believe it: it was the old one!", ask = "What are you doing here?",
                        lines = { "Standing. At my age that's a hobby.", "The youth of today, terrible." },
                        lies = { "I have been an artist for sixty years. Oops." },
                        topics = { { label = "It was you. You're coming with me.", act = "judge" } } },
                },
                turns = {
                    { w = 3, talk = true, text = "Somebody makes a run for it!", act = { "run:culprit" } },
                    { w = 1, after = 600, act = {} },
                } } },
        { id = "knife", title = "Person with a knife", prio = 3, weight = 1.1, night = 1.3, places = { "shop", "bar", "gas", "food", "home" },
            brief = "A person is waving a knife around near you.",
            incident = { goal = "Calm them down, or use the taser.", win = "Nobody got hurt.",
                cast = {
                    { role = "person", who = "anyone", at = { 15, 0 }, shows = "knife", kind = KNIFE, bad = true, reach = 10, yield_at = 3,
                        snap = { "fists:self" }, topics = calm("fists:self") },
                    bystanders(2, 6, -5, { "They just started screaming!", "It's only a butter knife, but still!" }),
                },
                turns = {
                    { w = 3, near = 5, text = "Too close! They attack!", act = { "fists:person" } },
                    { w = 2, after = 60, text = "The knife falls to the ground.", act = { "hold:person" } },
                    { w = 2, after = 70, text = "They run away with the knife!", act = { "run:person" } },
                } } },
        { id = "helpless", title = "Person down", prio = 2, city = true, weight = 1.2, places = { "shop", "bar", "gas", "food", "bank" },
            brief = "A person is lying on the ground near you and does not move.",
            incident = { goal = "Check on the person and get help.", win = "The person gets help.",
                cast = {
                    { role = "patient", who = "homeless", at = { 12, 0 }, pose = OUT, keep_alive = true, topics = {
                        { label = "Can you hear me?", says = { "Mmmh... five more minutes.", "Who turned off the sun?" } },
                        { label = "Did you take anything?", says = "Just the red ones. And the blue ones." },
                        { label = "Stay with me. An ambulance is coming.", says = "Thank you...", good = { "medic" } },
                        { label = "Are you just sleeping here?", says = "It was a good bench until you came.", p = 0.4, good = { "close" } },
                    } },
                    bystanders(2, 8, 4, { "I thought it was a statue.", "I shook them, but nothing happened." }),
                },
                turns = {
                    { w = 1, near = 6, text = "They jump up, completely confused!", act = { "fists:patient" } },
                    { w = 1, after = 600, act = {} },
                } } },
        { id = "wantedtip", title = "Tip: wanted person", prio = 2, weight = 1.2, places = { "shop", "bar", "gas", "gym", "food", "home" },
            brief = "A caller thinks a wanted person is standing near you. It may be a mistake.",
            incident = { goal = "Find out if this is the wanted person.", win = "You made the right decision.", innocent = 0.45,
                cast = {
                    { role = "person", who = "anyone", at = { 14, 0 }, pose = SMOKE, kind = WANTED, suspect = true, topics = {
                        { label = "What is your name?", says = "Like it says on my ID. See?", lie = "Uh... John. John... Street." },
                        { label = "When is your birthday?", says = "Next month. Are you bringing cake?", lie = "In... summer? Winter. Definitely one of them." },
                        { label = "You are under arrest.", act = "judge" },
                        { label = "My mistake. Have a good day.", act = "clear" } } },
                    bystanders(1, 6, -5, { "That face is on every poster!", "Is there a reward?" }),
                },
                turns = {
                    { w = 3, near = 8, act = { "run:culprit" } },
                    { w = 1, near = 8, act = { "gun:culprit" } },
                    { w = 1, after = 600, act = {} },
                } } },
        { id = "cabfare", title = "Cab fare dispute", prio = 1, weight = 1.2, night = 1.5, places = { "bar", "shop", "home", "food" },
            brief = "A cab driver and a passenger are arguing about the fare near you.",
            incident = { goal = "Settle the argument.", win = "Both sides are happy. More or less.",
                cast = {
                    { role = "driver", who = "man", at = { 12, -2 }, pose = STRESSED, topics = {
                        { label = "What happened?", says = "Forty dollars! And the passenger says the ride was too bumpy!" },
                        { label = "Can you meet in the middle?", says = "Fine. Half. But no more discounts!", p = 0.6, good = { "solve" },
                            bad = { "turn" } } } },
                    { role = "rider", who = "anyone", at = { 12, 2 }, to = "driver", pose = DRINK, kind = CHEAT, topics = {
                        { label = "Why don't you pay?", says = "He drove around the same block four times!" },
                        { label = "Pay up, or you come with me.", says = "Okay, okay! Here's your money.", p = 0.6, good = { "solve" },
                            bad = { "turn" } } } },
                },
                turns = {
                    { w = 3, after = 70, text = "The passenger runs off without paying!", act = { "run:rider" } },
                    { w = 3, after = 70, text = "They go for each other!", act = { "brawl:driver>rider" } },
                    { w = 2, after = 80, text = "The passenger pays after all.", act = { "solve" } },
                } } },
        { id = "escapee", title = "Escaped prisoner", prio = 3, weight = 1, night = 1.3,
            brief = "A prisoner escaped from a transport near you. Search the area.",
            incident = { goal = "Ask around and search the area for a prisoner.", win = "The prisoner is on the way back to prison.",
                cast = {
                    { role = "prisoner", who = "prisoner", at = { 24, 0 }, spread = 22, hidden = true, pose = HIDE, kind = ESCAPED, bad = true },
                    { role = "witness", n = { 2, 2 }, who = "anyone", at = { 8, -2 }, topics = {
                        { label = "Did you see a prisoner?", says = { "Orange clothes? Right over there somewhere!",
                            "Yes, he asked me for my jacket." } } } },
                },
                turns = {
                    { w = 6, near = 20, text = "There! The prisoner runs!", act = { "run:prisoner" } },
                    { w = 2, near = 10, text = "The prisoner attacks you!", act = { "fists:prisoner" } },
                    { w = 2, near = 10, text = "The prisoner is tired of running.", act = { "hold:prisoner" } },
                    { w = 2, after = 25, text = "The prisoner stole a car!", act = { "away:prisoner", "chase:stolen" } },
                } } },
    } do
        if not V.run("call " .. k.id, V.add_incident, k) then
            M.log("call left out: " .. k.id)
        end
    end
end

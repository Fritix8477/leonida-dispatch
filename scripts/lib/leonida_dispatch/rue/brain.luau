-- Leonida Dispatch: hands and senses of the suspects' mind. The mind is in the Rust plugin (plugins-source/leonida_rs/src/suspect, "suspect"
-- in lp.rs.pong): it hears here what the person notices and answers, at any moment, with one behaviour. ACTIONS carries it
-- out and says whether it worked. A new behaviour = its file in Rust and one entry in ACTIONS. Without the plugin
-- stopped people simply cooperate.

type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, vehicle_of = M.log, M.hint, M.call, M.valid, M.vehicle_of
    local dist_between, rand = M.dist_between, M.rand

    C.BRAIN_SEE_S = 0.2
    C.BRAIN_UNIT_M = 30 -- other officers this close count
    C.BRAIN_SHOOT_S = 4 -- shoots from the car this long before driving off

    -- the stages in which the mind decides, and what they are to it
    local PLACES: { [string]: string } = { stopped = "calm", pursuit = "drive", foot_chase = "foot", armed_run = "foot", armed_fight = "fight" }

    local function seated(s: Stop): boolean
        return not s.foot and not s.driver_out and vehicle_of(s.driver) == s.vehicle
    end

    -- true = it started
    local ACTIONS: { [string]: (Stop, string) -> boolean } = {
        floor = function(s, me)
            if not seated(s) then
                return false
            end
            V.floor_it(s, me)
            return s.ai_ok == true
        end,
        shoot_go = function(s, me)
            return seated(s) and V.attack(s, me, true, C.BRAIN_SHOOT_S)
        end,
        shoot_drive = function(s, me)
            return V.shoot_drive ~= nil and V.shoot_drive(s, me)
        end,
        shoot_out = function(s, me)
            return V.attack(s, me, true, nil)
        end,
        fists = function(s, me)
            return V.attack(s, me, false, nil)
        end,
        run = function(s, me)
            if s.foot and vehicle_of(s.driver) == nil then
                s.armed = nil
                return V.foot_bolt(s, me)
            end
            V.bail_out(s, me)
            return true
        end,
        give_up = function(s, _me)
            if s.stage == "pursuit" then
                V.yield_car(s)
            else
                V.give_up(s, "had enough")
            end
            return true
        end,
        -- on the run (leonida_dispatch/rue/runner)
        zigzag = function(s, me)
            return V.run_dodge(s, me)
        end,
        hide = function(s, me)
            return V.run_hide(s, me)
        end,
        steal_car = function(s, me)
            return V.run_steal(s, me)
        end,
        drop = function(s, me)
            return V.run_drop(s, me)
        end,
    }
    local MOVES = { zigzag = true, hide = true, steal_car = true, drop = true }

    -- what you see shortly before somebody snaps. clear: what a trained eye reads out of it (skill "investigation")
    local SIGNS: { [string]: any } = {
        sign_car = { see = { "keeps one hand on the wheel, the engine is still running", "looks into the mirror, then at the road ahead", "shifts into gear, slowly" },
            clear = "They are about to drive off." },
        sign_run = { see = { "glances at the nearest exit", "shifts their weight onto the front foot", "points at something behind you" },
            clear = "They are about to run." },
        sign_fight = { see = { "clenches their fists", "reaches slowly under the shirt", "stops blinking and stares at your holster" },
            clear = "They are about to attack." },
    }
    local ANSWERS = {
        calmer = "They take a deep breath and calm down.",
        angrier = "That made it worse. They are angry now.",
        same = "It does not get through to them.",
    }

    local ready, ping_t, last_id, shot_t = false, 0.0, 0, -9.0
    function V.brain_ready(): boolean
        return ready
    end
    local orders: { { string } } = {} -- { id, behaviour }: carried out in our tick
    vise.events.on("lp.rs.pong", function(names: any)
        if not ready and string.find(tostring(names), "%f[%w_]suspect%f[^%w_]") then
            ready = true
            log("brain: rust plugin ready")
        end
    end)
    vise.events.on("lp.rs.suspect.do", function(text: any)
        local id, what = string.match(tostring(text), "(%d+) ([%a_]+)")
        if id ~= nil then
            table.insert(orders, { id, what })
            if #orders > 32 then -- of people who are gone
                table.remove(orders, 1)
            end
        end
    end)

    -- a test call names what the person does first (V.force_wish); one with a fixed mood only stays calm
    V.force_wish = nil :: string?
    local wish = "auto"
    local roll_mood = V.roll_mood
    function V.roll_mood(kind: any): string
        wish = if V.force_mood ~= nil then V.force_wish or "calm" else "auto"
        V.force_wish = nil
        return roll_mood(kind)
    end

    local function new_mind(s: Stop)
        local r = s.record
        local guilty = r.warrant or r.stolen or r.dui or r.contraband ~= nil or r.carry ~= nil or r.crime_arrest == true
        last_id += 1
        s.mind_id = tostring(last_id)
        vise.events.emit("lp.rs.suspect.new", string.format("%s -%s%s%s%s %s %d", s.mind_id, if guilty then "g" else "",
            if V.is_armed(r) then "a" else "", if s.mood == "flee_late" and not s.mood_done then "r" else "", (if r.shoots == true then "k" else "") .. (if V.career.street >= 65 then "f" elseif V.career.street < 25 then "l" else ""),
            wish, math.floor(rand() * 1000000000)))
        wish = "auto"
    end

    -- what an order could not do: the mind never tries it again with this person
    function V.brain_failed(s: Stop, what: string)
        log("brain: " .. what .. " did not work")
        if s.mind_id ~= nil then
            vise.events.emit("lp.rs.suspect.fail", s.mind_id .. " " .. what)
        end
    end

    local FIGHTS = { sign_fight = true, shoot_out = true, fists = true, shoot_go = true }

    local function start(s: Stop, me: string, what: string)
        if FIGHTS[what] and s.fought and s.stage == "stopped" then
            for _, name in { "shoot_out", "fists", "shoot_go" } do -- they gave up after a fight: that was it
                V.brain_failed(s, name)
            end
            return
        end
        local sign = SIGNS[what]
        if sign ~= nil then
            hint(string.upper(s.record.name), "(" .. M.pick(sign.see) .. ")", 5)
            if rand() < 0.34 then
                hint("YOUR INSTINCT", sign.clear, 4)
            end
            log("brain: " .. what)
            s.sign_until = M.clock() + 4 -- the act follows within 3.5 s (V.defies)
            return
        elseif ANSWERS[what] ~= nil then
            hint(string.upper(s.record.name), ANSWERS[what], 5)
            if what ~= "same" then
                V.speak(s.driver, if what == "calmer" then "fine" else "angry")
            end
            return
        elseif s.move ~= nil and MOVES[what] then
            return -- one thing at a time
        elseif ACTIONS[what] == nil then
            log("brain: unknown behaviour " .. what)
            return
        end
        if MOVES[what] then
            if not ACTIONS[what](s, me) then
                V.brain_failed(s, what)
            end
            return
        end
        V.close_talk()
        if s.compliant then -- the hands come down
            s.compliant = nil
            call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", s.driver, false, false)
        end
        if V.searching ~= nil and V.searching.s == s then
            V.searching = nil
            call("TASK::CLEAR_PED_TASKS", "h,b->", me, true)
        end
        if V.following == s then
            V.following = nil
        end
        log(string.format("brain: %s -> %s", s.stage, what))
        s.doing = what
        if what == "shoot_go" or what == "shoot_out" or what == "shoot_drive" then
            shot_t = M.clock() -- the others hear it
        end
        if not ACTIONS[what](s, me) then
            V.brain_failed(s, what)
        end
    end

    local function units(s: Stop): number
        local n = 0
        local function count(ped: any)
            if ped ~= nil and valid(ped) and dist_between(ped, s.driver) < C.BRAIN_UNIT_M then
                n += 1
            end
        end
        if V.partner ~= nil then
            count(V.partner.ped)
        end
        for _, b in V.backups do
            count(b.ped)
        end
        return n
    end

    local function see(s: Stop, me: string, place: string, dt: number, d_car: number)
        local in_car = seated(s)
        local flags = "-"
        if in_car then
            flags ..= "c"
            local ok, eng = call("VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "h->f32", s.vehicle)
            if not (ok and type(eng) == "number" and eng < 0.3) then -- as in the chase (stop.luau)
                flags ..= "d"
            end
        end
        if vehicle_of(me) == nil then
            flags ..= "w"
        end
        local ok_g, gun = call("WEAPON::IS_PED_ARMED", "h,i32->b", me, 4)
        if ok_g and gun == true then
            flags ..= "g"
        end
        if V.searching ~= nil and V.searching.s == s then
            flags ..= "s"
        end
        if M.clock() - math.max(V.last_shot or -9, shot_t) < 3 then
            flags ..= "b"
        end
        if s.stage == "pursuit" and s.boxed_timer > 0.5 then
            flags ..= "x"
        end
        if place == "foot" and s.tired ~= nil then
            flags ..= "t"
        end
        if place == "foot" then
            s.car_look = (s.car_look or 0) - dt
            if s.car_look <= 0 then
                s.car_look, s.car_near = 1.5, V.empty_car(s, me, C.STEAL_M) ~= nil
            end
            flags ..= (if s.car_near then "v" else "") .. (if s.record.carry ~= nil then "l" else "")
        end
        local ok_h, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", s.driver)
        local hurt = 0
        if ok_h and type(hp) == "number" and hp > 0 then
            s.hp_full = math.max(s.hp_full or hp, hp)
            hurt = 1 - hp / s.hp_full
        end
        vise.events.emit("lp.rs.suspect.see", string.format("%s %.2f %s %s %.1f %d %.2f", s.mind_id, dt, place, flags,
            if in_car then d_car else dist_between(me, s.driver), units(s), hurt))
    end

    -- talking somebody down, or a clear warning
    local function talk(how: string): (any) -> ()
        return function(ctx: any)
            vise.events.emit("lp.rs.suspect.say", string.format("%s %s 1", ctx.s.mind_id, how))
        end
    end
    local function words(_ctx: any): { any }
        return { { "Take it easy. Nobody has to get hurt.", talk("calm") }, { "Don't do anything stupid. This is your only warning.", talk("warn") } }
    end
    local function can_talk(ctx: any): boolean
        return ready and ctx.s.mind_id ~= nil and not ctx.s.cuffed
    end
    V.topic("stop", { name = "calm", order = 85, again = true, label = "Calm or warn them", show = can_talk, list = words })

    -- every tick of a stop; true = the suspect just began something, the caller stops
    function V.brain_tick(s: Stop, me: string, dt: number, d_car: number): boolean
        if not ready then
            ping_t -= dt
            if ping_t <= 0 then
                ping_t = 5
                vise.events.emit("lp.rs.ping")
            end
            return false
        end
        local got: { { string } } = {}
        for i = #orders, 1, -1 do -- the others' orders stay for them
            if orders[i][1] == s.mind_id then
                table.insert(got, table.remove(orders, i) :: any)
            end
        end
        local place = if s.compliant then (if s.stage == "stopped" then "hands" else nil) else PLACES[s.stage]
        -- in cuffs, already drawn what comes after the chase (suspects/imprevus.luau), or shooting before driving off
        if place == nil or s.cuffed or s.surprise ~= nil or (s.stage == "stopped" and s.armed ~= nil and s.armed.sure) or (s.armed ~= nil and s.armed.go ~= nil) then
            return false
        end
        if s.mind_id == nil then
            new_mind(s)
        end
        for _, o in got do
            if s.told == place then
                start(s, me, o[2])
                return true
            end
        end
        s.see_t = (s.see_t or 0) + dt
        if s.see_t >= C.BRAIN_SEE_S then
            see(s, me, place, s.see_t, d_car)
            s.see_t, s.told = 0, place
        end
        return false
    end
end

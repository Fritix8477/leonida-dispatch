-- Leonida Dispatch: armed drivers who do not simply sit there after a traffic stop
-- (user wish 2026-12-11, untested). A driver who carries a gun (robbery suspect, a handgun found
-- by the record) may, a few seconds after the car stopped, show a warning sign and then
--   * get out and come at the officer with their fists (TASK_COMBAT_PED, research signature, the same
--     experiment as the partner combat test; error switches group "combat" off), or
--   * get out and run on foot (TASK_FLEE_PED, group "footflee").
-- With our own plugin (plugins/leonida_native.asi, see lib/leonida_dispatch/technique/native.luau) the suspect really gets a
-- pistol before the fight and shoots (C.ARMED_SHOOT). Without the plugin the fight is the old fist fight.
-- A subdued suspect (health under 55 % of the start, or after 60 s) gives up and the stop goes on
-- as a normal stop with the driver out. Stages: "armed_fight", "armed_run".

type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, is_dead = M.log, M.hint, M.call, M.valid, M.is_dead
    local dist_between, vehicle_of, rand = M.dist_between, M.vehicle_of, M.rand
    local pick = M.pick

    C.ARMED_ACT_M = 30 -- only reacts while the officer is this close
    C.ARMED_CATCH_M = 3.0
    C.ARMED_ESCAPE_M = 150
    C.ARMED_FIGHT_MAX_S = 60
    C.ARMED_FISTS_MAX_S = 25
    C.ARMED_SHOOT = true -- fighters get a real pistol from the native plugin (set false for fists only)
    C.ARMED_GUN_WAIT_S = 4 -- how long the fight waits for the plugin's give
    C.ARMED_GIVE_UP = 0.55 -- gives up at this share of the starting health
    C.ARMED_MIND_MAX_S = 300 -- the same with the plugin's mind, which ends most fights itself
    C.TASER_GIVE_UP = 0.5 -- chance per taser hit; else they get up and attack again
    C.TASER_HURT = 10 -- a shot that costs more health than this was a bullet
    C.QUIT_GRACE_S = 3

    C.STAGE_NEXT.armed_exit = "The driver is getting out"
    C.STAGE_TEXT.armed_exit = "The driver is getting out"
    C.STAGE_NEXT.armed_fight = "Subdue the suspect"
    C.STAGE_NEXT.armed_run = "Rattrapez la personne a pied"
    C.STAGE_TEXT.armed_fight = "Suspect attacks"
    C.STAGE_TEXT.armed_run = "Suspect on the run"

    C.ARMED_SIGNS = {
        "la main du conducteur tombe sous le siege",
        "le conducteur cherche quelque chose dans la console",
        "le conducteur continue de te regarder dans le miroir",
        "les epaules du conducteur se tendent",
    }

    local function text_has_gun(item: any): boolean
        local text = if type(item) == "table" and type(item.text) == "string" then item.text else ""
        text = string.lower(text) -- the texts of rue/ are in English
        for _, word in { "arme de poing", "fusil", "gun", "rifle" } do
            if string.find(text, word, 1, true) ~= nil then return true end
        end
        return false
    end
    V.text_has_gun = text_has_gun

    function V.is_armed(r: any): boolean
        return r.armed == true or text_has_gun(r.carry) or text_has_gun(r.contraband)
    end

    local function fight_chance(r: any, stype: string?): number
        local persona = if V.persona_of ~= nil then V.persona_of(r) else "polite"
        local p = ({ cocky = 0.7, annoyed = 0.55, drunk = 0.45, panicked = 0.25, polite = 0.3, chatty = 0.3, tired = 0.2 })[persona] or 0.35
        if r.warrant == true then
            p += 0.15
        end
        if stype == "hothead" then
            p += 0.3
        end
        return math.min(p, 0.85)
    end

    local function combat(s: Stop, me: string): boolean
        return V.ai("combat", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", s.driver, me, 0, 16, 6000, 0)
    end

    -- how somebody with a gun fights: from behind cover, careful (1) or pushing forward (2)
    function V.use_cover(ped: string, careful: boolean)
        V.ai("cover", "PED::_SET_PED_CAN_USE_COVER", "h,b->", ped, true)
        V.ai("cover", "PED::SET_PED_COMBAT_MOVEMENT", "h,i32->", ped, if careful then 1 else 2)
    end

    local function health(h: string): number
        local ok, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
        return if ok and type(hp) == "number" then hp else 0
    end

    local function give_up(s: Stop, why: string)
        V.reset_rate(s) -- the run was sped up by V.foot_flee_tick
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", s.driver, false, false)
        V.keep_driver(s.driver, true)
        if s.stage == "armed_fight" then s.quit_at = M.clock() end
        V.enter(s, "stopped", 99)
        s.armed, s.move = nil, nil
        s.armed_done = true
        log("armed: " .. why)
        hint("ARRET DE CIRCULATION", s.record.name .. " abandonne. Menottez-les ou fouillez la voiture.", 6)
    end
    V.give_up = give_up

    -- gave up a moment ago: a shot that was already on its way still belongs to the fight
    function V.just_quit(s: Stop): boolean
        return s.quit_at ~= nil and not s.cuffed and M.clock() - s.quit_at <= C.QUIT_GRACE_S
    end

    local function act(s: Stop, me: string)
        local a = s.armed
        if not a.exited then
            a.exited = true
            V.order_out(s) -- out through the door (see V.order_out)
            V.enter(s, "armed_exit")
            return
        end
        if a.fight and C.ARMED_SHOOT and not a.fists and V.native_give ~= nil and not a.gave then
            -- hand the suspect a pistol first; the fight starts when it is in hand (or after the wait)
            a.gave = true
            a.gave_at = s.timer
            V.native_give(s.driver, "pistol", { on_done = function() a.gun_ready = true end })
            log("armed: " .. s.record.name .. " is getting a pistol")
            return
        end
        if a.fight and a.gave and not a.gun_ready and s.timer - a.gave_at < C.ARMED_GUN_WAIT_S then
            return
        end
        if a.fight then
            if not a.fists and a.go == nil then
                V.use_cover(s.driver, s.stype ~= "maniac" and s.stype ~= "hothead" and rand() < 0.65)
            end
            if combat(s, me) then
                V.enter(s, "armed_fight")
                s.ai_timer, s.record.attacked = 0, true
                a.hp0 = math.max(health(s.driver), 1)
                log(string.format("armed: %s attacks, health %d", s.record.name, a.hp0))
                hint(if a.fists then "SUSPECT" else "SUSPECT ARME", s.record.name .. (if a.go ~= nil then " vous tire dessus depuis la voiture !"
                    elseif s.foot then " vous attaque !" else " sort et vous attaque !"), 6)
                -- the patrol partner (an armed officer) engages the attacker too
                -- (his own pistol may have no ammo: the plugin gives one and arm() fills it, then the fight starts)
                local pt = V.partner
                if pt ~= nil and not a.fists and valid((pt :: any).ped) and not is_dead((pt :: any).ped) and V.native_give ~= nil then
                    V.native_give((pt :: any).ped, "pistol", { fight = true, target = s.driver, seconds = 12 })
                    log("armed: partner gets a loaded pistol and engages")
                end
                return
            end
            a.fight = false -- the combat task is not available: run instead
        end
        if V.foot_flee_start(s, me) then -- lib/leonida_dispatch/suspects/foot.luau: flee order, a walk is sped up
            V.enter(s, "armed_run")
            s.ai_timer, s.record.evaded = 0, true
            log("armed: " .. s.record.name .. " runs on foot")
            hint(if a.unarmed then "POURSUITE A PIED" else "SUSPECT ARME", s.record.name .. " renfloue et court ! Poursuivez-les a pied.", 6)
        else
            s.armed, s.armed_done = nil, true
            V.enter(s, "stopped", 99)
            log("armed: no combat and no flee task, the driver just stands there")
            V.brain_failed(s, "run")
        end
    end

    -- the driver leaves the car (or stands next to it) and runs
    function V.bail_out(s: Stop, me: string)
        s.armed = { fight = false, unarmed = not V.is_armed(s.record), exited = vehicle_of(s.driver) == nil }
        act(s, me)
    end

    -- attacks now. go: shoots from the seat this long, then drives off; own: has the gun already. false = it did not start
    function V.attack(s: Stop, me: string, gun: boolean, go: number?, own: boolean?): boolean
        if V.ai_off.combat then
            return false
        end
        V.reset_rate(s)
        s.fought, s.surprise, s.move = true, nil, nil
        if gun and not V.is_armed(s.record) then
            s.record.carry = { text = "une arme de poing chargee", arrest = true }
        end
        s.armed = { fight = true, fists = not gun, unarmed = not gun, go = go,
            exited = go ~= nil or vehicle_of(s.driver) == nil, gave = own, gun_ready = own, gave_at = 0, t = 0, wait = 0, warned = true }
        V.enter(s, "armed_exit")
        act(s, me)
        return true
    end

    -- the fight: down from the taser? Your shot put them on the ground and cost hardly any health. true = handled
    local function tased(s: Stop, me: string, hp: number, dt: number): boolean
        local a = s.armed
        if a.tased ~= nil then
            a.tased += dt
            if a.tased < C.RUN_DOWN_S then
                return true
            elseif rand() < C.TASER_GIVE_UP then
                give_up(s, "tased")
            else
                a.tased, s.ai_timer = nil, 0
                combat(s, me)
                log("armed: " .. s.record.name .. " gets up and goes on")
                hint("SUSPECT", s.record.name .. " se releve et attaque encore !", 5)
            end
            return true
        end
        local lost = (a.hp or hp) - hp
        a.hp = hp
        if lost > 0 then
            a.lost, a.lost_at = lost, M.clock()
        end
        if V.last_shot ~= nil and M.clock() - V.last_shot < C.RUN_SHOT_S and hp > 0
            and not (a.lost_at ~= nil and M.clock() - a.lost_at < C.RUN_SHOT_S and a.lost > C.TASER_HURT) then
            local ok, down = call("PED::IS_PED_RAGDOLL", "h->b", s.driver)
            if ok and down == true then
                a.tased = 0
                call("TASK::CLEAR_PED_TASKS", "h,b->", s.driver, true)
                log("armed: " .. s.record.name .. " is down from the taser")
                return true
            end
        end
        return false
    end

    local function got_away(s: Stop)
        hint("DISPATCH", s.record.name .. " s'est enfui. Appel ferme.", 5)
        M.add_xp(-15, "le suspect s'est enfui")
        V.escaped(s.record)
        M.clear_stop(true)
    end

    -- every tick of a stop; true = this stage is handled here (the caller stops)
    function V.update_armed(s: Stop, me: string, dt: number, d: number): boolean
        if s.foot and s.armed == nil then
            return false
        end
        if s.stage == "armed_exit" then
            if s.armed == nil then
                V.enter(s, "stopped") -- restored after a reload: just a stop again
                return false
            end
            s.timer += dt
            if s.leaving == nil or s.timer > 6 then
                act(s, me) -- now out of the car: fight or run (a.exited is set)
            end
            return true
        end
        if s.stage == "armed_fight" or s.stage == "armed_run" then
            if s.armed == nil then
                V.enter(s, "stopped") -- restored after a reload: just a stop again
                return false
            end
            s.timer += dt
            s.ai_timer += dt
            if s.stage == "armed_fight" and s.armed.go ~= nil and vehicle_of(s.driver) ~= s.vehicle then
                s.armed.go, s.driver_out = nil, true -- got out to fight
                log("armed: " .. s.record.name .. " left the car, the fight goes on outside")
            end
            if s.stage == "armed_fight" and s.armed.go ~= nil then
                if s.timer >= s.armed.go then
                    call("TASK::CLEAR_PED_TASKS", "h,b->", s.driver, true)
                    s.armed = nil
                    V.floor_it(s, me)
                end
            elseif s.stage == "armed_fight" then
                local hp = health(s.driver)
                if tased(s, me, hp, dt) then
                    return true
                end
                if s.ai_timer >= 4 then
                    s.ai_timer = 0
                    combat(s, me)
                end
                -- a suspect with a real pistol never "gives up" from damage alone (he can still shoot; shooting him is
                -- justified): only the fight timeout ends it. Fist fights still end at C.ARMED_GIVE_UP.
                if hp <= s.armed.hp0 * C.ARMED_GIVE_UP and hp > 0 and not s.armed.gave then
                    give_up(s, string.format("subdued at health %d of %d", hp, s.armed.hp0))
                elseif d > C.ARMED_ESCAPE_M and dist_between(me, s.driver) > C.ARMED_ESCAPE_M then
                    got_away(s)
                elseif s.timer > (if s.armed.fists then C.ARMED_FISTS_MAX_S elseif s.mind_id ~= nil then C.ARMED_MIND_MAX_S else C.ARMED_FIGHT_MAX_S) then
                    give_up(s, "fight timed out")
                end
            else
                if V.run_moves(s, me, dt) then
                    return true
                end
                if V.run_tick(s, me, dt) then
                    V.end_run(s, me, "stopped by a hit")
                elseif dist_between(me, s.driver) <= C.ARMED_CATCH_M and vehicle_of(me) == nil then
                    hint("POURSUITE A PIED", "Tu as attrape " .. s.record.name .. ".", 4)
                    give_up(s, "caught after the run")
                elseif dist_between(me, s.driver) > C.ARMED_ESCAPE_M
                    or V.foot_got_away(s, dist_between(me, s.driver), dt) then
                    got_away(s)
                end
            end
            return true
        end
        if s.mind_id ~= nil and not (s.armed ~= nil and s.armed.sure) then
            return false -- the plugin's mind decides (leonida_dispatch/rue/brain); without it the old draw below does
        end
        if s.stage ~= "stopped" or s.driver_out or s.armed_done or s.compliant or V.talk_open then
            return false
        end
        if s.armed == nil and not V.is_armed(s.record) then
            s.armed_done = true
            return false
        end
        if d > C.ARMED_ACT_M or not valid(s.driver) or is_dead(s.driver) then
            return false
        end
        local a = s.armed
        if a == nil then
            -- 60 % of armed drivers do something at all; the rest sit still and give up the gun later
            local shoots = s.record.shoots == true -- the "Gunman" call: always acts, always shoots
            if V.force_armed or shoots or rand() < 0.6 then
                a = { wait = if shoots then 2 + rand() * 2 else 4 + rand() * 6, fight = shoots or rand() < fight_chance(s.record, s.stype), warned = false, t = 0 }
                s.armed = a
                log(string.format("armed: %s will act in %.0f s (fight %s)", s.record.name, a.wait, tostring(a.fight)))
            else
                s.armed_done = true
                return false
            end
        end
        a.t += dt
        if not a.warned and a.t >= a.wait then
            a.warned = true
            a.t = 0
            a.wait = 2.5
            hint("ARRET DE CIRCULATION", "(" .. pick(C.ARMED_SIGNS) .. ")", 4)
        elseif a.warned and a.t >= a.wait then
            act(s, me)
        end
        return false
    end
end
